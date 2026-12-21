import { supabase } from "./yarnhub-client.js?v=20261215-avatar-square";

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
function infoRow(label,value){if(value===null||value===undefined||String(value).trim()==="")return;const p=el("div","profile-info-row");const b=el("strong","",label);const v=el("span","",String(value));p.append(b,v);$("#profile-info-list").append(p);}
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
 const latest=$("#latest-actions"),guestbookNote=$("#guestbook-locked-note"),guestbookForm=$("#guestbook-form");
 if(!isOwner){latest.hidden=true;guestbookForm.hidden=true;}
 const {data,error}=await supabase.rpc("yarnhub_get_premium_profile_locks",{p_username:member.username});
 if(error||!data){
  if(!isOwner){
   $("#profile-latest-actions").replaceChildren(el("p","profile-empty","Latest activity privacy could not be verified."));
   if(guestbookNote){guestbookNote.hidden=false;guestbookNote.textContent="Guestbook visibility could not be verified.";}
  }
  if(guestbookForm)guestbookForm.hidden=true;
  return;
 }
 premiumProfileLocks={lock_latest_actions:data.lock_latest_actions===true,lock_guestbook:data.lock_guestbook===true};
 const lockActions=premiumProfileLocks.lock_latest_actions&&!isOwner;
 latest.hidden=lockActions;
 if(lockActions)$("#profile-latest-actions").replaceChildren(el("p","profile-empty","This member has locked their latest actions."));
 const lockGuestbook=premiumProfileLocks.lock_guestbook&&!isOwner;
 if(guestbookNote)guestbookNote.hidden=!lockGuestbook;
 if(guestbookNote&&lockGuestbook)guestbookNote.textContent="This member has made their guestbook private.";
 if(guestbookForm)guestbookForm.hidden=!viewer||isOwner||lockGuestbook;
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
  $("#profile-credits").textContent="Unavailable";
  if(error)console.warn("Profile wallet/presence:",error.message);return;
 }
 $("#profile-credits").textContent=Number(data.yarnhub_coins??data.credits??0).toLocaleString("en-NG");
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
async function readAvatarDimensions(file){
 const objectUrl=URL.createObjectURL(file);
 try{
  const image=new Image();
  await new Promise((resolve,reject)=>{image.onload=resolve;image.onerror=reject;image.src=objectUrl;});
  return {width:image.naturalWidth,height:image.naturalHeight};
 }finally{URL.revokeObjectURL(objectUrl);}
}
async function uploadProfileAvatar(file){
 if(!file)return;
 const allowed=["image/jpeg","image/png","image/webp"];
 if(!allowed.includes(file.type)){ $("#avatar-manager-status").textContent="Choose a JPG, PNG or WebP image.";return; }
 if(file.size>2*1024*1024){$("#avatar-manager-status").textContent="That image is larger than 2 MB. Choose a smaller picture.";return;}
 $("#avatar-manager-status").textContent="Checking image dimensions…";
 let dimensions;
 try{dimensions=await readAvatarDimensions(file);}catch{$("#avatar-manager-status").textContent="This picture could not be opened. Choose another JPG, PNG or WebP image.";return;}
 if(dimensions.width<200||dimensions.height<200){$("#avatar-manager-status").textContent="Your picture must be at least 200 × 200 pixels. Recommended: 400 × 600.";return;}
 if(dimensions.height<dimensions.width){$("#avatar-manager-status").textContent="Please upload a portrait photo (taller than it is wide). Recommended: 400 × 600 pixels.";return;}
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
 const {data,error}=await supabase.rpc("yarnhub_get_member_status",{p_username:member.username});
 const badge=$("#profile-rank");
 if(error||!data){badge.textContent="✦ YarnHub Member ✦";$("#profile-rank-detail").hidden=true;return;}
 const rankName=data.rank_name||"Newbie";
 badge.replaceChildren();
 const bucket=data.rank_badge_bucket,path=data.rank_badge_path;
 if(bucket==="yarnhub-official-badges"&&path){
  const {data:asset}=supabase.storage.from(bucket).getPublicUrl(path);
  if(asset?.publicUrl){const img=el("img","profile-rank-badge-image");img.src=asset.publicUrl;img.alt=rankName+" badge";badge.append(img);}
 }
 badge.append(document.createTextNode("✦ "+rankName+" ✦"));
 if(data.is_immortal){
  const special=el("span","profile-special-status"," · IMMORTAL");
  badge.append(special);
  if(data.immortal_badge_bucket==="yarnhub-official-badges"&&data.immortal_badge_path){
   const {data:asset}=supabase.storage.from(data.immortal_badge_bucket).getPublicUrl(data.immortal_badge_path);
   if(asset?.publicUrl){const img=el("img","profile-rank-badge-image");img.src=asset.publicUrl;img.alt="Immortal badge";badge.append(img);}
  }
 }
 badge.dataset.level=String(data.rank_level||1);
 $("#profile-rank-detail").hidden=false;
 $("#profile-rank-detail").textContent=data.is_immortal?"Status Level "+(data.rank_level||1)+" of 10 · Special admin-awarded status":"Status Level "+(data.rank_level||1)+" of 10";
}

