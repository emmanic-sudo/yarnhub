import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
async function boot(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}
 const [profileResult,stateResult,designResult]=await Promise.all([
  supabase.from("profiles").select("username").eq("id",session.user.id).maybeSingle(),
  supabase.from("profile_customization_state").select("active_design_id").eq("user_id",session.user.id).maybeSingle(),
  supabase.from("profile_customization_designs").select("id,design_name,created_at,updated_at").eq("user_id",session.user.id).order("updated_at",{ascending:false})
 ]);
 if(profileResult.data?.username)$("#back").href="profile.html?username="+encodeURIComponent(profileResult.data.username);
 const loadError=stateResult.error||designResult.error;
 if(loadError){$("#status").textContent=loadError.message;$("#designs").innerHTML='<p class="empty">Saved designs could not be loaded.</p>';return;}
 const rows=designResult.data||[];if(!rows.length){$("#designs").innerHTML='<p class="empty">You have no saved designs yet. Create one in Profile Customisation.</p>';return;}
 $("#designs").innerHTML=rows.map(d=>'<article class="design"><strong>'+esc(d.design_name)+'</strong><small>'+(d.id===stateResult.data?.active_design_id?"Active public design · ":"Private saved draft · ")+'Last updated '+new Date(d.updated_at||d.created_at).toLocaleString()+'</small><a href="profile-customise.html">Open Profile Customisation</a></article>').join("");
}
await boot();