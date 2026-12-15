import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
async function loadProfile(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return null;}
 const username=(new URLSearchParams(location.search).get("username")||"").trim();
 if(!username){$("#page-status").textContent="No member username was provided.";return null;}
 const {data,error}=await supabase.rpc("yarnhub_get_member_profile",{p_username:username});
 if(error||!data?.profile){$("#page-status").textContent=error?.message||"Member not found.";return null;}
 if(data.is_blocked_by||data.is_blocking){$("#page-content").innerHTML='<p class="content-empty">This profile section is unavailable because of a block.</p>';return null;}
 const m=data.profile;$("#back-profile").href="profile.html?username="+encodeURIComponent(m.username);
 $("#page-title").textContent=(m.display_name||m.username)+" · "+document.title.split("|")[0].trim();
 return {session,username: m.username,member:m,profile:data};
}
const ctx=await loadProfile();if(ctx){
 const {data:locks,error:lockError}=await supabase.rpc("yarnhub_get_premium_profile_locks",{p_username:ctx.username});
 if(!ctx.profile.is_owner&&(lockError||locks?.lock_latest_actions)){ $("#page-content").innerHTML='<p class="content-empty">This member\'s latest actions are unavailable.</p>'; }
 else if(lockError){$("#page-status").textContent="Could not verify timeline privacy settings: "+lockError.message;}
 else{
  const [topics,replies]=await Promise.all([
   supabase.from("forum_topics").select("id,title,created_at").eq("author_id",ctx.member.id).order("created_at",{ascending:false}).limit(50),
   supabase.from("forum_replies").select("id,topic_id,body,created_at").eq("author_id",ctx.member.id).order("created_at",{ascending:false}).limit(50)
  ]);
  if(topics.error||replies.error){$("#page-status").textContent="Timeline could not be loaded: "+(topics.error||replies.error).message;$("#page-content").innerHTML='<p class="content-empty">Please try again later.</p>';}
  else{
   const rows=[...(topics.data||[]).map(x=>({...x,kind:"Topic"})),...(replies.data||[]).map(x=>({...x,kind:"Reply"}))].sort((a,b)=>new Date(b.created_at)-new Date(a.created_at));
   $("#page-content").innerHTML=rows.length?'<div class="content-list">'+rows.map(x=>'<article class="content-row"><a href="forum.html?topic='+encodeURIComponent(x.kind==="Topic"?x.id:x.topic_id)+'">'+esc(x.kind==="Topic"?x.title:String(x.body||"").replaceAll("\n"," ").replaceAll("\r"," ").trim().slice(0,180))+'</a><small>'+esc(x.kind)+' · '+new Date(x.created_at).toLocaleString()+'</small></article>').join("")+'</div>':'<p class="content-empty">No public forum activity yet.</p>';
  }
 }
}