async function loadActiveProfileDesign(){
 const intro=$(".profile-intro"),cover=$(".profile-cover"),avatarWrap=$(".profile-avatar-wrap"),name=$("#profile-display-name");
 if(!intro||!cover||!avatarWrap)return;
 const {data,error}=await supabase.functions.invoke("yarnhub-profile-design-assets",{body:{username:member.username}});
 if(error){console.warn("Profile appearance unavailable:",error.message);return;}
 if(!data?.active||!data.design_config)return;
 const config=data.design_config,urls=data.asset_urls||{};
 const presets={
  emerald:"linear-gradient(135deg,#153e2c,#28563d)",
  royal_gold:"linear-gradient(135deg,#253c2c,#7a5a28)",
  forest:"linear-gradient(135deg,#0d2a20,#27513a)",
  midnight:"linear-gradient(135deg,#091b17,#172f29)"
 };
 const preset=presets[config.background_preset]||presets.emerald;
 intro.style.setProperty("--member-profile-accent",/^#[0-9a-f]{6}$/i.test(config.accent_color||"")?config.accent_color:"#d7b45e");
 intro.style.backgroundImage="linear-gradient(#10251d22,#10251d22),"+preset;
 intro.dataset.customLayout=["classic","compact","expanded"].includes(config.layout)?config.layout:"classic";
 const backgroundUrl=urls.backgrounds?.[config.background_asset_id];
 if(backgroundUrl)intro.style.backgroundImage="linear-gradient(#10251d35,#10251d35),url('"+backgroundUrl+"'),"+preset;
 const coverUrl=urls.backgrounds?.[config.cover_asset_id];
 cover.style.backgroundImage=coverUrl?"linear-gradient(#10251d22,#10251d22),url('"+coverUrl+"')":preset;
 cover.style.backgroundSize="cover";
 cover.style.backgroundPosition=["center","top","bottom"].includes(config.cover_position)?config.cover_position:"center";
 const oldFrame=avatarWrap.querySelector(".profile-custom-frame");
 if(oldFrame)oldFrame.remove();
 const frameMetadata=data.frame_metadata||{};
 avatarWrap.dataset.customFrame=frameMetadata.visual_style||"";
 if(urls.frame){
  const frame=document.createElement("img");frame.className="profile-custom-frame";frame.src=urls.frame;frame.alt="Selected profile frame";frame.setAttribute("aria-hidden","true");avatarWrap.append(frame);
 }else if(frameMetadata.visual_style){
  const frame=document.createElement("span");frame.className="profile-custom-frame profile-custom-frame-css";frame.dataset.style=frameMetadata.visual_style;frame.setAttribute("aria-hidden","true");avatarWrap.append(frame);
 }
 avatarWrap.querySelectorAll(".profile-custom-effect").forEach(node=>node.remove());
 name?.classList.remove("profile-name-effect");
 name?.style.removeProperty("text-shadow");
 name?.style.removeProperty("--member-profile-accent");
 const effectIds=Array.isArray(config.effect_ids)?config.effect_ids:[];
 const effectMetadata=data.effect_metadata||{};
 for(const effectId of effectIds){
  const effect=effectMetadata[effectId],url=urls.effects?.[effectId];
  if(!effect)continue;
  if(effect.category==="name_effect"){
   name?.classList.add("profile-name-effect");
   name?.style.setProperty("--member-profile-accent",intro.style.getPropertyValue("--member-profile-accent"));
   continue;
  }
  if(url){
   const image=document.createElement("img");
   image.className="profile-custom-effect profile-effect-"+String(effect.category||"").replace(/[^a-z0-9_-]/gi,"");
   image.src=url;image.alt="";image.setAttribute("aria-hidden","true");
   avatarWrap.append(image);
  }else{
   const visual=document.createElement("span");
   visual.className="profile-custom-effect profile-effect-"+String(effect.category||"").replace(/[^a-z0-9_-]/gi,"")+" profile-effect-css";
   visual.setAttribute("aria-hidden","true");avatarWrap.append(visual);
  }
 }
 intro.querySelectorAll(".profile-custom-layout-style").forEach(node=>node.remove());
 const style=document.createElement("style");style.className="profile-custom-layout-style";
 style.textContent=".profile-intro{border-color:var(--member-profile-accent,#d7b45e)!important}.profile-intro .profile-avatar-wrap{border-color:var(--member-profile-accent,#d7b45e)!important}.profile-custom-frame{position:absolute;inset:-13px;width:calc(100% + 26px);height:calc(100% + 26px);object-fit:fill;pointer-events:none;z-index:4}.profile-custom-frame-css{position:absolute;inset:-8px;border:4px double #d7b45e;border-radius:14px;pointer-events:none;z-index:4}.profile-custom-frame-css[data-style=royal_gold]{border:5px solid #d7b45e;box-shadow:0 0 0 7px #7b5b25}.profile-custom-frame-css[data-style=neon_aura]{border:3px solid #66f4ff;box-shadow:0 0 18px #66f4ff,0 0 28px #a45cff}.profile-custom-frame-css[data-style=crimson_royal]{border:4px double #c63848;box-shadow:0 0 0 7px #651c2c}.profile-custom-effect{position:absolute;inset:-17px;width:calc(100% + 34px);height:calc(100% + 34px);object-fit:contain;pointer-events:none;z-index:3}.profile-effect-css{display:block}.profile-effect-premium_crown{inset:-35px 0 auto;width:74px;height:74px;margin:auto}.profile-effect-premium_crown.profile-effect-css:before{content:'♛';position:absolute;top:-22px;left:0;right:0;color:#f2cf70;font-size:38px;text-align:center;text-shadow:0 0 9px #f2cf70}.profile-effect-golden_particles.profile-effect-css:before{content:'✦ · ✧';position:absolute;inset:-10px;color:#f4d47c;font-size:22px;text-shadow:0 0 8px #e8c66c}.profile-effect-avatar_glow{filter:drop-shadow(0 0 10px var(--member-profile-accent,#d7b45e))}.profile-effect-animated_border{inset:-18px;width:calc(100% + 36px);height:calc(100% + 36px)}.profile-effect-animated_border.profile-effect-css{border:3px solid #e8c66c;border-radius:15px;animation:yh-profile-effect-border 3s linear infinite}@keyframes yh-profile-effect-border{to{filter:hue-rotate(360deg)}}.profile-name-effect{text-shadow:0 0 10px var(--member-profile-accent,#d7b45e),0 0 18px var(--member-profile-accent,#d7b45e)}@media(prefers-reduced-motion:reduce){.profile-effect-animated_border.profile-effect-css{animation:none;border-color:var(--member-profile-accent,#d7b45e)}}.profile-intro[data-custom-layout=compact] .profile-wallet,.profile-intro[data-custom-layout=compact] .profile-bio{font-size:.9em}.profile-intro[data-custom-layout=expanded] .profile-bio{max-width:850px;margin-left:auto;margin-right:auto}";
 intro.append(style);
}
async function loadVipBadge(){const badge=$("#profile-vip-badge");if(!viewer){badge.hidden=true;return;}const {data,error}=await supabase.rpc("yarnhub_get_member_vip_badge",{p_username:member.username});badge.hidden=!!error||data!==true;}
async function loadFarmAchievements(){
 const box=$("#profile-farm-achievements");if(!box)return;
 if(!viewer){box.textContent="Sign in to view farm achievements.";return;}
 const {data,error}=await supabase.rpc("yarnhub_get_farm_achievements",{p_username:member.username});
 box.replaceChildren();
 if(error){box.textContent="Farm achievements are unavailable right now.";return;}
 if(!data?.length){box.textContent="No farm badges earned yet.";return;}
 data.filter(item=>item.earned===true).forEach(item=>{
  const badge=document.createElement("span");badge.className="profile-farm-badge";
  badge.textContent=item.badge_icon+" "+item.title;badge.title=item.description;
  box.append(badge);
 });
}
async function loadCounts(){
 const [topics,replies,interactions,views,guestbook]=await Promise.all([
  supabase.from("forum_topics").select("id",{count:"exact",head:true}).eq("author_id",member.id),
  supabase.from("forum_replies").select("id",{count:"exact",head:true}).eq("author_id",member.id),
  supabase.rpc("yarnhub_get_profile_interaction_counts",{p_username:member.username}),
  supabase.rpc("yarnhub_get_profile_view_count",{p_username:member.username}),
  supabase.from("profile_guestbook").select("id",{count:"exact",head:true}).eq("profile_user_id",member.id)
 ]);
 $("#stat-topics").textContent=topics.count??"—";
 $("#stat-replies").textContent=replies.count??"—";
 $("#stat-friends").textContent=profileAccess.friend_count??0;
 $("#stat-likes").textContent=interactions.error?"—":(interactions.data?.likes??0);
 $("#stat-love").textContent=interactions.error?"—":(interactions.data?.love??0);
 $("#stat-views").textContent=views.error?"—":(views.data??0);
 $("#yh-profile-likes").textContent=interactions.error?"—":Number(interactions.data?.likes??0).toLocaleString("en-NG");
 $("#yh-profile-love").textContent=interactions.error?"—":Number(interactions.data?.love??0).toLocaleString("en-NG");
 $("#yh-profile-guestbook-count").textContent=guestbook.error?"—":Number(guestbook.count??0).toLocaleString("en-NG");
 $("#profile-friends-count").textContent=profileAccess.friend_count??0;
 $("#profile-followers-count").textContent=profileAccess.follower_count??0;
 $("#profile-following-count").textContent=profileAccess.following_count??0;
}
let activityPage=0;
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
 const box=$("#guestbook-entries");
 const more=$("#guestbook-see-more");
 if(more)more.href="profile-guestbook.html?username="+encodeURIComponent(member.username);
 box.replaceChildren();
 const {data:locks,error:lockError}=await supabase.rpc("yarnhub_get_premium_profile_locks",{p_username:member.username});
 if(lockError||!locks){
  if(more)more.hidden=true;
  box.append(el("p","profile-empty","Guestbook visibility could not be verified. Please try again later."));
  return;
 }
 if(!isOwner&&locks.lock_guestbook===true){
  if(more)more.hidden=true;
  box.append(el("p","profile-empty","This member has made their guestbook private."));
  return;
 }
 if(more)more.hidden=false;
 const {data,error}=await supabase.from("profile_guestbook").select("id,author_id,message,created_at").eq("profile_user_id",member.id).order("created_at",{ascending:false}).limit(1);
 if(error){box.append(el("p","profile-empty","Guestbook is unavailable right now."));return;}
 const row=data?.[0];
 if(!row){box.append(el("p","profile-empty","No guestbook messages yet. Be the first to leave a message."));return;}
 const [{data:author},{data:reply}]=await Promise.all([
  supabase.from("profiles").select("id,username,display_name").eq("id",row.author_id).maybeSingle(),
  supabase.from("profile_guestbook_replies").select("message,created_at").eq("guestbook_entry_id",row.id).maybeSingle()
 ]);
 const article=el("article","guestbook-entry"),p=el("p","");
 const a=el("a","profile-text-link",author?.display_name||author?.username||"YarnHub member");
 if(author?.username)a.href="profile.html?username="+encodeURIComponent(author.username);
 p.append(a,document.createTextNode(": "+row.message));
 article.append(p,el("small","",relativeDate(row.created_at)));
 if(reply?.message){
  const response=el("div","guestbook-owner-reply");
  response.append(el("strong","","Owner's reply"),el("p","",reply.message),el("small","",relativeDate(reply.created_at)));
  article.append(response);
 }
 box.append(article);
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
 if(!viewer||profileAccess.is_blocking||profileAccess.is_blocked_by){$("#profile-actions").hidden=true;return;}
 const {data,error}=await supabase.rpc("yarnhub_get_profile_interaction_counts",{p_username:member.username});
 if(error||!data){$("#profile-actions").hidden=true;showStatus("Profile interaction controls are temporarily unavailable.");return;}
 $("#profile-actions").hidden=false;
 $("#profile-pm").hidden=isOwner;
 $("#profile-like").hidden=isOwner;
 const loveAt=data.viewer_love_last_at;
 if(loveAt){
  const next=new Date(new Date(loveAt).getTime()+86400000);
  const cooling=next.getTime()>Date.now();
  $("#profile-love").disabled=cooling;
  $("#profile-love").textContent=cooling?"🧡 Love sent · "+remainingTime(next.toISOString()):"🧡 Give Love";
  $("#profile-love").title=cooling?"You can give Love again after "+next.toLocaleString():"Give Love to this profile";
 }else{$("#profile-love").disabled=false;$("#profile-love").textContent="🧡 Give Love";$("#profile-love").title="Give Love to this profile";}
 const liked=!!data.viewer_liked;
 $("#profile-like").disabled=liked;
 $("#profile-like").textContent=liked?"♥ Liked · One-time":"♥ Like";
 $("#profile-like").title=liked?"You have already liked this member. Likes cannot be repeated or withdrawn.":"Like this member once";
}
function relationshipButton(label,handler,extraClass=""){
 const b=el("button","profile-action "+extraClass,label);b.type="button";b.addEventListener("click",handler);return b;
}
async function relationshipRefresh(message){
 if(message)showStatus(message);
 await new Promise(resolve=>setTimeout(resolve,250));
 location.reload();
}
async function loadRelationshipActions(){
 const box=$("#profile-relationship-actions");if(!box)return;
 box.replaceChildren();box.hidden=false;
 const friendsLink=$("#profile-friends-count-link"),followersLink=$("#profile-followers-count-link"),followingLink=$("#profile-following-count-link");
 [friendsLink,followersLink,followingLink].forEach(a=>{a.href=a.href.split("?")[0]+"?username="+encodeURIComponent(member.username);});
 if(isOwner){
  const edit=el("a","profile-action","Edit Profile");edit.href="edit-profile.html";
  const settings=el("a","profile-action","Settings");settings.href="profile-privacy.html";
  const requests=el("a","profile-action","Friend Requests");requests.href="received-requests.html";
  const manageFriends=el("a","profile-action","Manage Friends");manageFriends.href="friends.html";
  box.append(edit,settings,manageFriends,requests);$("#profile-settings-link").hidden=false;$("#profile-customise-link").hidden=false;$("#profile-preview-link").hidden=false;
  $("#profile-actions").hidden=false;$("#profile-pm").hidden=true;$("#profile-like").hidden=true;return;
 }
 $("#profile-settings-link").hidden=true;$("#profile-customise-link").hidden=true;$("#profile-preview-link").hidden=true;
 if(profileAccess.is_blocked_by){
  box.append(el("p","profile-relationship-note","This member has blocked you. Profile interactions are unavailable."));
  $("#profile-actions").hidden=true;return;
 }
 if(profileAccess.is_blocking){
  box.append(el("p","profile-relationship-note","You have blocked this member."));
  box.append(relationshipButton("Unblock",async()=>{
   if(!confirm("Unblock this member?"))return;
   const {error}=await supabase.from("user_blocks").delete().eq("blocker_id",viewer.id).eq("blocked_id",member.id);
   if(error){showStatus(error.message);return;}await relationshipRefresh("Member unblocked.");
  }));
  $("#profile-actions").hidden=true;return;
 }
 const {data:rows,error}=await supabase.from("friend_requests").select("id,requester_id,recipient_id,status")
  .or("requester_id.eq."+viewer.id+",recipient_id.eq."+viewer.id);
 if(error){box.append(el("p","profile-relationship-note","Relationship controls are temporarily unavailable."));showStatus(error.message);return;}
 const request=(rows||[]).find(r=>(r.requester_id===viewer.id&&r.recipient_id===member.id)||(r.requester_id===member.id&&r.recipient_id===viewer.id));
 if(request?.status==="accepted"){
  box.append(relationshipButton("Friends ✓",async()=>{
   if(!confirm("Remove this member from your friends?"))return;
   const {error}=await supabase.from("friend_requests").delete().eq("id",request.id).eq("status","accepted");
   if(error){showStatus(error.message);return;}await relationshipRefresh("Friendship removed.");
  }));
 }else if(profileAccess.is_friend){
  const friendBadge=relationshipButton("Friends ✓",()=>{});friendBadge.disabled=true;box.append(friendBadge);
 }else if(request?.status==="pending"&&request.requester_id===viewer.id){
  box.append(relationshipButton("Request Sent · Cancel",async()=>{
   const {error}=await supabase.from("friend_requests").update({status:"cancelled"}).eq("id",request.id).eq("status","pending");
   if(error){showStatus(error.message);return;}await relationshipRefresh("Friend request cancelled.");
  }));
 }else if(request?.status==="pending"&&request.recipient_id===viewer.id){
  box.append(relationshipButton("Accept Request",async()=>{
   const {error}=await supabase.from("friend_requests").update({status:"accepted"}).eq("id",request.id).eq("status","pending");
   if(error){showStatus(error.message);return;}await relationshipRefresh("Friend request accepted.");
  },"profile-love"));
  box.append(relationshipButton("Decline",async()=>{
   const {error}=await supabase.from("friend_requests").update({status:"declined"}).eq("id",request.id).eq("status","pending");
   if(error){showStatus(error.message);return;}await relationshipRefresh("Friend request declined.");
  }));
 }else{
  box.append(relationshipButton("Add Friend",async()=>{
   const {error}=await supabase.from("friend_requests").insert({requester_id:viewer.id,recipient_id:member.id,status:"pending"});
   if(error){showStatus(error.message);return;}await relationshipRefresh("Friend request sent.");
  },"profile-love"));
 }
 box.append(relationshipButton(profileAccess.is_following?"Following · Unfollow":"Follow",async()=>{
  const result=profileAccess.is_following
   ?await supabase.from("member_follows").delete().eq("follower_id",viewer.id).eq("followed_id",member.id)
   :await supabase.from("member_follows").insert({follower_id:viewer.id,followed_id:member.id});
  if(result.error){showStatus(result.error.message);return;}
  await relationshipRefresh(profileAccess.is_following?"You unfollowed this member.":"You are now following this member.");
 }));
 const more=el("details","profile-more-menu");
 const summary=el("summary","","More");
 summary.setAttribute("aria-label","More profile actions");
 const menu=el("div","profile-more-list");
 const report=el("a","profile-more-item","⚑  Report member");
 report.href="profile-report.html?username="+encodeURIComponent(member.username);
 const block=el("a","profile-more-item profile-more-danger","⊘  Block member");
 block.href="profile-block.html?username="+encodeURIComponent(member.username);
 menu.append(report,block);
 more.append(summary,menu);box.append(more);
 const {data:canMessageResult,error:messagePermissionError}=await supabase.rpc("yarnhub_can_message_member",{p_username:member.username});
 const canMessage=!messagePermissionError&&canMessageResult===true;
 $("#profile-pm").hidden=!canMessage;
 $("#profile-actions").hidden=false;
}
async function boot(){
 if(!username){$("#profile-display-name").textContent="Member not found";$("#profile-status").textContent="No UserID was provided.";return;}
 const {data:{session}}=await supabase.auth.getSession();viewer=session?.user||null;
 if(!viewer){location.replace("index.html");return;}
 const {data:payload,error}=await supabase.rpc("yarnhub_get_member_profile",{p_username:username});
 if(payload?.private_account){
  document.title="Private Account | YarnHub";
  const shell=document.querySelector(".profile-shell");
  shell.innerHTML='<header class="member-top"><a class="member-brand" href="dashboard.html">Yarn<span>Hub</span></a><nav class="member-nav"><a href="dashboard.html">Home</a><a href="forum.html">Forum</a></nav></header><section class="profile-titlebar"><h1>Private Account</h1><p>YarnHub account privacy</p></section><section class="profile-card" style="margin:18px;padding:22px;text-align:center"><div style="font-size:2rem" aria-hidden="true">🔒</div><h2>Private Account</h2><p>This account is reserved for YarnHub Owner use.</p><a class="profile-save" href="dashboard.html" style="display:inline-block;text-decoration:none;padding:10px 16px;border-radius:7px">Return to YarnHub</a></section>';
  return;
}
if(error||!payload?.profile){$("#profile-display-name").textContent="Profile not found";$("#profile-status").textContent=error?.message||"This member profile could not be found.";return;}
 member=payload.profile;isOwner=payload.is_owner===true;details=payload.details||{};
 document.querySelectorAll("[data-profile-page-link]").forEach(a=>{
  const base=a.getAttribute("href").split("?")[0];
  a.href=base+"?username="+encodeURIComponent(member.username);
 });
 const ownerTitle=$("#profile-owner-title");ownerTitle.hidden=member.platform_role!=="owner";const adminBadge=$("#profile-admin-badge");if(adminBadge)adminBadge.hidden=member.platform_role!=="admin";
 privacySettings=payload.privacy_settings||{};profileAccess=payload;
 document.title=(member.display_name||member.username)+"'s Profile | YarnHub";
 $("#profile-title").textContent=(member.display_name||member.username)+"'s Profile";
 $("#profile-display-name").textContent=member.display_name||member.username;$("#profile-handle").textContent="@"+member.username;$("#profile-member-number").textContent="Member ID: "+(member.member_number==null?"—":"YH"+String(member.member_number).padStart(6,"0"));$("#profile-where").textContent="YarnHub · "+(member.country||"Africa");$("#yh-profile-country").textContent=member.country||"Africa";
 $("#profile-bio").textContent=member.bio||details.about_me||"";
 $("#profile-mood").textContent=details.mood?"Mood: "+details.mood:"";
 if(details.motto){$("#motto-section").hidden=false;$("#profile-motto-title").textContent=member.display_name||member.username;$("#profile-motto").textContent=details.motto;}
 setAvatarPreview(member.avatar_url);initAvatarManager();
 await loadActiveProfileDesign();
  const signature=String(details.signature||"").trim();$("#profile-signature").textContent=signature;$("#profile-signature").hidden=!signature;
 $("#stat-country").textContent=member.country||"—";$("#stat-joined").textContent=new Date(member.created_at).toLocaleDateString();
 $("#latest-actions-title").textContent=(member.display_name||member.username)+"'s Latest Actions";
 $("#guestbook-title").textContent="Guestbook ("+member.username+")";
 $("#profile-timeline").href="profile-timeline.html?username="+encodeURIComponent(member.username);
 $("#guestbook-see-more").href="profile-guestbook.html?username="+encodeURIComponent(member.username);
 document.querySelectorAll('a[href="profile-badges.html"],a[href="profile-statistics.html"]').forEach(a=>a.href=a.getAttribute("href")+"?username="+encodeURIComponent(member.username));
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
 await loadPremiumProfileLocks();
 await Promise.all([loadRelationshipActions(),loadCounts(),loadGuestbook(),loadActions(),loadReactions(),loadRank(),loadVipBadge(),loadFarmAchievements(),loadWalletPresence(),loadNicknameStyle()]);
 setInterval(()=>{if(document.visibilityState==="visible"){loadWalletPresence();loadReactions();}},60000);
 $("#profile-info-list").replaceChildren();
 infoRow("Real Name",details.real_name);infoRow("City",details.city);infoRow("Country",member.country);infoRow("Likes",details.likes_text);infoRow("Dislikes",details.dislikes_text);infoRow("Good Habits",details.good_habits);infoRow("Bad Habits",details.bad_habits);infoRow("Music",details.music);infoRow("Sport",details.sport);infoRow("Profession",details.profession);infoRow("About Me",details.about_me);
 if(!$("#profile-info-list").children.length)$("#profile-info-list").append(el("p","profile-empty","This member has not added personal information yet."));
 const put=(id,value)=>{const node=$("#"+id);if(node)node.textContent=(value===null||value===undefined||String(value).trim()==="")?"—":String(value);};
 put("basic-member-id",member.member_number==null?"—":"YH"+String(member.member_number).padStart(6,"0"));
 put("basic-rank",$("#profile-rank")?.textContent||"—");
 put("basic-presence",$("#profile-presence-label")?.textContent||"—");
 put("basic-premium",$("#profile-vip-badge")&&!$("#profile-vip-badge").hidden?"VIP":"Standard");
 put("basic-mood",details.mood);
 put("basic-motto",details.motto);
 put("basic-credits",$("#profile-credits")?.textContent);
 put("basic-gold",$("#profile-gold")?.textContent);
 put("basic-friends",$("#profile-friends-count")?.textContent);
 put("basic-followers",$("#profile-followers-count")?.textContent);
 put("basic-following",$("#profile-following-count")?.textContent);
 const copyStat=(from,to)=>put(to,$("#"+from)?.textContent);
 [["stat-joined","site-joined"],["stat-country","site-country"],["stat-topics","site-topics"],["stat-replies","site-replies"],["stat-friends","site-friends"],["stat-likes","site-likes"],["stat-love","site-love"],["stat-views","site-views"]].forEach(([from,to])=>copyStat(from,to));
}
function fillEditForm(){
 const f=$("#profile-edit-form");const vals={country:member.country,bio:member.bio,...details};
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
$("#profile-privacy-form")?.addEventListener("submit",async e=>{
 e.preventDefault();const form=e.currentTarget,button=form.querySelector("button");button.disabled=true;$("#privacy-status").textContent="Saving privacy settings…";
 const next={};privacyFields.forEach(([key])=>next[key]=form.elements[key].value);
 const {data,error}=await supabase.rpc("yarnhub_save_profile_privacy",{p_field_visibility:next});
 button.disabled=false;
 if(error){$("#privacy-status").textContent=error.message;return;}
 privacySettings=next;profileAccess.trial_active=!!data?.trial_active;profileAccess.is_vip=!!data?.is_vip;profileAccess.can_manage_vip_privacy=profileAccess.trial_active||profileAccess.is_vip;
 $("#privacy-status").textContent="Your privacy settings have been saved.";
 renderPrivacySettings();
});
$("#profile-edit-form")?.addEventListener("submit",async e=>{
 e.preventDefault();const f=e.currentTarget,btn=f.querySelector("button");btn.disabled=true;$("#profile-edit-status").textContent="Saving…";
 const fd=new FormData(f),profileUpdate={country:String(fd.get("country")).trim(),bio:String(fd.get("bio")||"").trim()||null};
 const detailFields=["real_name","city","mood","motto","signature","likes_text","dislikes_text","good_habits","bad_habits","music","sport","profession","about_me"];
 const detailUpdate={user_id:member.id};detailFields.forEach(k=>detailUpdate[k]=String(fd.get(k)||"").trim()||null);
 const [p,d]=await Promise.all([supabase.from("profiles").update(profileUpdate).eq("id",member.id),supabase.from("member_profile_details").upsert(detailUpdate,{onConflict:"user_id"})]);
 btn.disabled=false;if(p.error||d.error){$("#profile-edit-status").textContent="Could not save: "+(p.error||d.error).message;return;}
 $("#profile-edit-status").textContent="Profile saved.";location.reload();
});
$("#guestbook-form").addEventListener("submit",async e=>{
 e.preventDefault();const msg=$("#guestbook-message").value.trim();if(!msg)return;const btn=e.currentTarget.querySelector("button");btn.disabled=true;
 const {data,error}=await supabase.rpc("yarnhub_sign_guestbook",{p_profile_user_id:member.id,p_message:msg});
 btn.disabled=false;if(error){$("#guestbook-status").textContent=error.message;return;}if(!data?.success){$("#guestbook-status").textContent=data?.message||"You have already signed this guestbook today.";return;}$("#guestbook-message").value="";$("#guestbook-status").textContent="Guestbook message added. You can sign again tomorrow.";await loadGuestbook();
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
 const requested=document.body.dataset.profileSection;const initial=["basic","personal","site"].includes(requested)?requested:(location.hash==="#panel-site"?"site":"basic");activate(initial);
}
initProfileTabs();
boot();
