import { supabase as sharedSupabase } from "./yarnhub-client.js";

const $=s=>document.querySelector(s);
const text=(s,v)=>{const el=$(s);if(el)el.textContent=v;};
const timeout=(promise,label,ms=11000)=>new Promise((resolve,reject)=>{const timer=setTimeout(()=>reject(new Error(label+" timed out")),ms);Promise.resolve(promise).then(value=>{clearTimeout(timer);resolve(value);},error=>{clearTimeout(timer);reject(error);});});
const dateEl=$("#fresh-date");
function paintDate(){if(dateEl)dateEl.textContent=new Intl.DateTimeFormat("en-NG",{weekday:"short",day:"2-digit",month:"short",year:"numeric",hour:"2-digit",minute:"2-digit",timeZone:"Africa/Lagos"}).format(new Date());}
paintDate();setInterval(paintDate,60000);
const quotes=["A good conversation can turn a stranger into a friend.","Your story matters. Share it with kindness.","Across every border, a friendly hello brings us closer.","Respect is the language every community understands."];
text("#fresh-sms","“"+quotes[Math.floor(Math.random()*quotes.length)]+"”");
let client=null,session=null,user=null;
const jobs=new Map();
function retryButton(container,fn){if(!container||container.querySelector("[data-fresh-retry]"))return;const b=document.createElement("button");b.type="button";b.className="fresh-retry";b.dataset.freshRetry="1";b.textContent="Retry";b.addEventListener("click",()=>{b.disabled=true;b.textContent="Trying…";Promise.resolve(fn()).finally(()=>b.remove());});container.append(b);}
async function runSection(name,selector,fn){if(jobs.has(name))return jobs.get(name);const p=timeout(Promise.resolve().then(fn),name).catch(err=>{console.warn("YarnHub "+name+":",err);const box=$(selector);if(box){const note=document.createElement("span");note.className="fresh-status";note.textContent="This section couldn't load right now. ";box.append(note);retryButton(box,()=>runSection(name,selector,fn));}}).finally(()=>jobs.delete(name));jobs.set(name,p);return p;}
function showSignedOut(){text("#fresh-session-status","Your session has ended. Please sign in again.");const box=$("#fresh-session-status");retryButton(box,async()=>{location.href="index.html";});}
function showSessionProblem(err){text("#fresh-session-status","We couldn't verify your session. Check your connection and try again.");console.warn("YarnHub session:",err);retryButton($("#fresh-session-status"),()=>location.reload());}
async function boot(){
 try{
  client=sharedSupabase;
  const result=await timeout(client.auth.getSession(),"Sign-in check",12000);
  if(result.error)throw result.error;
  session=result.data?.session||null;user=session?.user||null;
  if(!user){showSignedOut();return;}
  text("#fresh-session-status","You're signed in · Your dashboard is ready.");
  // Authentication is established once. Each dashboard section then runs on its own.
  const tasks=[
   ["profile","#fresh-welcome",loadProfile],
   ["inbox","#fresh-inbox-menu",loadInbox],
   ["notifications","#fresh-notifications-nav",loadNotificationCount],
   ["friends","#fresh-friends-menu",loadFriends],
   ["stats","#fresh-stats-section",loadStats],
   ["wallet","#fresh-yc-balance",loadWallet],
   ["newest-member","#fresh-newest",loadNewestMember],
   ["member-day","#fresh-member-day",loadMemberDay],
   ["shouts","#fresh-shout-feed",loadShouts],
   ["shout-moderation-link","#fresh-shout-section",loadShoutModerationLink],
   ["owner","#fresh-owner",loadOwner]
  ];
  for(const [name,selector,fn] of tasks)runSection(name,selector,fn);
 }catch(err){showSessionProblem(err);}
}
async function loadProfile(){
 const r=await timeout(client.from("profiles").select("username,display_name,country").eq("id",user.id).maybeSingle(),"Member profile");
 if(r.error)throw r.error;if(!r.data)throw new Error("Member profile not found");
 const p=r.data;const lagosHour=Number(new Intl.DateTimeFormat("en-GB",{timeZone:"Africa/Lagos",hour:"2-digit",hourCycle:"h23"}).format(new Date()));const greeting=lagosHour<12?"Good morning!":lagosHour<17?"Good afternoon!":"Good evening!";
 const h=$("#fresh-greeting");if(h){h.replaceChildren(document.createTextNode(greeting+" "));const a=document.createElement("a");a.href="profile.html?username="+encodeURIComponent(p.username);a.textContent=p.display_name||p.username;a.style.color="#e8c36e";h.append(a,document.createTextNode("!"));}
 text("#fresh-country","@"+p.username+(p.country?" · "+p.country:""));
}
async function loadInbox(){
 const r=await timeout(client.from("messages").select("id",{count:"exact",head:true}).neq("sender_id",user.id).is("read_at",null),"Inbox count");
 if(r.error)throw r.error;const n=r.count||0;text("#fresh-inbox-nav",n?String(n):"");text("#fresh-inbox-menu",n+" unread message"+(n===1?"":"s"));
}
async function loadNotificationCount(){
 const r=await timeout(client.rpc("yarnhub_shout_notifications_list",{p_limit:100}),"Notifications count");
 if(r.error)throw r.error;
 const shoutUnread=(r.data||[]).filter(item=>!item.is_read).length;
 const [friendResult,followResult]=await Promise.all([
  timeout(client.from("friend_requests").select("id",{count:"exact",head:true}).eq("recipient_id",user.id).eq("status","pending"),"Friend request notifications"),
  timeout(client.from("member_follows").select("follower_id",{count:"exact",head:true}).eq("followed_id",user.id).gte("created_at",new Date(Date.now()-30*86400000).toISOString()),"Follower notifications")
 ]);
 if(friendResult.error)throw friendResult.error;if(followResult.error)throw followResult.error;
 // Relationship alerts are counted only until the member has opened the Notifications page.
 // Keep seen IDs on this device so viewing the page clears the dashboard badge.
 let seen=new Set();
 try{seen=new Set(JSON.parse(localStorage.getItem("yarnhub_seen_relationship_notifications")||"[]"));}catch(_){}
 const [friendRows,followRows]=await Promise.all([
  timeout(client.from("friend_requests").select("id").eq("recipient_id",user.id).eq("status","pending").limit(100),"Unread friend request IDs"),
  timeout(client.from("member_follows").select("follower_id,created_at").eq("followed_id",user.id).gte("created_at",new Date(Date.now()-30*86400000).toISOString()).limit(100),"Unread follower IDs")
 ]);
 if(friendRows.error)throw friendRows.error;if(followRows.error)throw followRows.error;
 const unseenFriends=(friendRows.data||[]).filter(x=>!seen.has("friend:"+x.id)).length;
 const unseenFollows=(followRows.data||[]).filter(x=>!seen.has("follow:"+x.follower_id+":"+x.created_at)).length;
 const unread=shoutUnread+unseenFriends+unseenFollows;
 text("#fresh-notifications-nav",unread?String(unread):"");
}
async function loadFriends(){
 const r=await timeout(client.from("friend_requests").select("requester_id,recipient_id,status").or("requester_id.eq."+user.id+",recipient_id.eq."+user.id),"Friends count");
 if(r.error)throw r.error;const rows=r.data||[];const friends=rows.filter(x=>x.status==="accepted").length;const pending=rows.filter(x=>x.status==="pending"&&x.recipient_id===user.id).length;
 text("#fresh-friends-nav",pending?String(pending):"");text("#fresh-friends-menu",friends+" friends · "+pending+" requests");
}

