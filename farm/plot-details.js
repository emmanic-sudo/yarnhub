import { supabase } from "../yarnhub-client.js?v=20261212-farm";
const $=s=>document.querySelector(s),names={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"},icons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};let interval=null;
function render(p){const start=new Date(p.planted_at).getTime(),end=new Date(p.ready_at).getTime(),now=Date.now(),total=Math.max(1,Number(p.growth_seconds)*1000),left=Math.max(0,end-now),elapsed=Math.min(total,Math.max(0,now-start)),pct=Math.min(100,Math.floor(elapsed/total*100));$("#growth-progress").style.width=pct+"%";$("#growth-percent").textContent=pct+"% complete";
 if(left<=0){$("#growth-clock").textContent="READY";$("#growth-state").textContent="Your crop is fully grown and ready for the harvest stage.";return;}
 const n=Math.floor(left/1000),d=Math.floor(n/86400),h=Math.floor(n%86400/3600),m=Math.floor(n%3600/60),s=n%60;$("#growth-clock").textContent=(d?d+"d ":"")+[h,m,s].map(x=>String(x).padStart(2,"0")).join(":");$("#growth-state").textContent="Growing… your timer continues while you are offline.";
}
async function boot(){const {data:{session},error:ae}=await supabase.auth.getSession();if(ae)throw ae;if(!session){location.replace("../index.html");return;}const id=new URLSearchParams(location.search).get("plot");if(!id){$("#growth-state").textContent="No plot was selected.";return;}
 const {data:farm,error:fe}=await supabase.from("yarnhub_farms").select("id,farm_name").maybeSingle();if(fe)throw fe;if(!farm){$("#growth-state").textContent="Farm not found.";return;}
 const {data:p,error}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,plot_status,crop_key,planted_at,growth_seconds,ready_at,telegram_reduction_percent").eq("id",id).eq("farm_id",farm.id).maybeSingle();if(error)throw error;if(!p||!p.crop_key||!p.ready_at){$("#growth-state").textContent="This crop could not be found.";return;}
 $("#crop-title").textContent=(icons[p.crop_key]||"🌱")+" "+(names[p.crop_key]||"Crop");$("#crop-subtitle").textContent=farm.farm_name+" · Plot "+p.plot_number;$("#crop-plot").textContent="Plot "+p.plot_number+" · "+farm.farm_name;$("#planted-time").textContent="Planted: "+new Date(p.planted_at).toLocaleString();$("#ready-time").textContent="Expected harvest: "+new Date(p.ready_at).toLocaleString();render(p);
 const sendButton=$("#send-farm-telegram"),telegramMessage=$("#farm-telegram-message");
 async function refreshTelegramState(){
  const {data:sent,error:te}=await supabase.from("yarnhub_farm_telegrams").select("id,status").eq("plot_id",p.id).eq("crop_planted_at",p.planted_at).maybeSingle();
  if(te)throw te;
  if(sent){sendButton.disabled=true;sendButton.textContent="Telegram already sent · "+sent.status;return;}
  if(Date.now()<new Date(p.ready_at).getTime()){sendButton.disabled=true;sendButton.textContent="Available after the crop finishes growing";return;}
  sendButton.disabled=false;sendButton.textContent="Send a Telegram";
 }
 await refreshTelegramState();
 sendButton.addEventListener("click",async()=>{
  sendButton.disabled=true;sendButton.textContent="Sending Telegram…";telegramMessage.textContent="";
  try{
   const {data,error:sendError}=await supabase.rpc("yarnhub_send_farm_telegram",{p_plot_id:p.id});
   if(sendError)throw sendError;
   const result=Array.isArray(data)?data[0]:data;
   telegramMessage.textContent="Telegram sent to "+(result?.recipient_display_name||"a YarnHub member")+". "+Number(result?.fp_cost||0).toLocaleString("en-NG")+" FP reserved. They have 24 hours to respond.";
   sendButton.textContent="Telegram sent";
   await refreshTelegramState();
  }catch(e){telegramMessage.textContent=e.message||"Could not send this Telegram.";sendButton.disabled=false;sendButton.textContent="Try sending again";}
 });
 interval=setInterval(()=>render(p),1000);}
window.addEventListener("pagehide",()=>{if(interval)clearInterval(interval);});boot().catch(e=>{$("#growth-state").textContent=e.message||"Could not load crop progress.";console.error("Crop progress:",e);});
