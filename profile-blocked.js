import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
async function boot(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}
 const {data:blocks,error}=await supabase.from("user_blocks").select("blocked_id,created_at").eq("blocker_id",session.user.id).order("created_at",{ascending:false});
 if(error){$("#status").textContent=error.message;$("#rows").innerHTML='<p class="empty">Your block list could not be loaded.</p>';return;}
 const ids=(blocks||[]).map(x=>x.blocked_id);if(!ids.length){$("#rows").innerHTML='<p class="empty">You have not blocked any members.</p>';return;}
 const {data:members,error:membersError}=await supabase.rpc("yarnhub_get_member_public_cards",{p_user_ids:ids});
 if(membersError){$("#status").textContent=membersError.message;return;}
 const map=new Map((members||[]).map(x=>[x.id,x]));
 $("#rows").replaceChildren();
 for(const item of blocks){
  const m=map.get(item.blocked_id);if(!m)continue;
  const row=document.createElement("article");row.className="row";
  const avatar=document.createElement(m.avatar_url?"img":"span");avatar.className=m.avatar_url?"":"avatar";if(m.avatar_url)avatar.src=m.avatar_url;else avatar.textContent=(m.display_name||m.username||"?").slice(0,1).toUpperCase();
  const info=document.createElement("div");info.className="info";const link=document.createElement("a");link.href="profile.html?username="+encodeURIComponent(m.username);link.textContent=m.display_name||m.username;const small=document.createElement("small");small.textContent="@"+m.username;info.append(link,small);
  const btn=document.createElement("button");btn.type="button";btn.textContent="Unblock";btn.addEventListener("click",async()=>{if(!confirm("Unblock @"+m.username+"?"))return;btn.disabled=true;const {error}=await supabase.from("user_blocks").delete().eq("blocker_id",session.user.id).eq("blocked_id",m.id);if(error){btn.disabled=false;$("#status").textContent=error.message;return;}row.remove();$("#status").textContent="@"+m.username+" has been unblocked.";if(!$("#rows").children.length)$("#rows").innerHTML='<p class="empty">You have not blocked any members.</p>';});
  row.append(avatar,info,btn);$("#rows").append(row);
 }
}
await boot();