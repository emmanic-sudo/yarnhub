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
const ctx=await loadProfile();
if(ctx){
 const {data:rows,error}=await supabase.rpc("yarnhub_get_farm_achievements",{p_username:ctx.username});
 if(error){
  $("#page-status").textContent="Achievements could not be loaded: "+error.message;
  $("#page-content").innerHTML='<p class="content-empty">Please try again later.</p>';
 }else{
  const all=rows||[];
  const earned=all.filter(x=>x.earned);
  const locked=all.filter(x=>!x.earned);
  const owner=!!ctx.profile.is_owner;
  const card=x=>{
   const progress=Math.max(0,Number(x.progress_value)||0);
   const target=Math.max(1,Number(x.target_value)||1);
   const pct=Math.min(100,Math.round(progress/target*100));
   const earnedAt=x.earned_at?new Date(x.earned_at).toLocaleDateString():"";
   return '<article class="achievement-card '+(x.earned?"is-earned":"is-locked")+'"><span class="achievement-icon">'+esc(x.badge_icon||"✦")+'</span><div class="achievement-info"><strong>'+esc(x.title)+'</strong><small>'+esc(x.description)+'</small>'+(x.earned?'<small class="achievement-state">Earned'+(earnedAt?" · "+esc(earnedAt):"")+'</small>':owner?'<div class="achievement-progress" role="progressbar" aria-label="'+esc(x.title)+' progress" aria-valuemin="0" aria-valuemax="'+target+'" aria-valuenow="'+Math.min(progress,target)+'"><span style="width:'+pct+'%"></span></div><small class="achievement-progress-label">'+esc(progress.toLocaleString())+' / '+esc(target.toLocaleString())+' ('+pct+'%)</small>':'<small class="achievement-state">Locked</small>')+'</div></article>';
  };
  const earnedHtml=earned.length?'<h2 class="achievement-section-title">Earned achievements <span>'+earned.length+'</span></h2><div class="achievement-grid">'+earned.map(card).join("")+'</div>':'<p class="content-empty">No achievements earned yet.</p>';
  const lockedHtml=owner&&locked.length?'<h2 class="achievement-section-title">Still to unlock <span>'+locked.length+'</span></h2><div class="achievement-grid">'+locked.map(card).join("")+'</div>':"";
  $("#page-content").innerHTML=earnedHtml+lockedHtml;
 }
}
