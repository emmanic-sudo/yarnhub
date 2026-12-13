import { supabase } from "./yarnhub-client.js?v=20261212-shared-client";

const $=s=>document.querySelector(s);
const {data:{session}}=await supabase.auth.getSession();
if(!session){window.location.replace("index.html");throw new Error("Sign in required");}

let lastLagosDate=null;
const lagosParts=()=>{
 const parts=new Intl.DateTimeFormat("en-GB",{
  timeZone:"Africa/Lagos",year:"numeric",month:"2-digit",day:"2-digit",
  weekday:"short",hour:"2-digit",minute:"2-digit",hourCycle:"h23"
 }).formatToParts(new Date());
 return Object.fromEntries(parts.map(p=>[p.type,p.value]));
};
function updateLagosClock(){
 const p=lagosParts();
 $("#member-date").textContent=new Intl.DateTimeFormat("en-GB",{
  timeZone:"Africa/Lagos",weekday:"short",day:"2-digit",month:"short",year:"numeric",
  hour:"2-digit",minute:"2-digit",hourCycle:"h23"
 }).format(new Date())+" WAT";
 const todayKey=p.year+"-"+p.month+"-"+p.day;
 if(lastLagosDate!==null && todayKey!==lastLagosDate) loadPage(1);
 lastLagosDate=todayKey;
 const nextMidnight=Date.UTC(Number(p.year),Number(p.month)-1,Number(p.day)+1)-60*60*1000;
 let seconds=Math.max(0,Math.floor((nextMidnight-Date.now())/1000));
 const h=String(Math.floor(seconds/3600)).padStart(2,"0");
 const m=String(Math.floor((seconds%3600)/60)).padStart(2,"0");
 const s=String(seconds%60).padStart(2,"0");
 const el=$("#member-day-reset-countdown");
 if(el) el.textContent="Daily reset in "+h+":"+m+":"+s+" · 12:00 AM WAT";
}
updateLagosClock();
setInterval(updateLagosClock,1000);

let currentPage=1,totalPages=1;
async function loadPage(page=1){
 const list=$("#member-day-leaderboard"),pager=$("#member-day-pagination");
 list.textContent="Loading…";
 let data,error;
 try { ({data,error}=await supabase.rpc("yarnhub_get_member_day_page",{p_page:page})); }
 catch(e) { error=e; }
 if(error){
  list.replaceChildren();
  const p=document.createElement("p");p.className="empty-feed";p.textContent="We couldn’t load the Top 10 right now. Please try again.";
  const retry=document.createElement("button");retry.type="button";retry.textContent="Try again";retry.addEventListener("click",()=>loadPage(page));
  list.append(p,retry);pager.hidden=true;return;
 }
 list.replaceChildren();
 if(!data?.length){const p=document.createElement("p");p.className="empty-feed";p.textContent="No eligible points have been recorded today yet.";list.append(p);pager.hidden=true;return;}
 currentPage=Number(data[0].current_page)||1;totalPages=Number(data[0].total_pages)||1;
 data.forEach(row=>{
  const item=document.createElement("div");item.className="member-day-row";
  const rank=document.createElement("b");rank.className="member-day-rank";rank.textContent=Number(row.rank)+".";
  const name=document.createElement("a");name.className="member-day-name";name.href="profile.html?username="+encodeURIComponent(row.username);name.textContent=row.username;
  const points=document.createElement("b");points.className="member-day-points";points.textContent="Points: "+Number(row.total_points);
  item.append(rank,name,points);list.append(item);
 });
 pager.hidden=false;$("#member-day-page-label").textContent=currentPage+"/"+totalPages;
 $("#member-day-prev").disabled=currentPage<=1;$("#member-day-next").disabled=currentPage>=totalPages;
 $("#member-day-jump-input").max=String(totalPages);$("#member-day-jump-input").value=String(currentPage);
}
$("#member-day-prev").addEventListener("click",()=>{if(currentPage>1)loadPage(currentPage-1);});
$("#member-day-next").addEventListener("click",()=>{if(currentPage<totalPages)loadPage(currentPage+1);});
$("#member-day-jump-button").addEventListener("click",()=>{const p=Number($("#member-day-jump-input").value);if(Number.isInteger(p)&&p>=1&&p<=totalPages)loadPage(p);});
$("#member-day-jump-input").addEventListener("keydown",e=>{if(e.key==="Enter")$("#member-day-jump-button").click();});
await loadPage();
