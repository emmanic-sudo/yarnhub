import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";

const $=s=>document.querySelector(s);
const params=new URLSearchParams(location.search);
const username=(params.get("username")||"").trim().toLowerCase();
let viewer=null,member=null,details={},isOwner=false,privacySettings={},profileAccess={};
let rankData=null,rankDefinitions=[];
let premiumProfileLocks={lock_latest_actions:false,lock_guestbook:false};
const privacyFields=[
 ["real_name","Real name"],["city","City"],["mood","Mood"],
 ["motto","Profile motto"],["signature","Profile signature"],["likes_text","Likes"],["dislikes_text","Dislikes"],
 ["good_habits","Good habits"],["bad_habits","Bad habits"],["music","Music"],
 ["sport","Sport"],["profession","Profession"],["about_me","About me"]
];
const defaultPrivacy={
 real_name:"private",city:"private",mood:"public",motto:"public",signature:"public",
 likes_text:"public",dislikes_text:"public",good_habits:"private",bad_habits:"private",
 music:"public",sport:"public",profession:"members",about_me:"public"
};
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function el(tag,cls,txt){const n=document.createElement(tag);if(cls)n.className=cls;if(txt!==undefined)n.textContent=txt;return n;}
function infoRow(label,value){if(!value)return;const p=el("p","profile-info-row");const b=el("strong","",label+": ");p.append(b,document.createTextNode(value));$("#profile-info-list").append(p);}
function relativeDate(date){const sec=Math.max(0,Math.floor((Date.now()-new Date(date).getTime())/1000));if(sec<60)return "just now";if(sec<3600)return Math.floor(sec/60)+" minutes ago";if(sec<86400)return Math.floor(sec/3600)+" hours ago";return Math.floor(sec/86400)+" days ago";}
function showStatus(s){$("#profile-status").textContent=s;}
function lastSeenLabel(value){
 if(!value)return "Offline · last seen unknown";
 const seconds=Math.max(0,Math.floor((Date.now()-new Date(value).getTime())/1000));
 if(seconds<60)return "Last seen "+seconds+" second"+(seconds===1?"":"s")+" ago";
 if(seconds<3600){const n=Math.floor(seconds/60);return "Last seen "+n+" minute"+(n===1?"":"s")+" ago";}
 if(seconds<86400){const n=Math.floor(seconds/3600);return "Last seen "+n+" hour"+(n===1?"":"s")+" ago";}
 const days=Math.floor(seconds/86400);return "Last seen "+days+" day"+(days===1?"":"s")+" ago";
}
let presenceSnapshot=null;
function paintPresence(){
 const box=$("#profile-presence"),label=$("#profile-presence-label");if(!box||!label||!presenceSnapshot)return;
 const online=presenceSnapshot.is_online===true;
 box.classList.toggle("is-online",online);
 label.textContent=online?(presenceSnapshot.activity_label?"Online · "+presenceSnapshot.activity_label:"Online now"):lastSeenLabel(presenceSnapshot.last_seen_at);
}
async function loadPremiumProfileLocks(){
 const {data,error}=await supabase.rpc("yarnhub_get_premium_profile_locks",{p_username:member.username});
 if(error||!data)return;
 premiumProfileLocks={lock_latest_actions:data.lock_latest_actions===true,lock_guestbook:data.lock_guestbook===true};
 const lockActions=premiumProfileLocks.lock_latest_actions&&!isOwner;
 $("#latest-actions").hidden=lockActions;
 if(lockActions)$("#profile-latest-actions").replaceChildren(el("p","profile-empty","This member has locked their latest actions."));
 const lockGuestbook=premiumProfileLocks.lock_guestbook&&!isOwner;
 $("#guestbook-locked-note").hidden=!lockGuestbook;
 $("#guestbook-form").hidden=!viewer||isOwner||lockGuestbook;
}
async function loadNicknameStyle(){
 const {data,error}=await supabase.rpc("yarnhub_get_nickname_color",{p_username:member.username});
 if(error||!/^#[0-9A-Fa-f]{6}$/.test(data||""))return;
 ["#profile-display-name","#profile-handle","#profile-title"].forEach(selector=>{
  const node=$(selector);if(node)node.style.color=data;
 });
}
async function loadWalletPresence(){
 const {data,error}=await supabase.rpc("yarnhub_get_profile_wallet_presence",{p_username:member.username});
 if(error||!data){
  $("#profile-credits").textContent="Unavailable";$("#profile-gold").textContent="Unavailable";
  if(error)console.warn("Profile wallet/presence:",error.message);return;
 }
 $("#profile-credits").textContent=Number(data.credits||0).toLocaleString("en-NG");
 $("#profile-gold").textContent=Number(data.gold_coins||0).toLocaleString("en-NG");
 presenceSnapshot={is_online:data.is_online===true,last_seen_at:data.last_seen_at||null,activity_label:data.activity_label||null};
 paintPresence();
}

const yarnHubAvatars=[
 ["baobab","🌳","#173d2c","#d5aa55"],["lion","🦁","#4a2b18","#e8b85d"],
 ["sunrise","🌅","#512c37","#e8a45b"],["elephant","🐘","#243b4b","#b9c8d1"],
 ["star","⭐","#26334e","#f0cf78"],["butterfly","🦋","#2e3154","#c6a7e8"],
 ["bird","🕊️","#24443e","#d9e5d2"],["diamond","💎","#173f49","#8fd4d4"],
 ["flower","🌺","#4b293a","#f1a6bd"],["turtle","🐢","#244333","#9acb83"],
 ["moon","🌙","#282d50","#d6d2f1"],["fire","🔥","#542c20","#f3a05a"]
];
function avatarData(name,emoji,bg,accent){
 const svg='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 240"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop stop-color="'+bg+'"/><stop offset="1" stop-color="'+accent+'"/></linearGradient></defs><rect width="240" height="240" rx="120" fill="url(#g)"/><circle cx="120" cy="120" r="101" fill="none" stroke="#f7df9a" stroke-opacity=".75" stroke-width="4"/><circle cx="120" cy="120" r="87" fill="none" stroke="#fff" stroke-opacity=".18" stroke-width="2"/><text x="120" y="151" text-anchor="middle" font-size="92">'+emoji+'</text></svg>';
 return "data:image/svg+xml;charset=UTF-8,"+encodeURIComponent(svg);
}
function setAvatarPreview(url){
 const img=$("#profile-avatar"),fallback=$("#profile-avatar-fallback");
 if(url){img.src=url;img.hidden=false;fallback.hidden=true;}
 else{img.removeAttribute("src");img.hidden=true;fallback.hidden=false;fallback.textContent=(member.display_name||member.username).slice(0,1).toUpperCase();}
}
function oldAvatarStoragePath(url){
 const marker="/storage/v1/object/public/yarnhub-avatars/";
 if(!url||!url.includes(marker))return null;
 try{const path=decodeURIComponent(url.split(marker)[1].split("?")[0]);return path.startsWith(viewer.id+"/")?path:null;}catch{return null;}
}
async function cleanupOldAvatar(url){
 const path=oldAvatarStoragePath(url);if(!path)return;
 const {error}=await supabase.storage.from("yarnhub-avatars").remove([path]);
 if(error)console.warn("Old avatar cleanup failed:",error.message);
}
async function saveAvatarUrl(url,successMessage){
 const oldUrl=member.avatar_url;
 const {error}=await supabase.from("profiles").update({avatar_url:url}).eq("id",member.id);
 if(error){$("#avatar-manager-status").textContent="Could not save picture: "+error.message;return false;}
 member.avatar_url=url;setAvatarPreview(url);await cleanupOldAvatar(oldUrl);
 $("#avatar-manager-status").textContent=successMessage;return true;
}
function renderAvatarPicker(){
 const grid=$("#avatar-picker-grid");grid.replaceChildren();
 yarnHubAvatars.forEach(([name,emoji,bg,accent])=>{
  const button=el("button","avatar-choice");button.type="button";button.title=name;
  const img=document.createElement("img");img.alt=name+" avatar";img.src=avatarData(name,emoji,bg,accent);
  const caption=el("span","",name.charAt(0).toUpperCase()+name.slice(1));button.append(img,caption);
  button.addEventListener("click",async()=>{
   const url=avatarData(name,emoji,bg,accent);const buttons=[...grid.querySelectorAll("button")];buttons.forEach(x=>x.disabled=true);
   $("#avatar-manager-status").textContent="Saving your avatar…";
   const saved=await saveAvatarUrl(url,"YarnHub avatar selected successfully.");
   buttons.forEach(x=>x.disabled=false);if(saved)$("#yarnhub-avatar-picker").hidden=true;
  });grid.append(button);
 });
}
async function uploadProfileAvatar(file){
 if(!file)return;
 const allowed=["image/jpeg","image/png","image/webp"];
 if(!allowed.includes(file.type)){ $("#avatar-manager-status").textContent="Choose a JPG, PNG or WebP image.";return; }
 if(file.size>2*1024*1024){$("#avatar-manager-status").textContent="That image is larger than 2 MB. Choose a smaller picture.";return;}
 const input=$("#profile-avatar-file");input.disabled=true;$("#avatar-manager-status").textContent="Uploading your picture…";
 const ext=file.type==="image/jpeg"?"jpg":file.type==="image/png"?"png":"webp";
 const path=viewer.id+"/"+crypto.randomUUID()+"."+ext;
 const {error:uploadError}=await supabase.storage.from("yarnhub-avatars").upload(path,file,{cacheControl:"3600",contentType:file.type,upsert:false});
 if(uploadError){input.disabled=false;$("#avatar-manager-status").textContent="Upload failed: "+uploadError.message;return;}
 const {data}=supabase.storage.from("yarnhub-avatars").getPublicUrl(path);
 const oldUrl=member.avatar_url;
 const {error:updateError}=await supabase.from("profiles").update({avatar_url:data.publicUrl}).eq("id",member.id);
 if(updateError){
  await supabase.storage.from("yarnhub-avatars").remove([path]);input.disabled=false;
  $("#avatar-manager-status").textContent="Picture uploaded but could not be saved: "+updateError.message;return;
 }
 member.avatar_url=data.publicUrl;setAvatarPreview(data.publicUrl);await cleanupOldAvatar(oldUrl);
 input.value="";input.disabled=false;$("#avatar-manager-status").textContent="Profile picture uploaded successfully.";
}
async function removeProfileAvatar(){
 if(!member.avatar_url){$("#avatar-manager-status").textContent="You do not have a profile picture to remove.";return;}
 const button=$("#remove-profile-avatar");button.disabled=true;$("#avatar-manager-status").textContent="Removing picture…";
 const oldUrl=member.avatar_url;
 const {error}=await supabase.from("profiles").update({avatar_url:null}).eq("id",member.id);
 button.disabled=false;
 if(error){$("#avatar-manager-status").textContent="Could not remove picture: "+error.message;return;}
 member.avatar_url=null;setAvatarPreview(null);await cleanupOldAvatar(oldUrl);
 $("#avatar-manager-status").textContent="Profile picture removed.";
}
function initAvatarManager(){
 $("#profile-avatar-manager").hidden=!isOwner;
 if(!isOwner)return;
 renderAvatarPicker();
 $("#profile-avatar-file").addEventListener("change",e=>uploadProfileAvatar(e.target.files?.[0]));
 $("#choose-yarnhub-avatar").addEventListener("click",()=>{$("#yarnhub-avatar-picker").hidden=!$("#yarnhub-avatar-picker").hidden;});
 $("#remove-profile-avatar").addEventListener("click",removeProfileAvatar);
}

function formatActive(seconds){const h=Math.floor(seconds/3600),d=Math.floor(h/24),m=Math.floor((seconds%3600)/60);return d?d+"d "+(h%24)+"h":h?h+"h "+m+"m":m+"m";}
async function loadRank(){
 const [progress,defs]=await Promise.all([
  supabase.rpc("yarnhub_get_member_rank_summary",{p_username:member.username}),
  supabase.from("yarnhub_rank_definitions").select("level,rank_name,active_seconds_required,lifetime_points_required,contributions_required").order("level")
 ]);
 if(progress.error||defs.error){$("#profile-rank").textContent="✦ YarnHub Member ✦";$("#rank-progress-label").textContent="Rank progress is temporarily unavailable.";return;}
 const isSelf=viewer?.id===member.id;
 rankData=progress.data||{active_seconds:isSelf?0:null,lifetime_points:0,seasonal_points:0,forum_contributions:0,current_rank:1};
 rankDefinitions=defs.data||[];
 const current=rankDefinitions.find(x=>x.level===rankData.current_rank)||rankDefinitions[0];
 const next=rankDefinitions.find(x=>x.level===rankData.current_rank+1);
 $("#profile-rank").textContent="✦ "+(current?.rank_name||"Pending")+" ✦";
 $("#profile-rank").dataset.level=String(current?.level||1);
 $("#profile-rank-detail").textContent="Rank "+(current?.level||1)+" of 10 · "+rankData.lifetime_points+" lifetime reputation points";
 $("#rank-active-time").textContent=isSelf?"Verified active time: "+formatActive(rankData.active_seconds):"Active time is tracked privately for rank progress.";
 $("#rank-points").textContent="Lifetime points: "+rankData.lifetime_points+" · Contributions: "+rankData.forum_contributions;
 if(!next){
  $("#rank-progress-label").textContent="Maximum rank achieved.";
  $("#rank-progress-fill").style.width="100%";
  $("#rank-next-step").textContent="You have reached YarnHub Immortal.";
 }else{
  $("#rank-next-step").textContent="Next rank requires "+formatActive(next.active_seconds_required)+" active time, "+next.lifetime_points_required+" lifetime points and "+next.contributions_required+" forum contributions.";
  if(!isSelf){
   $("#rank-progress-label").textContent="Progress includes private active-time tracking.";
   $("#rank-progress-fill").style.width="0%";
  }else{
   const ratios=[rankData.active_seconds/Math.max(1,next.active_seconds_required),rankData.lifetime_points/Math.max(1,next.lifetime_points_required),rankData.forum_contributions/Math.max(1,next.contributions_required)];
   const pct=Math.max(0,Math.min(100,Math.floor(Math.min(...ratios)*100)));
   $("#rank-progress-label").textContent=current.rank_name+" → "+next.rank_name+" · "+pct+"%";
   $("#rank-progress-fill").style.width=pct+"%";
  }
 }
}
async function loadVipBadge(){const badge=$("#profile-vip-badge");if(!viewer){badge.hidden=true;return;}const {data,error}=await supabase.rpc("yarnhub_get_member_vip_badge",{p_username:member.username});badge.hidden=!!error||data!==true;}
async function loadFarmAchievements(){
 const box=$("#profile-farm-achievements");if(!box)return;
 if(!viewer){box.textContent="Sign in to view farm achievements.";return;}
 const {data,error}=await supabase.rpc("yarnhub_get_farm_achievements",{p_username:member.username});
 box.replaceChildren();
 if(error){box.textContent="Farm achievements are unavailable right now.";return;}
 if(!data?.length){box.textContent="No farm badges earned yet.";return;}
 data.forEach(item=>{
  const badge=document.createElement("span");badge.className="profile-farm-badge";
  badge.textContent=item.badge_icon+" "+item.title;badge.title=item.description;
  box.append(badge);
 });
}
async function loadCounts(){
 const [topics,replies,friends,loves,likes,views]=await Promise.all([
  supabase.from("forum_topics").select("id",{count:"exact",head:true}).eq("author_id",member.id),
  supabase.from("forum_replies").select("id",{count:"exact",head:true}).eq("author_id",member.id),
  supabase.from("friend_requests").select("id",{count:"exact",head:true}).eq("status","accepted").or("requester_id.eq."+member.id+",recipient_id.eq."+member.id),
  supabase.from("profile_love_events").select("id",{count:"exact",head:true}).eq("profile_user_id",member.id),
  supabase.from("profile_likes").select("actor_id",{count:"exact",head:true}).eq("profile_user_id",member.id),
  viewer?supabase.from("member_profile_views").select("id",{count:"exact",head:true}).eq("profile_user_id",member.id):Promise.resolve({count:null})
 ]);
 $("#stat-topics").textContent=topics.count??"—";$("#stat-replies").textContent=replies.count??"—";$("#stat-friends").textContent=friends.count??"—";$("#stat-likes").textContent=likes.count??0;$("#stat-love").textContent=loves.count??0;$("#stat-views").textContent=views.count??"Sign in to view";
}
let guestbookPage=0,activityPage=0;
const PROFILE_PAGE_SIZE=10;
function renderPager(boxId,page,hasMore,onPage){
 let pager=document.getElementById(boxId);
 if(!pager){pager=el("div","profile-pagination");pager.id=boxId;}
 pager.replaceChildren();
 if(page===0&&!hasMore){pager.hidden=true;return pager;}
 pager.hidden=false;
 const prev=el("button","profile-page-button","Previous");prev.type="button";prev.disabled=page===0;prev.addEventListener("click",()=>onPage(page-1));
 const label=el("span","profile-page-label","Page "+(page+1));
 const next=el("button","profile-page-button","Next");next.type="button";next.disabled=!hasMore;next.addEventListener("click",()=>onPage(page+1));
 pager.append(prev,label,next);return pager;
}
async function loadGuestbook(){
 const box=$("#guestbook-entries"),offset=guestbookPage*PROFILE_PAGE_SIZE;
 const {data,error}=await supabase.from("profile_guestbook").select("id,author_id,message,created_at").eq("profile_user_id",member.id).order("created_at",{ascending:false}).range(offset,offset+PROFILE_PAGE_SIZE);
 box.replaceChildren();
 if(error){box.append(el("p","profile-empty","Guestbook is unavailable right now."));return;}
 const rows=data||[],hasMore=rows.length>PROFILE_PAGE_SIZE,visible=rows.slice(0,PROFILE_PAGE_SIZE);
 if(!visible.length){box.append(el("p","profile-empty",guestbookPage?"No older guestbook messages.":"No guestbook messages yet."));}
 const ids=[...new Set(visible.map(x=>x.author_id))];
 const {data:authors}=ids.length?await supabase.from("profiles").select("id,username,display_name").in("id",ids):{data:[]};
 const map=new Map((authors||[]).map(x=>[x.id,x]));
 visible.forEach(row=>{
  const article=el("article","guestbook-entry"),author=map.get(row.author_id),p=el("p","");
  const a=el("a","profile-text-link",author?.display_name||author?.username||"YarnHub member");
  if(author?.username){a.href="profile.html?username="+encodeURIComponent(author.username);}else{a.removeAttribute("href");}
  p.append(a,document.createTextNode(": "+row.message));article.append(p,el("small","",relativeDate(row.created_at)));
  if(viewer?.id===member.id||viewer?.id===row.author_id){
   const del=el("button","guestbook-delete","Delete");del.type="button";
   del.addEventListener("click",async()=>{del.disabled=true;const {error}=await supabase.from("profile_guestbook").delete().eq("id",row.id);if(error){del.disabled=false;alert(error.message);}else{await loadGuestbook();}});
   article.append(del);
  }
  box.append(article);
 });
 const pager=renderPager("guestbook-pagination",guestbookPage,hasMore,next=>{guestbookPage=Math.max(0,next);loadGuestbook();});
 box.after(pager);
}
async function loadActions(){
 const box=$("#profile-latest-actions"),offset=activityPage*PROFILE_PAGE_SIZE,fetchCount=offset+PROFILE_PAGE_SIZE+1;
 const [topics,replies]=await Promise.all([
  supabase.from("forum_topics").select("id,title,created_at").eq("author_id",member.id).order("created_at",{ascending:false}).limit(fetchCount),
  supabase.from("forum_replies").select("id,topic_id,body,created_at").eq("author_id",member.id).order("created_at",{ascending:false}).limit(fetchCount)
 ]);
 box.replaceChildren();
 if(topics.error||replies.error){box.append(el("p","profile-empty","Recent activity is unavailable right now."));return;}
 const rows=[...(topics.data||[]).map(x=>({...x,kind:"topic"})),...(replies.data||[]).map(x=>({...x,kind:"reply"}))]
  .sort((a,b)=>new Date(b.created_at)-new Date(a.created_at));
 const visible=rows.slice(offset,offset+PROFILE_PAGE_SIZE),hasMore=rows.length>offset+PROFILE_PAGE_SIZE;
 if(!visible.length){box.append(el("p","profile-empty",activityPage?"No older public forum activity.":"No public forum activity yet."));}
 visible.forEach(row=>{
  const p=el("p","profile-action-row");
  const a=el("a","profile-text-link",row.kind==="topic"?"Created topic: "+row.title:"Replied: "+String(row.body||"").slice(0,100));
  a.href=row.kind==="topic"?"forum.html?topic="+row.id:"forum.html?topic="+row.topic_id;
  p.append(a,document.createTextNode(" · "+relativeDate(row.created_at)));box.append(p);
 });
 const pager=renderPager("activity-pagination",activityPage,hasMore,next=>{activityPage=Math.max(0,next);loadActions();});
 box.after(pager);
}
function remainingTime(value){
 const ms=Math.max(0,new Date(value).getTime()-Date.now());
 const hours=Math.floor(ms/3600000),minutes=Math.ceil((ms%3600000)/60000);
 return hours?hours+"h "+minutes+"m":Math.max(1,minutes)+"m";
}
async function loadReactions(){
 if(!viewer||isOwner){$("#profile-actions").hidden=isOwner;return;}
 const [{data:love},{data:like}]=await Promise.all([
  supabase.from("profile_love_events").select("created_at").eq("profile_user_id",member.id).eq("actor_id",viewer.id).order("created_at",{ascending:false}).limit(1).maybeSingle(),
  supabase.from("profile_likes").select("actor_id").eq("profile_user_id",member.id).eq("actor_id",viewer.id).maybeSingle()
 ]);
 if(love?.created_at){
  const next=new Date(new Date(love.created_at).getTime()+86400000);
  const cooling=next.getTime()>Date.now();
  $("#profile-love").disabled=cooling;
  $("#profile-love").textContent=cooling?"🧡 Love sent · "+remainingTime(next.toISOString()):"🧡 Give Love";
  $("#profile-love").title=cooling?"You can give Love again after "+next.toLocaleString():"Give this member Love";
 }else{$("#profile-love").disabled=false;$("#profile-love").textContent="🧡 Give Love";}
 $("#profile-like").disabled=!!like;
 $("#profile-like").textContent=like?"♥ Liked · One-time":"♥ Like";
 $("#profile-like").title=like?"You have already liked this member. Likes cannot be repeated or withdrawn.":"Like this member once";
}
async function boot(){
 if(!username){$("#profile-display-name").textContent="Member not found";$("#profile-status").textContent="No UserID was provided.";return;}
 const {data:{session}}=await supabase.auth.getSession();viewer=session?.user||null;
 const {data:payload,error}=await supabase.rpc("yarnhub_get_member_profile",{p_username:username});
 if(payload?.private_account){
  document.title="Private Account | YarnHub";
  const shell=document.querySelector(".profile-shell");
  shell.innerHTML='<header class="member-top"><a class="member-brand" href="dashboard.html">Yarn<span>Hub</span></a><nav class="member-nav"><a href="dashboard.html">Home</a><a href="forum.html">Forum</a></nav></header><section class="profile-titlebar"><h1>Private Account</h1><p>YarnHub account privacy</p></section><section class="profile-card" style="margin:18px;padding:22px;text-align:center"><div style="font-size:2rem" aria-hidden="true">🔒</div><h2>Private Account</h2><p>This account is reserved for YarnHub Owner use.</p><a class="profile-save" href="dashboard.html" style="display:inline-block;text-decoration:none;padding:10px 16px;border-radius:7px">Return to YarnHub</a></section>';
  return;
}
if(error||!payload?.profile){$("#profile-display-name").textContent="Profile not found";$("#profile-status").textContent=error?.message||"This member profile could not be found.";return;}
 member=payload.profile;isOwner=payload.is_owner===true;details=payload.details||{};
 const ownerTitle=$("#profile-owner-title");ownerTitle.hidden=member.platform_role!=="owner";
 privacySettings=payload.privacy_settings||{};profileAccess=payload;
 document.title=(member.display_name||member.username)+"'s Profile | YarnHub";
 $("#profile-title").textContent=(member.display_name||member.username)+"'s Profile";
 $("#profile-display-name").textContent=member.display_name||member.username;$("#profile-handle").textContent="@"+member.username;$("#profile-member-number").textContent="Member ID: "+(member.member_number==null?"—":"YH"+String(member.member_number).padStart(6,"0"));$("#profile-where").textContent="YarnHub · "+(member.country||"Africa");
 $("#profile-bio").textContent=member.bio||details.about_me||"";
 $("#profile-mood").textContent=details.mood?"Mood: "+details.mood:"";
 if(details.motto){$("#motto-section").hidden=false;$("#profile-motto-title").textContent=member.display_name||member.username;$("#profile-motto").textContent=details.motto;}
 setAvatarPreview(member.avatar_url);initAvatarManager();
  const signature=String(details.signature||"").trim();$("#profile-signature").textContent=signature;$("#profile-signature").hidden=!signature;
 $("#stat-country").textContent=member.country||"—";$("#stat-joined").textContent=new Date(member.created_at).toLocaleDateString();
 $("#latest-actions-title").textContent=(member.display_name||member.username)+"'s Latest Actions";
 $("#guestbook-title").textContent="Guestbook ("+member.username+")";
 $("#profile-timeline").href="forum.html?author="+encodeURIComponent(member.username);
 $("#profile-actions").hidden=isOwner;
 if(!isOwner){$("#profile-pm").href="inbox.html?to="+encodeURIComponent(member.username);}
 if(viewer&&!isOwner){await supabase.from("member_profile_views").insert({profile_user_id:member.id,viewer_id:viewer.id});}
 $("#profile-edit-area").hidden=!isOwner;
 $("#profile-wallet-actions").hidden=!viewer||isOwner;
 $("#profile-send-wallet").href="member-transfer.html?username="+encodeURIComponent(member.username);
 $("#site-settings-owner-note").hidden=isOwner;
 $("#site-profile-links").hidden=!isOwner;
 if(isOwner){fillEditForm();renderPrivacySettings();}
 $("#guestbook-form").hidden=!viewer||isOwner;
 await Promise.all([loadCounts(),loadGuestbook(),loadActions(),loadReactions(),loadRank(),loadVipBadge(),loadFarmAchievements(),loadWalletPresence(),loadNicknameStyle(),loadPremiumProfileLocks()]);
 setInterval(()=>{if(document.visibilityState==="visible"){loadWalletPresence();loadReactions();}},60000);
 $("#profile-info-list").replaceChildren();
 infoRow("Real Name",details.real_name);infoRow("City",details.city);infoRow("Country",member.country);infoRow("Likes",details.likes_text);infoRow("Dislikes",details.dislikes_text);infoRow("Good Habits",details.good_habits);infoRow("Bad Habits",details.bad_habits);infoRow("Music",details.music);infoRow("Sport",details.sport);infoRow("Profession",details.profession);infoRow("About Me",details.about_me||member.bio);
 if(!$("#profile-info-list").children.length)$("#profile-info-list").append(el("p","profile-empty","This member has not added personal information yet."));
}
function fillEditForm(){
 const f=$("#profile-edit-form");const vals={country:member.country,...details};
 Object.entries(vals).forEach(([k,v])=>{if(f.elements[k])f.elements[k].value=v||"";});
}
function renderPrivacySettings(){
 const card=$("#profile-privacy-card"),fields=$("#privacy-fields"),form=$("#profile-privacy-form");
 card.hidden=!isOwner;fields.replaceChildren();
 const current={...defaultPrivacy,...privacySettings};
 privacyFields.forEach(([key,label])=>{
  const wrap=el("label","privacy-field"),name=el("span","",label),select=document.createElement("select");
  select.name=key;
  [["public","Everyone"],["members","Registered members"],["friends","Friends only · VIP"],["private","Only me"]].forEach(([value,title])=>{
   const option=document.createElement("option");option.value=value;option.textContent=title;
   if(value==="friends"&&!profileAccess.can_manage_vip_privacy)option.disabled=true;
   select.append(option);
  });
  select.value=current[key]||"private";
  wrap.append(name,select);fields.append(wrap);
 });
 updatePrivacyTrial();
 if(profileAccess.trial_active){
  const expires=new Date(profileAccess.trial_expires_at).getTime();
  if(window.profilePrivacyTimer)clearInterval(window.profilePrivacyTimer);
  window.profilePrivacyTimer=setInterval(()=>{
   const left=Math.max(0,Math.ceil((expires-Date.now())/1000));
   if(left<=0){clearInterval(window.profilePrivacyTimer);window.profilePrivacyTimer=null;profileAccess.trial_active=false;profileAccess.can_manage_vip_privacy=!!profileAccess.is_vip;renderPrivacySettings();return;}
   updatePrivacyTrial(left);
  },1000);
 }
}
function updatePrivacyTrial(secondsOverride){
 const banner=$("#privacy-trial-banner");if(!banner)return;
 if(profileAccess.is_vip){banner.textContent="◆ VIP privacy controls are active. Friends-only visibility is unlocked.";return;}
 if(profileAccess.trial_active){
  const left=secondsOverride??Math.max(0,Math.ceil((new Date(profileAccess.trial_expires_at).getTime()-Date.now())/1000));
  const mm=String(Math.floor(left/60)).padStart(2,"0"),ss=String(left%60).padStart(2,"0");
  banner.textContent="Your free VIP privacy trial is active: "+mm+":"+ss+" remaining. Friends-only settings unlock during this trial.";
 }else banner.textContent="Your 10-minute free trial has ended. Basic privacy settings remain free; Friends-only controls are for VIP members.";
}
$("#profile-privacy-form").addEventListener("submit",async e=>{
 e.preventDefault();const form=e.currentTarget,button=form.querySelector("button");button.disabled=true;$("#privacy-status").textContent="Saving privacy settings…";
 const next={};privacyFields.forEach(([key])=>next[key]=form.elements[key].value);
 const {data,error}=await supabase.rpc("yarnhub_save_profile_privacy",{p_field_visibility:next});
 button.disabled=false;
 if(error){$("#privacy-status").textContent=error.message;return;}
 privacySettings=next;profileAccess.trial_active=!!data?.trial_active;profileAccess.is_vip=!!data?.is_vip;profileAccess.can_manage_vip_privacy=profileAccess.trial_active||profileAccess.is_vip;
 $("#privacy-status").textContent="Your privacy settings have been saved.";
 renderPrivacySettings();
});
$("#profile-edit-form").addEventListener("submit",async e=>{
 e.preventDefault();const f=e.currentTarget,btn=f.querySelector("button");btn.disabled=true;$("#profile-edit-status").textContent="Saving…";
 const fd=new FormData(f),profileUpdate={country:String(fd.get("country")).trim()};
 const detailFields=["real_name","city","mood","motto","signature","likes_text","dislikes_text","good_habits","bad_habits","music","sport","profession","about_me"];
 const detailUpdate={user_id:member.id};detailFields.forEach(k=>detailUpdate[k]=String(fd.get(k)||"").trim()||null);
 const [p,d]=await Promise.all([supabase.from("profiles").update(profileUpdate).eq("id",member.id),supabase.from("member_profile_details").upsert(detailUpdate,{onConflict:"user_id"})]);
 btn.disabled=false;if(p.error||d.error){$("#profile-edit-status").textContent="Could not save: "+(p.error||d.error).message;return;}
 $("#profile-edit-status").textContent="Profile saved.";location.reload();
});
$("#guestbook-form").addEventListener("submit",async e=>{
 e.preventDefault();const msg=$("#guestbook-message").value.trim();if(!msg)return;const btn=e.currentTarget.querySelector("button");btn.disabled=true;
 const {error}=await supabase.from("profile_guestbook").insert({profile_user_id:member.id,author_id:viewer.id,message:msg});
 btn.disabled=false;if(error){$("#guestbook-status").textContent=error.message;return;}$("#guestbook-message").value="";$("#guestbook-status").textContent="Guestbook message added.";await loadGuestbook();
});
$("#profile-love").addEventListener("click",async()=>{
 if(!viewer){showStatus("Sign in to give Love.");return;}
 const button=$("#profile-love");button.disabled=true;showStatus("Sending Love…");
 const {data,error}=await supabase.rpc("yarnhub_give_profile_love",{p_profile_user_id:member.id});
 if(error){showStatus(error.message);button.disabled=false;return;}
 if(data?.success){showStatus("Love sent successfully. You can give Love again in 24 hours.");}
 else{showStatus("You have already given Love. Available again "+new Date(data.next_available_at).toLocaleString()+".");}
 await Promise.all([loadCounts(),loadReactions()]);
});
$("#profile-like").addEventListener("click",async()=>{
 if(!viewer){showStatus("Sign in to Like this profile.");return;}
 const button=$("#profile-like");button.disabled=true;showStatus("Saving Like…");
 const {data,error}=await supabase.rpc("yarnhub_like_profile",{p_profile_user_id:member.id});
 if(error){showStatus(error.message);button.disabled=false;return;}
 showStatus(data?.already_liked?"You have already liked this member.":"You liked this member. This Like is permanent.");
 await Promise.all([loadCounts(),loadReactions()]);
});
function initProfileTabs(){
 const tabs=[...document.querySelectorAll("[data-profile-tab]")];
 const panels=[...document.querySelectorAll("[data-profile-panel]")];
 function activate(name,focus=false){
  tabs.forEach(tab=>{const active=tab.dataset.profileTab===name;tab.classList.toggle("is-active",active);tab.setAttribute("aria-selected",String(active));tab.tabIndex=active?0:-1;if(active&&focus)tab.focus();});
  panels.forEach(panel=>{panel.hidden=panel.dataset.profilePanel!==name;});
 }
 tabs.forEach((tab,index)=>{
  tab.addEventListener("click",()=>activate(tab.dataset.profileTab));
  tab.addEventListener("keydown",event=>{if(!["ArrowLeft","ArrowRight","Home","End"].includes(event.key))return;event.preventDefault();let next=index;if(event.key==="ArrowRight")next=(index+1)%tabs.length;if(event.key==="ArrowLeft")next=(index-1+tabs.length)%tabs.length;if(event.key==="Home")next=0;if(event.key==="End")next=tabs.length-1;activate(tabs[next].dataset.profileTab,true);});
 });
 document.querySelectorAll("[data-open-profile-tab]").forEach(link=>link.addEventListener("click",()=>activate(link.dataset.openProfileTab)));
 const initial=location.hash==="#panel-site"?"site":"basic";activate(initial);
}
initProfileTabs();
boot();
