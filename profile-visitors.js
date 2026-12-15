import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s),esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
async function init(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}
 const {data:me,error:meError}=await supabase.from("profiles").select("id,username").eq("id",session.user.id).maybeSingle();
 if(meError||!me){$("#page-status").textContent=meError?.message||"Profile not found.";return;}
 const requested=(new URLSearchParams(location.search).get("username")||me.username).toLowerCase();
 if(requested!==me.username.toLowerCase()){$("#page-status").textContent="Only the profile owner can view visitor history.";$("#page-content").innerHTML='<p class="content-empty">This page is private.</p>';return;}
 $("#back-profile").href="profile.html?username="+encodeURIComponent(me.username);
 $("#page-title").textContent="Your Profile Visitors";
 const {data:rows,error}=await supabase.from("member_profile_views").select("viewer_id,viewed_at").eq("profile_user_id",me.id).order("viewed_at",{ascending:false}).limit(100);
 if(error){$("#page-status").textContent=error.message;return;}
 const ids=[...new Set((rows||[]).map(x=>x.viewer_id))];
 if(!ids.length){$("#page-content").innerHTML='<p class="content-empty">No profile visits recorded yet.</p>';return;}
 const {data:members,error:memberError}=await supabase.rpc("yarnhub_get_member_public_cards",{p_user_ids:ids});
 if(memberError){$("#page-status").textContent=memberError.message;return;}
 const map=new Map((members||[]).map(x=>[x.id,x]));
 $("#page-content").innerHTML='<div class="content-list">'+rows.map(row=>{
  const p=map.get(row.viewer_id);if(!p)return "";
  const name=p.display_name||p.username;const avatar=p.avatar_url?'<img class="avatar" src="'+esc(p.avatar_url)+'" alt="">':'<span class="avatar">'+esc(name.slice(0,1).toUpperCase())+'</span>';
  const immortal=p.is_immortal===true,bucket=immortal?p.immortal_badge_bucket:p.rank_badge_bucket,path=immortal?p.immortal_badge_path:p.rank_badge_path;
  const badge=bucket==="yarnhub-official-badges"&&path?supabase.storage.from(bucket).getPublicUrl(path).data?.publicUrl:"";
  return '<article class="visitor-card">'+avatar+'<div class="info"><a href="profile.html?username='+encodeURIComponent(p.username)+'">'+esc(name)+'</a><small>@'+esc(p.username)+' · '+new Date(row.viewed_at).toLocaleString()+'</small><span class="visitor-rank">'+(badge?'<img src="'+esc(badge)+'" alt="">':"")+esc(immortal?"Immortal":p.rank_name||"Newbie")+'</span></div></article>';
 }).join("")+'</div>';
}
await init();