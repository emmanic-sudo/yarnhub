import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s);
const names={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const icons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
const labels={water:"Water",fertilizer:"Fertilizer"};
const boostPrices={chili:{quick:100,super:300,instant:500},beet:{quick:100,super:300,instant:500},pumpkin:{quick:200,super:600,instant:1000},pineapple:{quick:200,super:600,instant:1000},apple:{quick:300,super:900,instant:1500},orange:{quick:300,super:900,instant:1500},grapes:{quick:400,super:1200,instant:2000},strawberry:{quick:400,super:1200,instant:2000},watermelon:{quick:500,super:1500,instant:2500}};
const buttons={water:"water-button",fertilizer:"fertilizer-button"};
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
 if(!activeRows.length){const empty=document.createElement("p");empty.className="farm-muted";empty.textContent="No active countdowns. Start watering, fertilizer or boost to begin.";countdownBox.append(empty);}
 for(const a of activeRows){const row=document.createElement("div");row.className="farm-countdown-row";const name=document.createElement("strong");name.textContent=labels[a.action_type]||a.action_type;const time=document.createElement("span");const left=secondsLeft(a);time.textContent=left>0?durationText(left)+" remaining":"Finishing…";row.append(name,time);countdownBox.append(row);}
 const pct=Number(state.growth_progress||0);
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
 $("#growth-state").textContent=pct>=100?"Growth complete! Your crop is moving to its separate harvest waiting stage.":"Keep tending your crop. Watering adds growth steadily from the moment it starts.";
 const active={};for(const a of state.actions||[])active[a.action_type]=a;
 for(const type of ["quick","super","instant"])$("#"+type+"-growth-boost").disabled=pct>=100;
 for(const action of ["water","fertilizer"]){
  const button=$("#"+buttons[action]),status=$("#"+action+"-status"),running=active[action],left=running?secondsLeft(running):0;
  if(running){button.disabled=true;button.textContent=labels[action]+" in progress";status.textContent=left? "Completes in "+durationText(left):"Finishing…";}
  else if(pct>=100){button.disabled=true;button.textContent="Growth complete";status.textContent="No more actions needed";}
  else{button.disabled=false;button.textContent=action==="water"?"Start watering":action==="fertilizer"?"Add fertilizer":"Boost · "+fmt(boostCosts[plot.crop_key]||0)+" FP";status.textContent=action==="boost"?"20 minutes · +20% growth · "+fmt(boostCosts[plot.crop_key]||0)+" FP":"Ready to start";}
 }
}
async function refresh(){
 const {data,error}=await supabase.rpc("yarnhub_get_plot_growth",{p_plot_id:plotId});
 if(error)throw error;syncState(data);paint();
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
  for(const action of ["water","fertilizer"]){const b=$("#"+buttons[action]);b.disabled=true;b.textContent="Harvested";}
 }catch(e){say(e.message||"Could not harvest this crop.",true);button.disabled=false;await refresh().catch(()=>{});}
}
async function start(action){
 const button=$("#"+buttons[action]);button.disabled=true;say("");
 try{
  const {data,error}=await supabase.rpc("yarnhub_start_plot_action",{p_plot_id:plotId,p_action_type:action});
  if(error)throw error;syncState(data);paint();
  say(action==="water"?"Watering started. Growth increases during the five-minute countdown.":"Fertilizer started. +10% growth will be added when its ten-minute countdown finishes.");
 }catch(e){say(e.message||"Could not start this action.",true);await refresh().catch(()=>{});}
}
async function applyGrowthBoost(type){
 const button=$("#"+type+"-growth-boost");button.disabled=true;say("");
 try{
  const {data,error}=await supabase.rpc("yarnhub_apply_crop_boost",{p_plot_id:plotId,p_boost_type:type,p_idempotency_key:requestKey()});
  if(error)throw error;await refresh();
  say(type.toUpperCase()+" accelerator used: "+fmt(data.fp_cost)+" FP spent and "+durationText(data.seconds_removed)+" removed from the crop’s remaining growth time. Remaining FP: "+fmt(data.available_fp)+".");
 }catch(e){say(e.message||"Could not apply this accelerator.",true);await refresh().catch(()=>{});}
 finally{button.disabled=false;}
}
async function boot(){
 const {data:{session},error:ae}=await supabase.auth.getSession();if(ae)throw ae;if(!session){location.replace("../index.html");return;}
 plotId=new URLSearchParams(location.search).get("plot");if(!plotId){$("#growth-state").textContent="No plot was selected.";return;}
 const {data:farm,error:fe}=await supabase.from("yarnhub_farms").select("id,farm_name").maybeSingle();if(fe)throw fe;if(!farm)throw new Error("Farm not found.");
 const {data:p,error}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,plot_status,crop_key,planted_at").eq("id",plotId).eq("farm_id",farm.id).maybeSingle();
 if(error)throw error;if(!p||!p.crop_key)throw new Error("This crop could not be found.");plot=p;
 $("#crop-title").textContent=(icons[p.crop_key]||"🌱")+" "+(names[p.crop_key]||"Crop");
 $("#crop-subtitle").textContent=farm.farm_name+" · Plot "+p.plot_number;$("#crop-plot").textContent="Plot "+p.plot_number+" · "+farm.farm_name;
 $("#planted-time").textContent="Planted: "+new Date(p.planted_at).toLocaleString();
 const prices=boostPrices[p.crop_key]||{};
 for(const type of ["quick","super","instant"])$("#"+type+"-growth-price").textContent=fmt(prices[type]||0);
 for(const action of ["water","fertilizer"])$("#"+buttons[action]).addEventListener("click",()=>start(action));
 for(const type of ["quick","super","instant"])$("#"+type+"-growth-boost").addEventListener("click",()=>applyGrowthBoost(type));
 $("#harvest-button").addEventListener("click",harvest);
 await refresh();
 poll=setInterval(()=>refresh().catch(e=>say(e.message||"Could not refresh growth status.",true)),15000);
 clock=setInterval(paint,1000);
}
window.addEventListener("pagehide",()=>{if(poll)clearInterval(poll);if(clock)clearInterval(clock);});
boot().catch(e=>{$("#growth-state").textContent=e.message||"Could not load crop progress.";console.error("Crop plantation:",e);});
