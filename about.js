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
 const d=ctx.profile.details||{},m=ctx.member;
 const items=[["About me",d.about_me||m.bio],["Real name",d.real_name],["City",d.city],["Country",m.country],["Mood",d.mood],["Profile motto",d.motto],["Signature",d.signature],["Likes",d.likes_text],["Dislikes",d.dislikes_text],["Good habits",d.good_habits],["Bad habits",d.bad_habits],["Music",d.music],["Sport",d.sport],["Profession",d.profession]];
 const rows=items.filter(x=>String(x[1]||"").trim()).map(([k,v])=>'<article class="content-card"><h2>'+esc(k)+'</h2><p>'+esc(v)+'</p></article>').join("");
 $("#page-content").innerHTML=rows?'<div class="content-grid">'+rows+'</div>':'<p class="content-empty">This member has not shared additional information.</p>';
}