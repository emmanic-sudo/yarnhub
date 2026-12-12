import { supabase, getYarnHubSession, withYarnHubTimeout } from "./yarnhub-client.js?v=20261212-shared-client";

const $=s=>document.querySelector(s);
const setText=(selector,value)=>{const el=$(selector);if(el)el.textContent=value;};
const withTimeout=withYarnHubTimeout;

// Shout enhancements are optional: a missing interaction module must never stop
// the rest of the dashboard from rendering.
let shoutLikeModule=null, shoutCommentsModule=null, shoutRepostModule=null;
let renderShoutTags=(container,value)=>{container.textContent=String(value||"");};
async function loadShoutEnhancements(){
 const results=await Promise.allSettled([
  import("./shout-likes.js?v=20261212-rebuild-1"),
  import("./shout-comments.js?v=20261212-rebuild-1"),
  import("./shout-reposts.js?v=20261212-rebuild-1"),
  import("./shout-tags.js?v=20261212-rebuild-1")
 ]);
 if(results[0].status==="fulfilled")shoutLikeModule=results[0].value;
 if(results[1].status==="fulfilled")shoutCommentsModule=results[1].value;
 if(results[2].status==="fulfilled")shoutRepostModule=results[2].value;
 if(results[3].status==="fulfilled")renderShoutTags=results[3].value.renderShoutTags||renderShoutTags;
}

 // Logout is wired before session checks or network requests so it remains usable
 // even when a dashboard section gets stuck.
 const earlyLogout=$("#logout-button");
 earlyLogout?.addEventListener("click",()=>{
  earlyLogout.disabled=true;
  earlyLogout.textContent="Signing out…";
  window.location.assign("logout.html");
 });

function showReconnect(message){
 setText("#member-greeting","Dashboard is reconnecting…");
 setText("#member-country",message);
 const greeting=$("#member-greeting");
 if(greeting&&!greeting.querySelector("[data-dashboard-retry]")){
  const retry=document.createElement("button");retry.type="button";retry.dataset.dashboardRetry="1";retry.textContent="Reload dashboard";retry.style.cssText="display:block;margin:12px auto;padding:10px 16px;border:0;border-radius:9px;background:#16b8c9;color:#06202b;font-weight:700";
  retry.addEventListener("click",()=>window.location.reload());greeting.append(retry);
 }
 const feed=$("#shout-feed");if(feed&&!feed.childElementCount)feed.textContent="Reconnecting to ShoutBox…";
}
const paintDate=()=>setText("#member-date",new Intl.DateTimeFormat(undefined,{weekday:"short",day:"2-digit",month:"short",year:"2-digit",hour:"2-digit",minute:"2-digit"}).format(new Date()));
paintDate();
setInterval(paintDate,60000);
const messages=["A good conversation can turn a stranger into a friend.","Your story matters. Share it with kindness.","Across every border, a friendly hello brings us closer.","Respect is the language every community understands."];
setText("#creative-sms","“"+messages[Math.floor(Math.random()*messages.length)]+"”");
setText("#member-day-leader","Loading today’s No. 1…");
setText("#friends-nav-count","(Friends unavailable)");
setText("#friends-menu-count","Friends unavailable");
setText("#inbox-count","(—)");
setText("#inbox-menu-count","[Inbox unavailable]");
setText("#users-count","Loading…");setText("#staff-count","Loading…");setText("#vip-count","Loading…");
let sessionResult;
try{
 sessionResult=await getYarnHubSession(15000);
}catch(error){
 showReconnect("Your saved sign-in is taking too long to refresh. Check your connection and reload.");
 console.warn("YarnHub session check:",error.message||error);
 throw error;
}
const {data:sessionData,error:sessionError}=sessionResult;
const session=sessionData?.session;
if(sessionError){
 showReconnect("YarnHub could not verify your sign-in. Please reload to try again.");
 console.warn("YarnHub session check:",sessionError.message);
 throw sessionError;
}
if(!session){window.location.replace("index.html");throw new Error("A valid YarnHub sign-in is required.");}
async function loadProfile(){
 const {data:profile,error:profileError}=await supabase.from("profiles").select("username,display_name,country").eq("id",session.user.id).single();
if(profileError||!profile){
 setText("#member-greeting","Welcome to YarnHub");
 setText("#member-country","We couldn't load your member details. Please refresh or sign in again.");
 console.error("YarnHub profile load failed:",profileError);
}else{
 const hour=new Date().getHours();
 const greetingLine=hour>=22||hour<5?"You night owl!":hour<12?"Good morning!":hour<17?"Good afternoon!":"Good evening!";
 const greeting=$("#member-greeting");
 if(greeting){
  greeting.replaceChildren(document.createTextNode(greetingLine+" "));
  const link=document.createElement("a");link.className="greeting-profile-link";link.href="profile.html?username="+encodeURIComponent(profile.username);link.textContent=profile.display_name||profile.username;
  greeting.append(link,document.createTextNode("!"));
 }
 setText("#member-country","@"+profile.username+(profile.country?" · "+profile.country:""));
}

}
async function loadInbox(){
 const {count,error}=await supabase.from("messages").select("id",{count:"exact",head:true}).neq("sender_id",session.user.id).is("read_at",null);
 if(error)throw error;
 const label=count?"("+count+" New)":"(0)";
 setText("#inbox-count",label);setText("#inbox-menu-count","["+(count||0)+" New Messages]");
}
async function loadFriends(){
 const {data,error}=await supabase.from("friend_requests").select("requester_id,recipient_id,status").or("requester_id.eq."+session.user.id+",recipient_id.eq."+session.user.id);
 if(error)throw error;
 const rows=data||[];
 const friends=rows.filter(x=>x.status==="accepted").length;
 const requests=rows.filter(x=>x.status==="pending"&&x.recipient_id===session.user.id).length;
 setText("#friends-nav-count","("+friends+" friends · "+requests+" requests)");
 setText("#friends-menu-count","["+friends+" friends]: "+requests+" requests");
}
async function loadStats(){
 const results=await Promise.all([
  supabase.from("profiles").select("id",{count:"exact",head:true}),
  supabase.rpc("yarnhub_list_staff_members"),
  supabase.rpc("yarnhub_list_vip_members")
 ]);
 const [users,staff,vip]=results;
 setText("#users-count",users.error?"Retry":String(users.count??0));
 setText("#staff-count",staff.error?"Retry":String(staff.data?.length??0));
 setText("#vip-count",vip.error?"Retry":String(vip.data?.length??0));
 if(users.error)console.warn("YarnHub user count:",users.error.message);
 if(staff.error)console.warn("YarnHub staff list:",staff.error.message);
 if(vip.error)console.warn("YarnHub VIP list:",vip.error.message);
}
async function loadMemberDayLeader(){
 let data,error;
 try{({data,error}=await withTimeout(supabase.rpc("yarnhub_get_member_day_page",{p_page:1}),"Member of the Day"));}
 catch(requestError){error=requestError;}
 const leader=data?.[0];
 const link=$("#member-day-leader");
 if(!link)return;
 if(error||!leader?.username){
  link.textContent="No. 1 is temporarily unavailable — tap to retry";
  link.href="#member-day";
  link.onclick=event=>{event.preventDefault();link.textContent="Loading today’s No. 1…";loadMemberDayLeader();};
  if(error)console.warn("YarnHub Member of the Day:",error.message);
  return;
 }
 link.onclick=null;
 link.textContent="@"+leader.username;
 link.href="profile.html?username="+encodeURIComponent(leader.username);
 link.setAttribute("aria-label","View profile of today's number one member, "+leader.username);
}
async function loadOwnerLink(){
 const {data,error}=await supabase.rpc("yarnhub_is_platform_owner");
 if(error){console.warn("YarnHub owner check:",error.message);return;}
 if(data===true){
  const menu=$(".member-menu-list");
  if(menu&&!menu.querySelector('a[href="owner.html"]')){
   const link=document.createElement("a");link.href="owner.html";link.textContent="👑 Owner Control Panel";link.className="owner-menu-link";menu.append(link);
  }
 }
}

