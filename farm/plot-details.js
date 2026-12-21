import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s);
const names={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const icons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
const labels={water:"Water",fertilizer:"Fertilizer",boost:"Farm Boost"};
const buttons={water:"water-button",fertilizer:"fertilizer-button",boost:"boost-button"};
let boostCost=0;
const cooldownMs={water:5*60*1000,fertilizer:10*60*1000};
let cooldowns={};
function requestKey(){if(crypto.randomUUID)return crypto.randomUUID();const a=new Uint8Array(16);crypto.getRandomValues(a);a[6]=(a[6]&15)|64;a[8]=(a[8]&63)|128;const h=[...a].map(x=>x.toString(16).padStart(2,"0")).join("");return h.slice(0,8)+"-"+h.slice(8,12)+"-"+h.slice(12,16)+"-"+h.slice(16,20)+"-"+h.slice(20);}
let plotId=null,plot=null,state=null,poll=null,clock=null;
function say(message,error=false){const el=$("#farm-action-message");el.textContent=message;el.classList.toggle("farm-error",error);}
function secondsLeft(action){return Math.max(0,Math.ceil((Number(action._secondsLeft||0)-(performance.now()-Number(action._anchor||performance.now()))/1000)));}
function syncState(data){state=data;const anchor=performance.now();for(const action of state.actions||[]){action._anchor=anchor;action._secondsLeft=Number(action.seconds_left??Math.max(0,Math.ceil((new Date(action.completes_at).getTime()-Date.now())/1000)));}state._harvestAnchor=anchor;state._harvestSeconds=Number(data.harvest_seconds_left??(data.harvest_ready_at?Math.max(0,Math.ceil((new Date(data.harvest_ready_at).getTime()-Date.now())/1000)):0));}
function harvestSecondsLeft(){return state?Math.max(0,Math.ceil(state._harvestSeconds-(performance.now()-state._harvestAnchor)/1000)):0;}
function fmt(value){return new Intl.NumberFormat("en-NG").format(Number(value||0));}
function durationText(seconds){if(seconds>=3600){const h=Math.floor(seconds/3600),m=Math.floor(seconds%3600/60),s=seconds%60;return h+"h "+String(m).padStart(2,"0")+"m "+String(s).padStart(2,"0")+"s";}if(seconds>=60){const m=Math.floor(seconds/60),s=seconds%60;return m+"m "+String(s).padStart(2,"0")+"s";}return seconds+"s";}
function paint(){
 if(!state)return;
 const countdownBox=$("#active-countdowns");
 const activeRows=(state.actions||[]).filter(a=>a.completed_at==null);
 countdownBox.replaceChildren();
 if(!activeRows.length){const empty=document.createElement("p");empty.className="farm-muted";empty.textContent="No active crop action countdowns.";countdownBox.append(empty);}
 for(const a of activeRows){const row=document.createElement("div");row.className="farm-countdown-row";const name=document.createElement("strong");name.textContent=labels[a.action_type]||a.action_type;const time=document.createElement("span");const left=secondsLeft(a);time.textContent=left>0?durationText(left)+" remaining":"Finishing…";row.append(name,time);countdownBox.append(row);}
 const pct=Number(state.growth_progress||0);
 const now=Date.now();
 const mature=!state.sold&&pct>=100;
 const firstCrop=!!state.first_crop_free;
 const tendCard=$("#tend-card"),harvestCard=$("#harvest-card"),telegramCard=$("#mature-telegram-card"),telegramLink=$("#send-mature-telegram");
 if(tendCard)tendCard.hidden=mature;
 // Harvest waiting countdown must remain visible at 100% growth; Telegram is optional.
 if(harvestCard)harvestCard.hidden=false;
 if(telegramCard)telegramCard.hidden=!mature||firstCrop;
 if(telegramLink)telegramLink.href="send-telegram.html?plot="+encodeURIComponent(plotId);
 countdownBox.hidden=mature;
 const harvestButton=$("#harvest-button"),harvestStage=$("#harvest-stage"),harvestCountdown=$("#harvest-countdown");
 if(state.sold_immediately){harvestStage.textContent="Your free first crop has been sold immediately.";harvestCountdown.textContent="Your first-crop exception has been used. Your next crop follows the normal harvest rules.";harvestButton.hidden=true;}
 else if(state.sold){harvestStage.textContent="This crop has been harvested and moved to your Farm Inventory.";harvestCountdown.textContent="Your field is free to plant again. Selling opens after four hours in Farm Inventory.";harvestButton.hidden=true;}
 else if(pct<100){harvestStage.textContent="Your crop must reach 100% growth before its harvest waiting period begins.";harvestCountdown.textContent="Growth remaining: "+(100-pct)+"%.";harvestButton.hidden=true;}
 else if(firstCrop){harvestStage.textContent="Your free first crop has reached 100% growth.";harvestCountdown.textContent="No waiting period. Sell your first crop now.";harvestButton.textContent="Sell First Crop Now";harvestButton.hidden=false;harvestButton.disabled=false;}
 else {const left=harvestSecondsLeft();harvestStage.textContent="Growth complete! Your crop is now in its separate harvest waiting period.";harvestCountdown.textContent=left>0?"Harvest opens in "+durationText(left)+".":"Your crop is ready to harvest.";harvestButton.textContent="Harvest Crop";harvestButton.hidden=left>0;harvestButton.disabled=false;}
 $("#growth-clock").textContent=pct.toFixed(pct%1?1:0)+"%";
 $("#growth-progress").style.width=pct+"%";
 $("#growth-percent").textContent=pct.toFixed(pct%1?1:0)+"% complete";
 $("#growth-state").textContent=pct>=100?"Growth complete! Your crop is moving to its separate harvest waiting stage.":"Water and Fertilizer add growth instantly when used. Farm Boost completes after 20 minutes.";
 const active={};for(const a of state.actions||[])active[a.action_type]=a;
  for(const action of ["water","fertilizer","boost"]){
  const button=$("#"+buttons[action]),status=$("#"+action+"-status"),running=active[action],left=running?secondsLeft(running):0;
  if(running){button.disabled=true;button.textContent=labels[action]+" in progress";status.textContent=left? "Completes in "+durationText(left):"Finishing…";}
  else if(pct>=100){button.disabled=true;button.textContent="Growth complete";status.textContent="No more actions needed";}
  else{
   const cooldownEnd=action!=="boost"&&cooldowns[action]?new Date(cooldowns[action]).getTime()+cooldownMs[action]:0;
   const wait= Math.max(0,Math.ceil((cooldownEnd-now)/1000));
   button.disabled=(action==="boost"&&boostCost<=0)||wait>0;
   button.textContent=wait>0?(labels[action]+" available in "+durationText(wait)):(action==="water"?"Water now (+10%)":action==="fertilizer"?"Fertilize now (+10%)":"Start Farm Boost");
   status.textContent=wait>0?"Next use in "+durationText(wait):(action==="boost"?(boostCost>0?"Cost: "+fmt(boostCost)+" FP · +20% after 20 minutes":"Crop value unavailable"):action==="water"?"Instant +10% · Free · 5-minute reuse wait":"Instant +10% · Free · 10-minute reuse wait");
  }
 }
}
async function refresh(){
 const {data,error}=await supabase.rpc("yarnhub_get_plot_growth",{p_plot_id:plotId});
 if(error)throw error;
 syncState(data);
 const {data:recent,error:cooldownError}=await supabase.from("yarnhub_farm_plot_actions")
  .select("action_type,started_at").eq("plot_id",plotId)
  .in("action_type",["water","fertilizer"]).gte("started_at",plot.planted_at).order("started_at",{ascending:false}).limit(20);
 if(cooldownError)throw cooldownError;
 cooldowns={};
 for(const row of recent||[]){
  if(!cooldowns[row.action_type])cooldowns[row.action_type]=row.started_at;
 }
 paint();
}
async function harvest(){
 const button=$("#harvest-button");button.disabled=true;say("");
 try{
  const {data,error}=await supabase.rpc("yarnhub_harvest_crop",{p_plot_id:plotId});
  if(error)throw error;
  state.sold=true;state.sold_immediately=!!data.sold_immediately;state.first_crop_free=false;state.growth_progress=0;plot.crop_key=null;paint();
  if(data.sold_immediately){
   $("#harvest-message").textContent="Your first crop was sold immediately: +"+fmt(data.farm_points_awarded)+" FP. You can plant another crop now.";
   say("First crop sold immediately. Your field is free.");
  }else{
   $("#harvest-message").textContent="Harvest saved to your Farm Inventory. It will be available to sell four hours after harvest. You can plant another crop now.";
   say("Harvest completed. Your field is free.");
  }
  if(poll)clearInterval(poll);if(clock)clearInterval(clock);
  for(const action of ["water","fertilizer","boost"]){const b=$("#"+buttons[action]);b.disabled=true;b.textContent="Harvested";}
 }catch(e){say(e.message||"Could not harvest this crop.",true);button.disabled=false;await refresh().catch(()=>{});}
}
async function start(action){
 const button=$("#"+buttons[action]);button.disabled=true;say("");
 try{
  const {data,error}=await supabase.rpc("yarnhub_start_plot_action",{p_plot_id:plotId,p_action_type:action});
  if(error)throw error;if(action==="water"||action==="fertilizer")cooldowns[action]=new Date().toISOString();syncState(data);paint();
  say(action==="water"?"Water applied: +10% instantly. You can water again after 5 minutes.":action==="fertilizer"?"Fertilizer applied: +10% instantly. You can fertilize again after 10 minutes.":"Farm Boost started. +20% growth will be added when its 20-minute countdown finishes.");
 }catch(e){say(e.message||"Could not start this action.",true);await refresh().catch(()=>{});}
}
async function boot(){
 const {data:{session},error:ae}=await supabase.auth.getSession();if(ae)throw ae;if(!session){location.replace("../index.html");return;}
 plotId=new URLSearchParams(location.search).get("plot");if(!plotId){$("#growth-state").textContent="No plot was selected.";return;}
 const {data:farm,error:fe}=await supabase.from("yarnhub_farms").select("id,farm_name").maybeSingle();if(fe)throw fe;if(!farm)throw new Error("Farm not found.");
 const {data:p,error}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,plot_status,crop_key,planted_at").eq("id",plotId).eq("farm_id",farm.id).maybeSingle();
 if(error)throw error;if(!p||!p.crop_key)throw new Error("This crop could not be found.");plot=p;
 const {data:crop,error:ce}=await supabase.from("yarnhub_farm_crop_catalog").select("harvest_reward_fp").eq("crop_key",p.crop_key).maybeSingle();
 if(ce)throw ce;boostCost=crop?Math.ceil(Number(crop.harvest_reward_fp)*0.20):0;
 $("#crop-title").textContent=(icons[p.crop_key]||"🌱")+" "+(names[p.crop_key]||"Crop");
 $("#crop-subtitle").textContent=farm.farm_name+" · Plot "+p.plot_number;$("#crop-plot").textContent="Plot "+p.plot_number+" · "+farm.farm_name;
 $("#planted-time").textContent="Planted: "+new Date(p.planted_at).toLocaleString();
 for(const action of ["water","fertilizer","boost"])$("#"+buttons[action]).addEventListener("click",()=>start(action));
 $("#harvest-button").addEventListener("click",harvest);
 await refresh();
 poll=setInterval(()=>refresh().catch(e=>say(e.message||"Could not refresh growth status.",true)),15000);
 clock=setInterval(paint,1000);
}
window.addEventListener("pagehide",()=>{if(poll)clearInterval(poll);if(clock)clearInterval(clock);});
boot().catch(e=>{$("#growth-state").textContent=e.message||"Could not load crop progress.";console.error("Crop plantation:",e);});
