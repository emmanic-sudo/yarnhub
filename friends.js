import { supabase } from "./yarnhub-client.js?v=20261214-nickname-colors";

const $=s=>document.querySelector(s),esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
let user,requests=[],memberMap=new Map(),activeTab="friends",nicknameColors=new Map(),blockedIds=new Set();
async function loadNicknameColors(ids){if(!ids?.length)return;const {data,error}=await supabase.rpc("yarnhub_get_nickname_colors",{p_user_ids:ids});if(!error)(data||[]).forEach(x=>nicknameColors.set(x.user_id,x.nickname_color));}
async function loadPublicCards(ids){if(!ids?.length)return;const {data,error}=await supabase.rpc("yarnhub_get_member_public_cards",{p_user_ids:ids});if(!error)(data||[]).forEach(p=>memberMap.set(p.id,p));}
let directoryOffset=0,directoryLoading=false,directoryDone=false,directoryLoaded=false;
const say=t=>$("#friend-message").textContent=t||"";
const initials=s=>String(s||"?").trim().slice(0,1).toUpperCase();
const memberName=p=>p?.display_name||p?.username||"YarnHub member";
async function load(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}user=session.user;
 const [requestResult,blockResult]=await Promise.all([
  supabase.from("friend_requests").select("id,requester_id,recipient_id,status,created_at").or("requester_id.eq."+user.id+",recipient_id.eq."+user.id).order("created_at",{ascending:false}),
  supabase.from("user_blocks").select("blocker_id,blocked_id").or("blocker_id.eq."+user.id+",blocked_id.eq."+user.id)
 ]);
 if(requestResult.error){say("Could not load Friends: "+requestResult.error.message);return;}
 if(blockResult.error){say("Could not verify blocked relationships: "+blockResult.error.message);return;}
 blockedIds=new Set((blockResult.data||[]).map(b=>b.blocker_id===user.id?b.blocked_id:b.blocker_id));
 requests=(requestResult.data||[]).filter(r=>{
  const other=r.requester_id===user.id?r.recipient_id:r.requester_id;
  return !blockedIds.has(other);
 });
 const ids=[...new Set(requests.map(r=>r.requester_id===user.id?r.recipient_id:r.requester_id))];
 const friends=requests.filter(r=>r.status==="accepted"),incoming=requests.filter(r=>r.status==="pending"&&r.recipient_id===user.id);
 $("#stat-friends").textContent=friends.length;$("#stat-incoming").textContent=incoming.length;$("#incoming-tab-count").textContent=incoming.length?"("+incoming.length+")":"";
 renderAll();
 // Paint the relationship list first; enrich names, badges and counts in parallel.
 const enrich=Promise.all([loadPublicCards(ids),loadNicknameColors(ids)]);
 const countTask=supabase.from("profiles").select("id",{count:"exact",head:true});
 const [countResult]=await Promise.all([countTask,enrich]);
 $("#stat-members").textContent=countResult.count??"—";
 renderAll();
}
function card(p,actions=""){
 const name=memberName(p),country=p?.country?" · "+p.country:"";
 const avatar=p?.avatar_url&&/^(https?:\/\/|data:image\/)/i.test(p.avatar_url)?'<img class="friend-avatar friend-photo" src="'+esc(p.avatar_url)+'" alt="" loading="lazy">':'<span class="friend-avatar">'+esc(initials(name))+'</span>';
 const profileUrl="profile.html?username="+encodeURIComponent(p?.username||""),nameColor=nicknameColors.get(p?.id);
 const immortal=p?.is_immortal===true,bucket=immortal?p?.immortal_badge_bucket:p?.rank_badge_bucket,path=immortal?p?.immortal_badge_path:p?.rank_badge_path;
 const badge=bucket==="yarnhub-official-badges"&&path?supabase.storage.from(bucket).getPublicUrl(path).data?.publicUrl:"";
 const rank=immortal?"Immortal":(p?.rank_name||"Newbie");
 return '<article class="friend-card">'+avatar+'<span class="friend-info"><a class="friend-member-link" href="'+profileUrl+'"><strong'+(nameColor?' style="color:'+esc(nameColor)+'"':'')+'>'+esc(name)+'</strong></a><small>@'+esc(p?.username||"member")+esc(country)+'</small><small class="friend-rank">'+(badge?'<img src="'+esc(badge)+'" alt="">':"")+esc(rank)+'</small></span><span class="friend-actions">'+actions+'</span></article>';
}
function relationFor(id){
 let found=null;
 for(const r of requests){const other=r.requester_id===user.id?r.recipient_id:r.requester_id;if(other===id){found=r;break;}}
 return found;
}
function memberAction(p){
 if(blockedIds.has(p.id))return '<button disabled>Blocked</button>';
 const r=relationFor(p.id);
 if(r?.status==="accepted")return '<button disabled>Already friends</button>';
 if(r?.status==="pending")return r.requester_id===user.id?'<button disabled>Request sent</button>':'<button disabled>They requested you</button>';
 return '<button class="friend-primary" data-search-add="'+p.id+'">Add friend</button>';
}
function wireAddButtons(root){
 root.querySelectorAll("[data-search-add]").forEach(b=>b.addEventListener("click",()=>sendRequest(b.dataset.searchAdd,b)));
}
async function loadDirectory(reset=true){
 if(directoryLoading)return;
 if(reset){directoryOffset=0;directoryDone=false;directoryLoaded=true;if(!$("#search-results").children.length)$("#search-results").innerHTML='<p class="friend-empty">Browse the YarnHub member directory.</p>';}
 if(directoryDone)return;
 directoryLoading=true;$("#directory-more").disabled=true;$("#directory-more").textContent="Loading…";
 try{
  const from=directoryOffset,to=from+19;
  const {data,error}=await supabase.from("profiles").select("id,username,display_name,country,avatar_url,created_at").neq("id",user.id).order("created_at",{ascending:false}).range(from,to);
  if(error)throw error;
  const rows=data||[];await Promise.all([loadPublicCards(rows.map(p=>p.id)),loadNicknameColors(rows.map(p=>p.id))]);
  const html=rows.map(p=>card(memberMap.get(p.id)||p,memberAction(p))).join("");
  if(reset)$("#search-results").innerHTML=html||'<p class="friend-empty">No other members have joined yet.</p>';
  else if(html)$("#search-results").insertAdjacentHTML("beforeend",html);
  directoryOffset+=rows.length;directoryDone=rows.length<20;
  if(rows.length)wireAddButtons($("#search-results"));
  $("#directory-more").hidden=directoryDone;
  if(directoryDone&&directoryOffset>0)$("#directory-more").hidden=true;
 }catch(err){if(reset)$("#search-results").innerHTML='<p class="friend-empty">Could not load members: '+esc(err.message)+'</p>';else say("Could not load more members: "+err.message);}
 finally{directoryLoading=false;$("#directory-more").disabled=false;$("#directory-more").textContent="Load more members";}
}
function renderAll(){
 const friends=requests.filter(r=>r.status==="accepted"),incoming=requests.filter(r=>r.status==="pending"&&r.recipient_id===user.id),sent=requests.filter(r=>r.status==="pending"&&r.requester_id===user.id);
 const priority=$("#incoming-priority");
 if(priority){
  priority.hidden=!incoming.length;
  priority.innerHTML=incoming.length?'<h2>Friend requests waiting for you ('+incoming.length+')</h2>'+incoming.map(r=>card(memberMap.get(r.requester_id),'<button class="friend-primary" data-action="accept" data-id="'+r.id+'">Accept</button><button class="friend-danger" data-action="decline" data-id="'+r.id+'">Decline</button>')).join(""):"";
  wireActionButtons(priority);
 }
 $("#panel-friends").innerHTML=friends.length?friends.map(r=>card(memberMap.get(r.requester_id===user.id?r.recipient_id:r.requester_id),'<button class="friend-danger" data-action="remove" data-id="'+r.id+'">Remove</button>')).join(""):'<p class="friend-empty">You have no friends yet. Find members and send your first request.</p>';
 $("#panel-incoming").innerHTML=incoming.length?incoming.map(r=>card(memberMap.get(r.requester_id),'<button class="friend-primary" data-action="accept" data-id="'+r.id+'">Accept</button><button class="friend-danger" data-action="decline" data-id="'+r.id+'">Decline</button>')).join(""):'<p class="friend-empty">No new friend requests.</p>';
 $("#panel-sent").innerHTML=sent.length?sent.map(r=>card(memberMap.get(r.recipient_id),'<button data-action="cancel" data-id="'+r.id+'">Cancel request</button>')).join(""):'<p class="friend-empty">You have no pending sent requests.</p>';
 wireActionButtons(document);
}
async function act(action,id,button){
 button.disabled=true;say("Updating…");
 try{
  if(action==="remove"){if(!confirm("Remove this person from your friends?")){button.disabled=false;return;}const {error}=await supabase.from("friend_requests").delete().eq("id",id).eq("status","accepted");if(error)throw error;}
  else {const status={accept:"accepted",decline:"declined",cancel:"cancelled"}[action];const {error}=await supabase.from("friend_requests").update({status}).eq("id",id).eq("status","pending");if(error)throw error;}
  say(action==="accept"?"Friend request accepted.":action==="decline"?"Friend request declined.":action==="cancel"?"Friend request cancelled.":"Friend removed.");await load();
setTab(document.body.dataset.friendsView||"friends");
 }catch(e){say(e.message||"That action could not be completed.");button.disabled=false;}
}
function wireActionButtons(root){root.querySelectorAll("[data-action]").forEach(b=>{if(b.dataset.wired)return;b.dataset.wired="1";b.addEventListener("click",()=>act(b.dataset.action,b.dataset.id,b));});}
function setTab(tab){activeTab=tab;document.querySelectorAll("[data-tab]").forEach(a=>{a.classList.toggle("active",a.dataset.tab===tab);if(a.dataset.tab===tab)a.setAttribute("aria-current","page");else a.removeAttribute("aria-current");});["friends","incoming","sent","find"].forEach(x=>$("#panel-"+x).hidden=x!==tab);$("#incoming-priority").hidden=tab!=="incoming"||!requests.some(r=>r.status==="pending"&&r.recipient_id===user.id);if(tab==="find"&&!directoryLoaded)loadDirectory(true);}
$("#directory-more").addEventListener("click",()=>loadDirectory(false));
$("#browse-all-members").addEventListener("click",()=>loadDirectory(true));
$("#member-search").addEventListener("submit",async e=>{
 e.preventDefault();const q=$("#member-query").value.trim();if(q.length<2){$("#search-results").innerHTML='<p class="friend-empty">Enter at least 2 characters.</p>';return;}
 
 try{
  const safe=q.replace(/[%_,]/g," ").trim();const [byUser,byName]=await Promise.all([
   supabase.from("profiles").select("id,username,display_name,country,avatar_url").ilike("username","%"+safe+"%").limit(25),
   supabase.from("profiles").select("id,username,display_name,country,avatar_url").ilike("display_name","%"+safe+"%").limit(25)
  ]);
  if(byUser.error)throw byUser.error;if(byName.error)throw byName.error;
  const found=[...(byUser.data||[]),...(byName.data||[])].filter((p,i,a)=>p.id!==user.id&&a.findIndex(x=>x.id===p.id)===i);
  await Promise.all([loadPublicCards(found.map(p=>p.id)),loadNicknameColors(found.map(p=>p.id))]);
  $("#search-results").innerHTML=found.length?found.map(p=>card(memberMap.get(p.id)||p,memberAction(p))).join(""):'<p class="friend-empty">No members found. Try another name or UserID.</p>';
  $("#directory-more").hidden=true;wireAddButtons($("#search-results"));
 }catch(err){$("#search-results").innerHTML='<p class="friend-empty">Search failed: '+esc(err.message)+'</p>';}
});
async function sendRequest(targetId,button){
 button.disabled=true;say("Sending friend request…");
 const {error}=await supabase.from("friend_requests").insert({requester_id:user.id,recipient_id:targetId,status:"pending"});
 if(error){say(error.message.includes("friend request already exists")?"A request or friendship already exists.":error.message);button.disabled=false;return;}
 say("Friend request sent!");await load();if($("#member-query").value.trim())$("#member-search").requestSubmit();else loadDirectory(true);
}
await load();
setTab(document.body.dataset.friendsView || "friends");