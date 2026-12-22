import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const esc=v=>String(v??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const date=v=>v?new Date(v).toLocaleString():"No deadline";
function renderGoal(g){
 const pct=Math.min(100,Math.round(Number(g.total_points||0)/Math.max(1,Number(g.target_points))*100));
 const leaders=(g.leaderboard||[]).map((x,i)=>'<div class="leader-row"><span>'+String(i+1)+'. '+esc(x.display_name||x.username)+'</span><b>'+Number(x.points).toLocaleString()+' pts</b></div>').join("");
 return '<article class="goal-card"><div class="goal-head"><h3>'+esc(g.title)+'</h3><span class="pill '+(g.status==="completed"?"completed":"")+'">'+esc(g.status)+'</span></div>'+(g.description?'<p class="desc">'+esc(g.description)+'</p>':"")+'<div class="progress-track" role="progressbar" aria-valuenow="'+pct+'" aria-valuemin="0" aria-valuemax="100"><div class="progress-fill" style="width:'+pct+'%"></div></div><div class="metrics"><span><strong>'+Number(g.total_points||0).toLocaleString()+'</strong> / '+Number(g.target_points).toLocaleString()+' points</span><span>'+pct+'%</span></div><div class="metrics"><span>'+Number(g.contributors||0)+' contributors</span><span>Ends: '+esc(date(g.ends_at))+'</span></div>'+(g.community_reward?'<div class="reward">🏆 Community reward: '+esc(g.community_reward)+'</div>':"")+'<p class="my-points">Your contribution: '+Number(g.my_points||0)+' points</p>'+(leaders?'<details class="leaders"><summary>Top contributors</summary>'+leaders+'</details>':"")+'</article>';
}
async function load(){
 const status=$("#goal-status");status.textContent="Loading community goals…";
 const {data,error}=await supabase.rpc("yarnhub_get_community_goal_data");
 if(error){status.textContent="Could not load goals: "+error.message;$("#active-goals").innerHTML='<div class="empty">Please refresh and try again.</div>';return;}
 const goals=data?.goals||[];$("#admin-panel").hidden=!data?.is_admin;
 const active=goals.filter(g=>g.status==="active"),past=goals.filter(g=>g.status!=="active");
 $("#active-goals").innerHTML=active.length?active.map(renderGoal).join(""):'<div class="empty">No active mission yet. A new community goal will appear here.</div>';
 $("#past-goals").innerHTML=past.length?past.map(renderGoal).join(""):'<div class="empty">Our completed community achievements will be saved here.</div>';
 status.textContent="Progress updates automatically when members publish forum topics or replies.";
}
$("#goal-form").addEventListener("submit",async e=>{
 e.preventDefault();const button=$("#goal-submit");button.disabled=true;button.textContent="Publishing…";
 const deadline=$("#goal-deadline").value?new Date($("#goal-deadline").value).toISOString():null;
 const {error}=await supabase.rpc("yarnhub_admin_create_community_goal",{p_title:$("#goal-title").value.trim(),p_description:$("#goal-description").value.trim(),p_target_points:Number($("#goal-target").value),p_ends_at:deadline,p_community_reward:$("#goal-reward").value.trim()});
 button.disabled=false;button.textContent="Publish community goal";
 if(error){$("#goal-status").textContent="Could not publish goal: "+error.message;return;}
 $("#goal-form").reset();$("#goal-target").value=500;$("#goal-status").textContent="Community goal published successfully.";await load();
});
const {data:{session}}=await supabase.auth.getSession();
if(!session){location.replace("index.html");}else{await load();window.setInterval(()=>{if(document.visibilityState==="visible")void load();},30000);supabase.auth.onAuthStateChange((_event,next)=>{if(!next)location.replace("index.html");});}