async function loadDashboardShouts(){
 const feed=$("#shout-feed");if(!feed)return;
 await loadShoutEnhancements();
 let data,error;
 try{({data,error}=await withTimeout(supabase.rpc("yarnhub_shout_list",{p_limit:4,p_offset:0}),"ShoutBox"));}
 catch(requestError){feed.replaceChildren();const p=document.createElement("p");p.className="empty-feed";p.textContent="ShoutBox is taking too long to connect. Please reload.";feed.append(p);console.warn("YarnHub Shouts:",requestError.message||requestError);return;}
 feed.replaceChildren();
 if(error){const p=document.createElement("p");p.className="empty-feed";p.textContent="Shouts are temporarily unavailable. Please refresh.";feed.append(p);console.warn("YarnHub Shouts:",error.message);return;}
 if(!data?.length){const p=document.createElement("p");p.className="empty-feed";p.textContent="No Shouts yet. Be the first to share something with YarnHub.";feed.append(p);return;}
 for(const shout of data){
  const card=document.createElement("article");card.className="shout-card shout-history-card";card.id="shout-card-"+shout.id;
  const meta=document.createElement("div");meta.className="shout-card-meta";
  const identity=document.createElement("div");identity.className="shout-card-identity";
  if(shout.avatar_url&&/^https?:\\/\\//i.test(shout.avatar_url)){const avatar=document.createElement("img");avatar.className="shout-avatar";avatar.src=shout.avatar_url;avatar.alt="";avatar.loading="lazy";avatar.onerror=()=>avatar.remove();identity.append(avatar);}
  else{const avatar=document.createElement("span");avatar.className="shout-avatar shout-avatar-fallback";avatar.textContent=(shout.display_name||shout.username||"?").trim().charAt(0).toUpperCase();identity.append(avatar);}
  const who=document.createElement("div");who.className="shout-author-block";
  const name=document.createElement("a");name.href="profile.html?username="+encodeURIComponent(shout.username);name.className="shout-author";name.textContent=shout.display_name||shout.username;
  const handle=document.createElement("span");handle.className="shout-handle";handle.textContent="@"+shout.username;who.append(name,handle);identity.append(who);
  const time=document.createElement("time");time.dateTime=shout.created_at;time.textContent=new Intl.DateTimeFormat("en-GB",{day:"2-digit",month:"2-digit",year:"numeric",hour:"2-digit",minute:"2-digit",second:"2-digit",hour12:true,timeZone:"Africa/Lagos"}).format(new Date(shout.created_at)).replace(",","").toUpperCase();meta.append(identity,time);
  const body=document.createElement("p");body.className="shout-card-content";renderShoutTags(body,shout.content);card.append(meta,body);
  if(shout.image_path){const image=document.createElement("img");image.className="shout-image";image.loading="lazy";image.alt="Image attached to Shout";image.src=supabase.storage.from("yarnhub-shouts").getPublicUrl(shout.image_path).data.publicUrl;card.append(image);}
  const tag=document.createElement("button");tag.type="button";tag.className="shout-action-button";tag.textContent="*Tag";tag.disabled=!session;tag.addEventListener("click",()=>{const details=card.querySelector(".shout-comments");if(details){details.open=true;const input=details.querySelector("textarea");const username=window.prompt("Enter the member's username to tag:");if(username&&input){input.value=(input.value?input.value+" ":"")+"@"+username.replace(/^@/,"")+" ";input.focus();}}});
  const report=document.createElement("button");report.type="button";report.className="shout-action-button";report.textContent="*Report";report.disabled=!session;report.addEventListener("click",async()=>{if(!window.confirm("Report this Shout to YarnHub moderators?"))return;report.disabled=true;const {error:reportError}=await supabase.rpc("yarnhub_shout_report",{p_shout_id:shout.id,p_reason:"Other"});report.disabled=false;report.textContent=reportError?"*Report failed":"*Reported";if(reportError)window.alert(reportError.message);});
  if(shoutLikeModule?.attachShoutLike&&shoutCommentsModule?.attachShoutComments&&shoutRepostModule?.attachShoutRepost){
   Promise.all([
    shoutLikeModule.attachShoutLike(card,shout,supabase,session),
    shoutCommentsModule.attachShoutComments(card,shout,supabase,session),
    shoutRepostModule.attachShoutRepost(card,shout,supabase,session)
   ]).then(()=>{const actions=card.querySelector(".shout-actions");if(actions){actions.append(tag);const repost=card.querySelector(".shout-repost-row");if(repost)actions.append(repost);actions.append(report);}})
    .catch(interactionError=>console.warn("Shout interactions unavailable:",interactionError));
  }else{
   const actions=document.createElement("div");actions.className="shout-actions";
   const note=document.createElement("small");note.textContent="Like, comment and repost tools are temporarily unavailable.";
   actions.append(note,tag,report);card.append(actions);
  }
  feed.append(card);
 }
}

const jobs=[["profile",loadProfile],["inbox",loadInbox],["friends",loadFriends],["stats",loadStats],["member-day",loadMemberDayLeader],["owner",loadOwnerLink],["shouts",loadDashboardShouts]];
await Promise.allSettled(jobs.map(async([name,fn])=>{
 try{await withTimeout(fn(),name,12000);}
 catch(error){
  console.warn("YarnHub "+name+" did not load:",error.message||error);
  if(name==="profile"){setText("#member-greeting","Welcome to YarnHub");setText("#member-country","Your profile is temporarily unavailable.");}
  if(name==="inbox"){setText("#inbox-count","(Retry)");setText("#inbox-menu-count","[Inbox unavailable]");}
  if(name==="friends"){setText("#friends-nav-count","(Retry)");setText("#friends-menu-count","Friends unavailable");}
  if(name==="stats"){setText("#users-count","—");setText("#staff-count","—");setText("#vip-count","—");}
  if(name==="member-day"){const link=$("#member-day-leader");if(link){link.textContent="Temporarily unavailable — tap to retry";link.href="#member-day";link.onclick=e=>{e.preventDefault();loadMemberDayLeader();};}}
  if(name==="shouts"){const feed=$("#shout-feed");if(feed){feed.replaceChildren();const p=document.createElement("p");p.className="empty-feed";p.textContent="ShoutBox is temporarily unavailable. Please try again.";feed.append(p);}}
 }
}));
let hiddenSince=0;
window.addEventListener("pageshow",event=>{if(event.persisted)window.location.reload();});
document.addEventListener("visibilitychange",()=>{
 if(document.visibilityState==="hidden"){hiddenSince=Date.now();return;}
 if(hiddenSince&&Date.now()-hiddenSince>300000){hiddenSince=0;window.location.reload();}
});
window.addEventListener("online",()=>window.location.reload());

