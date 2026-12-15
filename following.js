import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function card(p){
 const name=p.display_name||p.username||"YarnHub member";
 const avatar=p.avatar_url&&/^(https?:\/\/|data:image\/)/i.test(p.avatar_url)
  ?'<img class="list-avatar" src="'+esc(p.avatar_url)+'" alt="" loading="lazy">'
  :'<span class="list-avatar">'+esc(name.slice(0,1).toUpperCase())+'</span>';
 const immortal=p.is_immortal===true,bucket=immortal?p.immortal_badge_bucket:p.rank_badge_bucket,path=immortal?p.immortal_badge_path:p.rank_badge_path;
 const badge=bucket==="yarnhub-official-badges"&&path?supabase.storage.from(bucket).getPublicUrl(path).data?.publicUrl:"";
 const rank=immortal?"Immortal":(p.rank_name||"Newbie");
 return '<article class="list-card">'+avatar+'<div class="list-info"><a href="profile.html?username='+encodeURIComponent(p.username)+'">'+esc(name)+'</a><small>@'+esc(p.username)+' · '+esc(p.country||"YarnHub member")+'</small><span class="list-rank">'+(badge?'<img src="'+esc(badge)+'" alt="">':"")+esc(rank)+'</span></div></article>';
}
async function init(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}
 const username=(new URLSearchParams(location.search).get("username")||"").trim();if(!username){$("#list-status").textContent="No member username was provided.";$("#list-cards").replaceChildren();return;}
 const {data:profile,error}=await supabase.rpc("yarnhub_get_member_profile",{p_username:username});
 if(error||!profile?.profile){$("#list-status").textContent=error?.message||"Member not found.";$("#list-cards").replaceChildren();return;}
 const member=profile.profile;$("#list-title").textContent=(member.display_name||member.username)+"'s Following";$("#list-subtitle").textContent=Number(profile.following_count||0).toLocaleString()+" following";$("#profile-back").href="profile.html?username="+encodeURIComponent(member.username);
 if(profile.is_blocked_by||profile.is_blocking){$("#list-cards").innerHTML='<p class="list-empty">This member list is unavailable because of a block.</p>';return;}
 const {data:edges,error:edgeError}=await supabase.from("member_follows").select("followed_id,created_at").eq("follower_id",member.id).order("created_at",{ascending:false}).limit(500);
 if(edgeError){$("#list-status").textContent=edgeError.message;return;}
 const ids=(edges||[]).map(x=>x.followed_id);
 if(!ids.length){$("#list-cards").innerHTML='<p class="list-empty">No following to show yet.</p>';return;}
 const {data:profiles,error:profileError}=await supabase.rpc("yarnhub_get_member_public_cards",{p_user_ids:ids});
 if(profileError){$("#list-status").textContent=profileError.message;return;}
 const rows=Array.isArray(profiles)?profiles:[];
 $("#list-cards").innerHTML=rows.length?rows.map(card).join(""):'<p class="list-empty">No following to show yet.</p>';
}
await init();