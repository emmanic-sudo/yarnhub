import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s);
const fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
function render(item){
 const card=document.createElement("article");
 card.className="farm-achievement-card"+(item.earned?" is-earned":" is-locked");
 const icon=document.createElement("div");icon.className="farm-achievement-icon";icon.textContent=item.badge_icon;
 const title=document.createElement("h3");title.textContent=item.title;
 const desc=document.createElement("p");desc.textContent=item.description;
 const status=document.createElement("strong");status.className="farm-achievement-status";status.textContent=item.earned?"UNLOCKED":"LOCKED";
 const progress=document.createElement("div");progress.className="farm-achievement-progress";
 const track=document.createElement("div");track.className="farm-achievement-track";
 const fill=document.createElement("span");const pct=item.target_value?Math.min(100,Math.round(Number(item.progress_value||0)/Number(item.target_value)*100)):0;fill.style.width=pct+"%";track.append(fill);
 const detail=document.createElement("small");
 detail.textContent=item.earned?"Earned "+new Date(item.earned_at).toLocaleDateString():fmt(item.progress_value)+" / "+fmt(item.target_value)+" progress";
 progress.append(track,detail);
 card.append(icon,title,desc,status,progress);return card;
}
async function boot(){
 const {data:{session},error:authError}=await supabase.auth.getSession();
 if(authError)throw authError;if(!session){location.replace("../index.html");return;}
 const {data,error}=await supabase.rpc("yarnhub_get_farm_achievements");
 if(error)throw error;
 const rows=Array.isArray(data)?data:[];
 const earned=rows.filter(x=>x.earned).length;
 $("#achievement-count").textContent=earned+" of "+rows.length+" achievements unlocked";
 $("#achievement-status").textContent=earned===rows.length?"You've unlocked every farm achievement!":earned?"Keep farming — your next badge is waiting.":"Your first badge is waiting. Sell your first crop to unlock it!";
 const fragment=document.createDocumentFragment();rows.forEach(row=>fragment.append(render(row)));$("#achievement-list").append(fragment);
}
boot().catch(error=>{$("#achievement-status").textContent=error.message||"Could not load achievements.";console.error("Farm achievements:",error);});
