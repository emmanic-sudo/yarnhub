import { supabase } from "./yarnhub-client.js?v=20261212-shared-client";

const $=s=>document.querySelector(s);
const {data:{session}}=await supabase.auth.getSession();
if(!session){window.location.replace("index.html");throw new Error("Sign in required");}

let lastLagosDate="";
const dateParts=()=>{
 const parts=new Intl.DateTimeFormat("en-GB",{timeZone:"Africa/Lagos",year:"numeric",month:"2-digit",day:"2-digit",weekday:"short"}).formatToParts(new Date());
 return Object.fromEntries(parts.map(p=>[p.type,p.value]));
};
function updateClock(){
 const p=dateParts(),today=p.year+"-"+p.month+"-"+p.day;
 const now=new Date();
 $("#member-date").textContent=new Intl.DateTimeFormat("en-GB",{timeZone:"Africa/Lagos",weekday:"short",day:"2-digit",month:"short",year:"numeric",hour:"2-digit",minute:"2-digit",hourCycle:"h23"}).format(now)+" WAT";
 $("#member-day-today").textContent=new Intl.DateTimeFormat("en-GB",{timeZone:"Africa/Lagos",weekday:"long",day:"numeric",month:"long"}).format(now)+" · WAT";
 if(lastLagosDate && today!==lastLagosDate) loadPage(1);
 lastLagosDate=today;
 // Lagos is UTC+1 year-round. Build the next Lagos midnight as a UTC instant.
 const nextMidnightUtc=Date.UTC(Number(p.year),Number(p.month)-1,Number(p.day)+1)-60*60*1000;
 const remaining=Math.max(0,Math.floor((nextMidnightUtc-now.getTime())/1000));
 const h=String(Math.floor(remaining/3600)).padStart(2,"0");
 const m=String(Math.floor((remaining%3600)/60)).padStart(2,"0");
 const s=String(remaining%60).padStart(2,"0");
 $("#member-day-reset-countdown").textContent=h+":"+m+":"+s;
}
updateClock();
setInterval(updateClock,1000);
document.addEventListener("visibilitychange",()=>{if(!document.hidden){updateClock();loadPage(currentPage);}});

let currentPage=1,totalPages=1,refreshing=false;
async function loadPage(page=1){
 if(refreshing)return;
 refreshing=true;
 const list=$("#member-day-leaderboard"),pager=$("#member-day-pagination");
 list.replaceChildren();
 const loading=document.createElement("div");loading.className="md-empty";loading.textContent="Updating today’s rankings…";list.append(loading);
 let data,error;
 try{({data,error}=await supabase.rpc("yarnhub_get_member_day_page",{p_page:page}));}
 catch(e){error=e;}
 refreshing=false;
 if(error){
  list.replaceChildren();const empty=document.createElement("div");empty.className="md-empty";empty.textContent="The leaderboard could not load. Check your connection and try again.";
  const retry=document.createElement("button");retry.type="button";retry.textContent="Try again";retry.addEventListener("click",()=>loadPage(page));
  list.append(empty,retry);pager.hidden=true;return;
 }
 list.replaceChildren();
 if(!data?.length){
  const empty=document.createElement("div");empty.className="md-empty";empty.textContent="No points have been recorded today yet. Be the first to climb the leaderboard.";
  list.append(empty);pager.hidden=true;return;
 }
 currentPage=Number(data[0].current_page)||1;totalPages=Number(data[0].total_pages)||1;
 data.forEach(row=>{
  const item=document.createElement("div");item.className="member-day-row";
  const place=Number(row.rank);
  if(place===1)item.classList.add("md-first");else if(place===2)item.classList.add("md-second");else if(place===3)item.classList.add("md-third");
  const rank=document.createElement("b");rank.className="member-day-rank";rank.textContent=place===1?"👑":place===2?"🥈":place===3?"🥉":place+".";
  const name=document.createElement("a");name.className="member-day-name";name.href="profile.html?username="+encodeURIComponent(row.username);name.textContent=row.username;
  const points=document.createElement("b");points.className="member-day-points";points.textContent=Number(row.total_points).toLocaleString()+" pts";
  item.append(rank,name,points);list.append(item);
 });
 pager.hidden=totalPages<=1;
 $("#member-day-page-label").textContent="Page "+currentPage+" of "+totalPages;
 $("#member-day-prev").disabled=currentPage<=1;$("#member-day-next").disabled=currentPage>=totalPages;
}
$("#member-day-prev").addEventListener("click",()=>{if(currentPage>1)loadPage(currentPage-1);});
$("#member-day-next").addEventListener("click",()=>{if(currentPage<totalPages)loadPage(currentPage+1);});
await loadPage(1);
setInterval(()=>{if(!document.hidden)loadPage(currentPage);},60000);
