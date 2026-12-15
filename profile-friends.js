import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function badgeUrl(bucket,path){if(bucket!=="yarnhub-official-badges"||!path)return "";return supabase.storage.from(bucket).getPublicUrl(path).data?.publicUrl||"";}
function card(p){
 const name=p.display_name||p.username||"YarnHub member";
 const avatar=p.avatar_url&&/^(https?:\/\/|data:image\/)/i.test(p.avatar_url)
  ?'<img class="list-avatar" src="'+esc(p.avatar_url)+'" alt="" loading="lazy">'
  :'<span class="list-avatar">'+esc(name.slice(0,1).toUpperCase())+'</span>';
 const immortal=p.is_immortal===true;
 const badge=immortal?badgeUrl(p.immortal_badge_bucket,p.immortal_badge_path):badgeUrl(p.rank_badge_bucket,p.rank_badge_path);
 return '<article class="list-card">'+avatar+'<div class="list-info"><a href="profile.html?username='+encodeURIComponent(p.username)+'">'+esc(name)+'</a><small>@'+esc(p.username)+' · '+esc(p.country||"YarnHub member")+'</small><span class="list-rank">'+(badge?'<img src="'+esc(badge)+'" alt="">':"")+(immortal?"Immortal":esc(p.rank_name||"Newbie"))+'</span></div></article>';
}
async function init(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}
 const username=(new URLSearchParams(location.search).get("username")||"").trim();
 if(!username){$("#list-status").textContent="No member username was provided.";$("#list-cards").replaceChildren();return;}
 const {data:profile,error}=await supabase.rpc("yarnhub_get_member_profile",{p_username:username});
 if(error||!profile?.profile){$("#list-status").textContent=error?.message||"Member not found.";$("#list-cards").replaceChildren();return;}
 const member=profile.profile;
 $("#list-title").textContent=(member.display_name||member.username)+"'s Friends";
 $("#list-subtitle").textContent=Number(profile.friend_count||0).toLocaleString()+" friends";
 $("#profile-back").href="profile.html?username="+encodeURIComponent(member.username);
 if(profile.is_blocked_by||profile.is_blocking){$("#list-cards").innerHTML='<p class="list-empty">This member list is unavailable because of a block.</p>';return;}
 const {data,error:listError}=await supabase.rpc("yarnhub_get_member_friends",{p_username:member.username});
 const rows=Array.isArray(data)?data:[];
 if(listError){$("#list-status").textContent=listError.message;$("#list-cards").innerHTML='<p class="list-empty">Could not load friends.</p>';return;}
 $("#list-cards").innerHTML=rows.length?rows.map(card).join(""):'<p class="list-empty">No friends to show yet.</p>';
}
await init();