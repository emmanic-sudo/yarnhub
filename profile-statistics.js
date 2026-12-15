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
 const m=ctx.member,p=ctx.profile;
 const [topics,replies,likes,loves,views]=await Promise.all([
  supabase.from("forum_topics").select("id",{count:"exact",head:true}).eq("author_id",m.id),
  supabase.from("forum_replies").select("id",{count:"exact",head:true}).eq("author_id",m.id),
  supabase.from("profile_likes").select("actor_id",{count:"exact",head:true}).eq("profile_user_id",m.id),
  supabase.from("profile_love_events").select("id",{count:"exact",head:true}).eq("profile_user_id",m.id),
  supabase.rpc("yarnhub_get_profile_view_count",{p_username:m.username})
 ]);
 const metrics=[
  ["Friends",p.friend_count,null],["Followers",p.follower_count,null],["Following",p.following_count,null],
  ["Forum topics",topics.count,topics.error],["Forum replies",replies.count,replies.error],
  ["Profile likes",likes.count,likes.error],["Love received",loves.count,loves.error],
  ["Profile views",views.data,views.error]
 ];
 const errors=metrics.filter(x=>x[2]).map(x=>x[0]);
 if(errors.length)$("#page-status").textContent="Some statistics are temporarily unavailable: "+errors.join(", ")+".";
 const grid='<div class="stat-grid">'+metrics.map(([k,v,error])=>'<article class="stat-item"><strong>'+esc(error?"—":(v??"—"))+'</strong><span>'+esc(k)+'</span></article>').join("")+'</div><p class="muted" style="margin-top:14px">Member since '+(m.created_at?new Date(m.created_at).toLocaleDateString():"—")+' · '+esc(m.country||"Country not set")+'</p>';
 const visitors=p.is_owner?'<p style="margin-top:14px"><a href="profile-visitors.html" style="color:#e4c16d">View my profile visitors →</a></p>':"";
 $("#page-content").innerHTML=grid+visitors;
}
