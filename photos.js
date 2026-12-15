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
 const {data,error}=await supabase.from("yarnhub_member_moments").select("id,caption,image_path,created_at,expires_at").eq("user_id",ctx.member.id).eq("status","active").gt("expires_at",new Date().toISOString()).order("created_at",{ascending:false}).limit(60);
 if(error){$("#page-status").textContent=error.message;}
 else if(!data?.length){$("#page-content").innerHTML='<p class="content-empty">No active photos or moments to show.</p>';}
 else{
  $("#page-content").innerHTML='<div class="photo-grid">'+data.map(x=>{const url=supabase.storage.from("yarnhub-member-moments").getPublicUrl(x.image_path).data?.publicUrl||"";return '<article class="photo-card">'+(url?'<img src="'+esc(url)+'" alt="" loading="lazy">':'')+'<p>'+esc(x.caption||"")+'</p></article>';}).join("")+'</div>';
 }
}