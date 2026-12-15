import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s),esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
let user,rows=[],profiles=new Map(),blocked=new Set(),active="incoming";
const say=t=>$("#request-status").textContent=t||"";
function render(){
 const incoming=rows.filter(r=>r.status==="pending"&&r.recipient_id===user.id);
 const sent=rows.filter(r=>r.status==="pending"&&r.requester_id===user.id);
 $("#received-count").textContent=incoming.length?"("+incoming.length+")":"";
 $("#sent-count").textContent=sent.length?"("+sent.length+")":"";
 const make=(r,type)=>{
  const id=type==="incoming"?r.requester_id:r.recipient_id,p=profiles.get(id),name=p?.display_name||p?.username||"YarnHub member";
  const avatar=p?.avatar_url&&/^(https?:\/\/|data:image\/)/i.test(p.avatar_url)?'<img class="request-avatar" src="'+esc(p.avatar_url)+'" alt="">':'<span class="request-avatar" style="display:grid;place-items:center;color:#f0d58f">'+esc(name.slice(0,1).toUpperCase())+'</span>';
  const immortal=p?.is_immortal===true,bucket=immortal?p?.immortal_badge_bucket:p?.rank_badge_bucket,path=immortal?p?.immortal_badge_path:p?.rank_badge_path;const badge=bucket==="yarnhub-official-badges"&&path?supabase.storage.from(bucket).getPublicUrl(path).data?.publicUrl:"";const rank=immortal?"Immortal":(p?.rank_name||"Newbie");
  const actions=type==="incoming"?'<button class="accept" data-action="accept" data-id="'+r.id+'">Accept</button><button data-action="decline" data-id="'+r.id+'">Decline</button>':'<button data-action="cancel" data-id="'+r.id+'">Cancel request</button>';
  return '<article class="request-card">'+avatar+'<div class="request-info"><a href="profile.html?username='+encodeURIComponent(p?.username||"")+'">'+esc(name)+'</a><small>@'+esc(p?.username||"member")+'</small><small class="friend-rank">'+(badge?'<img src="'+esc(badge)+'" alt="">':"")+esc(rank)+'</small></div><div class="request-actions">'+actions+'</div></article>';
 };
 $("#incoming-list").innerHTML=incoming.length?incoming.map(r=>make(r,"incoming")).join(""):'<p class="request-empty">No friend requests waiting for you.</p>';
 $("#sent-list").innerHTML=sent.length?sent.map(r=>make(r,"sent")).join(""):'<p class="request-empty">You have no pending sent requests.</p>';
 document.querySelectorAll("[data-action]").forEach(b=>b.addEventListener("click",()=>act(b.dataset.action,b.dataset.id,b)));
}
async function act(action,id,button){
 button.disabled=true;
 try{
  if(action==="accept"||action==="decline"||action==="cancel"){
   const status={accept:"accepted",decline:"declined",cancel:"cancelled"}[action];
   const {error}=await supabase.from("friend_requests").update({status}).eq("id",id).eq("status","pending");
   if(error)throw error;
  }
  say(action==="accept"?"Friend request accepted.":action==="decline"?"Friend request declined.":"Friend request cancelled.");
  await load();
 }catch(e){say(e.message||"Could not update request.");button.disabled=false;}
}
function setTab(tab){active=tab;document.querySelectorAll("[data-request-tab]").forEach(a=>{a.classList.toggle("active",a.dataset.requestTab===tab);if(a.dataset.requestTab===tab)a.setAttribute("aria-current","page");else a.removeAttribute("aria-current");});$("#incoming-list").hidden=tab!=="incoming";$("#sent-list").hidden=tab!=="sent";}

async function load(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}user=session.user;
 const [r,b]=await Promise.all([
  supabase.from("friend_requests").select("id,requester_id,recipient_id,status,created_at").or("requester_id.eq."+user.id+",recipient_id.eq."+user.id).order("created_at",{ascending:false}),
  supabase.from("user_blocks").select("blocker_id,blocked_id").or("blocker_id.eq."+user.id+",blocked_id.eq."+user.id)
 ]);
 if(r.error||b.error){say((r.error||b.error).message);return;}
 blocked=new Set((b.data||[]).map(x=>x.blocker_id===user.id?x.blocked_id:x.blocker_id));
 rows=(r.data||[]).filter(x=>!blocked.has(x.requester_id===user.id?x.recipient_id:x.requester_id));
 const ids=[...new Set(rows.map(x=>x.requester_id===user.id?x.recipient_id:x.requester_id))];
 profiles.clear();
 if(ids.length){const {data,error}=await supabase.rpc("yarnhub_get_member_public_cards",{p_user_ids:ids});if(error){say(error.message);return;}(data||[]).forEach(x=>profiles.set(x.id,x));}
 render();
}
await load();
setTab(document.body.dataset.requestView || "incoming");