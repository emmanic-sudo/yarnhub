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
 const [status,achievements]=await Promise.all([
  supabase.rpc("yarnhub_get_member_status",{p_username:ctx.username}),
  supabase.rpc("yarnhub_get_farm_achievements",{p_username:ctx.username})
 ]);
 const top=[];
 if(!status.error&&status.data){top.push('<article class="achievement-card"><span class="achievement-icon">✦</span><div><strong>'+esc(status.data.is_immortal?"Immortal":status.data.rank_name)+'</strong><small>YarnHub Status Level '+esc(status.data.rank_level)+'</small></div></article>');}
 if(!achievements.error){
  (achievements.data||[]).filter(x=>x.earned).forEach(x=>top.push('<article class="achievement-card"><span class="achievement-icon">'+esc(x.badge_icon)+'</span><div><strong>'+esc(x.title)+'</strong><small>'+esc(x.description)+'</small></div></article>'));
 }
 $("#page-content").innerHTML=top.length?'<div class="achievement-grid">'+top.join("")+'</div>':'<p class="content-empty">No achievements have been earned yet.</p>';
}