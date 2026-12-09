import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
const supabase=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
const $=s=>document.querySelector(s),esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
let user,requests=[],memberMap=new Map(),activeTab="friends";
const say=t=>$("#friend-message").textContent=t||"";
const initials=s=>String(s||"?").trim().slice(0,1).toUpperCase();
const memberName=p=>p?.display_name||p?.username||"YarnHub member";
async function load(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}user=session.user;
 const {data:rows,error}=await supabase.from("friend_requests").select("id,requester_id,recipient_id,status,created_at").or("requester_id.eq."+user.id+",recipient_id.eq."+user.id).order("created_at",{ascending:false});
 if(error){say("Could not load Friends: "+error.message);return;}requests=rows||[];
 const ids=[...new Set(requests.map(r=>r.requester_id===user.id?r.recipient_id:r.requester_id))];
 if(ids.length){const {data:ps}=await supabase.from("profiles").select("id,username,display_name,country,avatar_url").in("id",ids);(ps||[]).forEach(p=>memberMap.set(p.id,p));}
 const {count}=await supabase.from("profiles").select("id",{count:"exact",head:true});
 const friends=requests.filter(r=>r.status==="accepted"),incoming=requests.filter(r=>r.status==="pending"&&r.recipient_id===user.id);
 $("#stat-friends").textContent=friends.length;$("#stat-incoming").textContent=incoming.length;$("#stat-members").textContent=count??"—";$("#incoming-tab-count").textContent=incoming.length?"("+incoming.length+")":"";
 renderAll();
}
function card(p,actions=""){
 const name=memberName(p),country=p?.country?" · "+p.country:"";
 return '<article class="friend-card"><span class="friend-avatar">'+esc(initials(name))+'</span><span class="friend-info"><strong>'+esc(name)+'</strong><small>@'+esc(p?.username||"member")+esc(country)+'</small></span><span class="friend-actions">'+actions+'</span></article>';
}
function renderAll(){
 const friends=requests.filter(r=>r.status==="accepted"),incoming=requests.filter(r=>r.status==="pending"&&r.recipient_id===user.id),sent=requests.filter(r=>r.status==="pending"&&r.requester_id===user.id);
 $("#panel-friends").innerHTML=friends.length?friends.map(r=>card(memberMap.get(r.requester_id===user.id?r.recipient_id:r.requester_id),'<button class="friend-danger" data-action="remove" data-id="'+r.id+'">Remove</button>')).join(""):'<p class="friend-empty">You have no friends yet. Find members and send your first request.</p>';
 $("#panel-incoming").innerHTML=incoming.length?incoming.map(r=>card(memberMap.get(r.requester_id),'<button class="friend-primary" data-action="accept" data-id="'+r.id+'">Accept</button><button class="friend-danger" data-action="decline" data-id="'+r.id+'">Decline</button>')).join(""):'<p class="friend-empty">No new friend requests.</p>';
 $("#panel-sent").innerHTML=sent.length?sent.map(r=>card(memberMap.get(r.recipient_id),'<button data-action="cancel" data-id="'+r.id+'">Cancel request</button>')).join(""):'<p class="friend-empty">You have no pending sent requests.</p>';
 document.querySelectorAll("[data-action]").forEach(b=>b.addEventListener("click",()=>act(b.dataset.action,b.dataset.id,b)));
}
async function act(action,id,button){
 button.disabled=true;say("Updating…");
 try{
  if(action==="remove"){if(!confirm("Remove this person from your friends?")){button.disabled=false;return;}const {error}=await supabase.from("friend_requests").delete().eq("id",id).eq("status","accepted");if(error)throw error;}
  else {const status={accept:"accepted",decline:"declined",cancel:"cancelled"}[action];const {error}=await supabase.from("friend_requests").update({status}).eq("id",id).eq("status","pending");if(error)throw error;}
  say(action==="accept"?"Friend request accepted.":action==="decline"?"Friend request declined.":action==="cancel"?"Friend request cancelled.":"Friend removed.");await load();
 }catch(e){say(e.message||"That action could not be completed.");button.disabled=false;}
}
function setTab(tab){activeTab=tab;document.querySelectorAll("[data-tab]").forEach(b=>b.classList.toggle("active",b.dataset.tab===tab));["friends","incoming","sent","find"].forEach(x=>$("#panel-"+x).hidden=x!==tab);}
document.querySelectorAll("[data-tab]").forEach(b=>b.addEventListener("click",()=>setTab(b.dataset.tab)));
$("#member-search").addEventListener("submit",async e=>{
 e.preventDefault();const q=$("#member-query").value.trim();if(q.length<2){$("#search-results").innerHTML='<p class="friend-empty">Enter at least 2 characters.</p>';return;}
 $("#search-results").innerHTML='<p class="friend-empty">Searching members…</p>';
 try{
  const safe=q.replace(/[%_,]/g," ").trim();const [byUser,byName]=await Promise.all([
   supabase.from("profiles").select("id,username,display_name,country,avatar_url").ilike("username","%"+safe+"%").limit(25),
   supabase.from("profiles").select("id,username,display_name,country,avatar_url").ilike("display_name","%"+safe+"%").limit(25)
  ]);
  if(byUser.error)throw byUser.error;if(byName.error)throw byName.error;
  const found=[...(byUser.data||[]),...(byName.data||[])].filter((p,i,a)=>p.id!==user.id&&a.findIndex(x=>x.id===p.id)===i);
  const relation=new Map();requests.forEach(r=>{const other=r.requester_id===user.id?r.recipient_id:r.requester_id;if(!relation.has(other))relation.set(other,r);});
  $("#search-results").innerHTML=found.length?found.map(p=>{
   const r=relation.get(p.id);let action='<button class="friend-primary" data-search-add="'+p.id+'">Add friend</button>';
   if(r?.status==="accepted")action='<button disabled>Already friends</button>';
   else if(r?.status==="pending")action=r.requester_id===user.id?'<button disabled>Request sent</button>':'<button disabled>They requested you</button>';
   return card(p,action);
  }).join(""):'<p class="friend-empty">No members found. Try another name or UserID.</p>';
  $("#search-results").querySelectorAll("[data-search-add]").forEach(b=>b.addEventListener("click",()=>sendRequest(b.dataset.searchAdd,b)));
 }catch(err){$("#search-results").innerHTML='<p class="friend-empty">Search failed: '+esc(err.message)+'</p>';}
});
async function sendRequest(targetId,button){
 button.disabled=true;say("Sending friend request…");
 const {error}=await supabase.from("friend_requests").insert({requester_id:user.id,recipient_id:targetId,status:"pending"});
 if(error){say(error.message.includes("friend request already exists")?"A request or friendship already exists.":error.message);button.disabled=false;return;}
 say("Friend request sent!");await load();$("#member-search").requestSubmit();
}
await load();
