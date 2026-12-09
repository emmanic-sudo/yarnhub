import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
const supabase=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
const $=s=>document.querySelector(s);
const {data:{session}}=await supabase.auth.getSession();
if(!session){window.location.replace("index.html");throw new Error("Sign in required");}
$("#member-date").textContent=new Intl.DateTimeFormat(undefined,{weekday:"short",day:"2-digit",month:"short",year:"2-digit",hour:"2-digit",minute:"2-digit"}).format(new Date());
let currentPage=1,totalPages=1;
async function loadPage(page=1){
 const list=$("#member-day-leaderboard"),pager=$("#member-day-pagination");
 list.textContent="Loading…";
 const {data,error}=await supabase.rpc("yarnhub_get_member_day_page",{p_page:page});
 if(error){list.textContent="Leaderboard is temporarily unavailable.";pager.hidden=true;return;}
 list.replaceChildren();
 if(!data?.length){const p=document.createElement("p");p.className="empty-feed";p.textContent="No points recorded yet today.";list.append(p);pager.hidden=true;return;}
 currentPage=Number(data[0].current_page)||1;totalPages=Number(data[0].total_pages)||1;
 data.forEach(row=>{
  const item=document.createElement("div");item.className="member-day-row";
  const name=document.createElement("span");name.className="member-day-name";name.textContent=row.display_name||row.username;
  const points=document.createElement("b");points.className="member-day-points";points.textContent="Point: "+Number(row.total_points);
  item.append(name,points);list.append(item);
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