async function loadNewestMember(){
 const r=await timeout(client.from("profiles").select("username,display_name").order("created_at",{ascending:false}).limit(1).maybeSingle(),"Newest member");
 if(r.error)throw r.error;const a=$("#fresh-newest");if(!a)return;
 if(!r.data?.username){a.textContent="Be the first member";a.href="index.html";return;}
 a.textContent=(r.data.display_name||r.data.username)+" (@"+r.data.username+")";a.href="profile.html?username="+encodeURIComponent(r.data.username);
}
async function loadStats(){
 const specs=[
  ["#fresh-users",()=>client.from("profiles").select("id",{count:"exact",head:true}),r=>String(r.count??0)],
  ["#fresh-staff",()=>client.rpc("yarnhub_list_staff_members"),r=>String(r.data?.length??0)],
  ["#fresh-vip",()=>client.rpc("yarnhub_list_vip_members"),r=>String(r.data?.length??0)]
 ];
 await Promise.allSettled(specs.map(async([sel,call,format])=>{try{const r=await timeout(call(),"Stats request",9000);if(r.error)throw r.error;text(sel,format(r));}catch(e){text(sel,"Retry");const el=$(sel);if(el)el.title=e.message||"Unavailable";}}));
}
async function loadWallet(){
 const r=await timeout(client.rpc("yarnhub_my_wallet"),"Wallet balances");
 if(r.error)throw r.error;
 const wallet=r.data||{};
 text("#fresh-yc-balance",Number(wallet.yarnhub_coins||0).toLocaleString("en-NG")+" YC");
 text("#fresh-gc-balance",Number(wallet.gold_coins||0).toLocaleString("en-NG")+" GC");
}
async function loadMemberDay(){
 const r=await timeout(client.rpc("yarnhub_get_member_day_page",{p_page:1}),"Member of the Day");
 if(r.error)throw r.error;const leader=Array.isArray(r.data)?r.data[0]:null;
 if(!leader?.username){text("#fresh-leader","No. 1 unavailable");return;}
 const a=$("#fresh-leader");a.textContent=leader.username;a.href="profile.html?username="+encodeURIComponent(leader.username);
}
function shoutTagText(el,value){el.textContent=String(value||"");}
async function addShoutTools(card,shout){
 const modules=await Promise.allSettled([
  timeout(import("./shout-likes.js?v=20261212-shout-like-fix"),"Shout likes",7000),
  timeout(import("./shout-tags.js?v=20261212-dedicated-pages"),"Shout tags",7000)
 ]);
 const likes=modules[0].status==="fulfilled"?modules[0].value:null;
 const tags=modules[1].status==="fulfilled"?modules[1].value:null;
 const message=card.querySelector(".fresh-shout-message");
 if(tags?.renderShoutTags&&message)tags.renderShoutTags(message,shout.content);
 if(likes?.attachShoutLike)await likes.attachShoutLike(card,shout,client,session);
 const actions=card.querySelector(".shout-actions");
 if(!actions)return;
 const isPoster=!!user&&String(shout.user_id)===String(user.id);
 const vipResult=await client.rpc("yarnhub_get_my_vip_status");
 const vipRow=Array.isArray(vipResult.data)?vipResult.data[0]:vipResult.data;
 const isVip=!vipResult.error&&!!vipRow?.is_vip;
 const tag=document.createElement("a");
 tag.className="shout-action-button";tag.style.textDecoration="none";
 tag.textContent="🏷️ Tag";tag.href="shout-tags.html?shout="+encodeURIComponent(shout.id);
 if(!isPoster||!isVip){tag.removeAttribute("href");tag.setAttribute("aria-disabled","true");tag.title=!isPoster?"Only the person who posted this Shout can tag members.":"Only active VIP members can tag.";tag.style.opacity=".45";}
 const comments=document.createElement("a");
 comments.className="shout-action-button";comments.style.textDecoration="none";
 comments.href="shout-comment-detail.html?shout="+encodeURIComponent(shout.id);
 comments.textContent="💬 Comment ["+(Number(shout.comment_count)||0)+"]";
 actions.append(tag,comments);
 try{
  const {data}=await client.rpc("yarnhub_shout_interactions",{p_shout_id:shout.id});
  comments.textContent="💬 Comment ["+Number(data?.[0]?.comment_count||0)+"]";
 }catch(error){console.warn("Shout interaction counts unavailable:",error);}
}
async function loadShouts(){
 const feed=$("#fresh-shout-feed");
 if(!feed.children.length){const note=document.createElement("div");note.className="fresh-empty";note.textContent="Recent Shouts will appear here.";feed.append(note);}
 const r=await timeout(client.rpc("yarnhub_shout_list",{p_limit:4,p_offset:0}),"Recent Shouts");
 if(r.error)throw r.error;
 if(!r.data?.length){const empty=document.createElement("div");empty.className="fresh-empty";empty.textContent="No Shouts yet. Be the first to share something with YarnHub.";feed.replaceChildren(empty);return;}
 feed.replaceChildren();
 for(const shout of r.data){
  const card=document.createElement("article");card.className="fresh-shout";
  const isSystemPost=shout.username==="system_1";
  const isChampionPost=isSystemPost&&String(shout.content||"").includes("YARNHUB DAILY CHAMPION");
  if(isChampionPost){card.style.cssText="background:linear-gradient(145deg,#FFF4EC,#FCE1D5);border:1px solid #D9A64A;box-shadow:0 4px 14px #9f4b3218";const crown=document.createElement("div");crown.textContent="🏆 YARNHUB DAILY CHAMPION";crown.style.cssText="color:#A82459;font-weight:900;letter-spacing:.08em;font-size:.72rem;margin-bottom:8px;text-align:center";card.append(crown);}
  const body=document.createElement("p");body.className="fresh-shout-content";
  const name=isSystemPost?document.createElement("span"):document.createElement("a");name.className="fresh-shout-name";
  if(isSystemPost){name.textContent="YarnHub System";name.style.cssText="color:#A82459;font-weight:800";const badge=document.createElement("span");badge.textContent=" ✓ OFFICIAL";badge.style.cssText="display:inline-block;margin-left:6px;padding:2px 6px;border-radius:10px;background:#FCE1D5;color:#8A4A22;font-size:.68em;font-weight:800;letter-spacing:.03em";name.append(badge);}
  else{name.href="profile.html?username="+encodeURIComponent(shout.username||"");name.textContent=shout.display_name||shout.username||"YarnHub member";}
  body.append(document.createTextNode("Posted by "),name,document.createTextNode(": "));
  const message=document.createElement("span");message.className="fresh-shout-message";if(isSystemPost)message.style.cssText="color:#572B25;font-weight:600";shoutTagText(message,shout.content);body.append(message);card.append(body);
  const tagged=isSystemPost?[]:[...new Set([...String(shout.content||"").matchAll(/(^|[^A-Za-z0-9_])@([A-Za-z0-9_]{2,30})/g)].map(m=>m[2]))];
  if(tagged.length){const row=document.createElement("p");row.className="fresh-shout-tagged";const label=document.createElement("strong");label.textContent="Tagged to: ";row.append(label);tagged.forEach((username,index)=>{if(index)row.append(document.createTextNode(", "));const a=document.createElement("a");a.href="profile.html?username="+encodeURIComponent(username);a.textContent=username;row.append(a);});card.append(row);}
  if(shout.image_path){const img=document.createElement("img");img.loading="lazy";img.alt="Shout attachment";img.style.cssText="max-width:100%;max-height:360px;border-radius:9px";img.src=client.storage.from("yarnhub-shouts").getPublicUrl(shout.image_path).data.publicUrl;card.append(img);}
  feed.append(card);
  // Dashboard Shouts use the same compact Like · Tag · Comments actions as the main ShoutBox.
  // Comments always open the dedicated Shout Comments page; no inline dropdown is attached.
  addShoutTools(card,shout).catch(e=>console.warn("Shout interaction tools:",e));
 }
}
async function loadShoutModerationLink(){
 const [owner,staff]=await Promise.all([
  client.rpc("yarnhub_is_platform_owner"),
  client.rpc("yarnhub_list_staff_members")
 ]);
 const isOwner=!owner.error&&owner.data===true;
 const isStaff=!staff.error&&(staff.data||[]).some(member=>member.user_id===user.id);
 const link=$("#fresh-moderation-link");if(link)link.hidden=!(isOwner||isStaff);
}
async function loadOwner(){
 const r=await timeout(client.rpc("yarnhub_is_platform_owner"),"Owner permission");
 if(r.error)throw r.error;if(r.data===true){$("#fresh-owner").style.display="block";}
}
const logout=$("#fresh-logout");
logout.addEventListener("click",()=>{location.href="logout.html";});
window.addEventListener("online",()=>{if(user)location.reload();});
document.addEventListener("visibilitychange",()=>{if(document.visibilityState==="visible"&&user){paintDate();loadNotificationCount().catch(e=>console.warn("YarnHub notification count:",e));}});
setInterval(()=>{if(document.visibilityState==="visible"&&user)loadNotificationCount().catch(e=>console.warn("YarnHub notification count:",e));},30000);
boot();