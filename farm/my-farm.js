import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s);
const fmt=v=>new Intl.NumberFormat("en-NG").format(Number(v||0));
const names={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const icons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
const actionNames={water:"Water",fertilizer:"Fertilizer",boost:"Crop accelerator"};
let activePlot=null,plotState=null,poll=null,clock=null,refreshing=false;

function setMessage(value,error=false){
 const el=$("#my-farm-message");el.textContent=value;el.classList.toggle("farm-error",error);
}
function leftSeconds(action){
 return Math.max(0,Math.ceil(Number(action._secondsLeft||0)-(performance.now()-Number(action._anchor||performance.now()))/1000));
}
function timeText(seconds){
 const h=Math.floor(seconds/3600),m=Math.floor(seconds%3600/60),s=seconds%60;
 return h? h+"h "+String(m).padStart(2,"0")+"m":m+"m "+String(s).padStart(2,"0")+"s";
}
function paintTimers(){
 if(!plotState||!activePlot)return;
 const list=$("#my-active-timers");
 if(!list)return;
 list.replaceChildren();
 const actions=(plotState.actions||[]).filter(a=>a.completed_at==null);
 if(!actions.length){
  const empty=document.createElement("small");empty.textContent="No active tending or accelerator countdowns.";empty.className="farm-muted";list.append(empty);return;
 }
 for(const action of actions){
  const row=document.createElement("div");row.className="farm-countdown-row";
  const name=document.createElement("strong");name.textContent=actionNames[action.action_type]||action.action_type;
  const time=document.createElement("span");const left=leftSeconds(action);time.textContent=left?timeText(left)+" left":"Finishing…";
  row.append(name,time);list.append(row);
 }
}
function paintProgress(){
 if(!plotState)return;
 const pct=Math.max(0,Math.min(100,Number(plotState.growth_progress||0)));
 const fill=$("#my-growth-fill");if(fill)fill.style.width=pct+"%";
 const percent=$("#my-growth-percent");if(percent)percent.textContent=pct.toFixed(pct%1?1:0)+"%";
 const state=$("#my-growth-state");
 if(state)state.textContent=pct>=100?"Growth complete · Your harvest waiting period is active or ready.":"Your crop is growing in real time, even while you are offline.";
}
function renderEmpty(message,canPlant){
 const field=$("#my-field");field.replaceChildren();
 const wrap=document.createElement("div");wrap.className="my-field-empty";
 const art=document.createElement("div");art.className="my-crop-art";art.textContent="🌱";
 const title=document.createElement("h3");title.textContent=canPlant?"Your field is ready":"Your field is currently occupied";
 const detail=document.createElement("p");detail.textContent=message;
 wrap.append(art,title,detail);
 if(canPlant){
  const link=document.createElement("a");link.className="farm-button";link.href="crop-selection.html";link.textContent="Choose an unlocked crop";
  wrap.append(link);
 }
 field.append(wrap);
}
function renderActive(plot){
 const field=$("#my-field");field.replaceChildren();
 const top=document.createElement("div");top.className="my-field-top";
 const heading=document.createElement("h2");heading.textContent="Your growing field";
 const badge=document.createElement("span");badge.className="my-field-state";badge.textContent="ONE ACTIVE CROP";
 top.append(heading,badge);
 const display=document.createElement("div");display.className="my-crop-display";
 const art=document.createElement("div");art.className="my-crop-art";art.textContent=icons[plot.crop_key]||"🌱";
 const details=document.createElement("div");
 const name=document.createElement("h3");name.textContent=names[plot.crop_key]||plot.crop_key||"Growing crop";
 const status=document.createElement("p");status.textContent="Growing on your farm";
 details.append(name,status);display.append(art,details);
 const meter=document.createElement("div");meter.className="my-growth-meter";
 const fill=document.createElement("span");fill.id="my-growth-fill";meter.append(fill);
 const copy=document.createElement("div");copy.className="my-growth-copy";
 const label=document.createElement("span");label.textContent="Growth progress";
 const percent=document.createElement("strong");percent.id="my-growth-percent";percent.textContent=Number(plot.growth_progress||0)+"%";
 copy.append(label,percent);
 const growthState=document.createElement("p");growthState.id="my-growth-state";growthState.className="farm-muted";growthState.style.fontSize=".78rem";
 const timers=document.createElement("div");timers.id="my-active-timers";timers.className="farm-countdown-list";
 const actions=document.createElement("div");actions.className="my-field-actions";
 const open=document.createElement("a");open.className="farm-button";open.href="plot-details.html?plot="+encodeURIComponent(plot.id);open.textContent="Manage crop";
 actions.append(open);
 field.append(top,display,meter,copy,growthState,timers,actions);
 paintProgress();paintTimers();
}
async function refreshGrowth(){
 if(!activePlot||refreshing)return;
 refreshing=true;
 try{
  const {data,error}=await supabase.rpc("yarnhub_get_plot_growth",{p_plot_id:activePlot.id});
  if(error)throw error;
  const anchor=performance.now();
  for(const action of data.actions||[]){
   action._anchor=anchor;
   action._secondsLeft=Number(action.seconds_left??Math.max(0,Math.ceil((new Date(action.completes_at).getTime()-Date.now())/1000)));
  }
  plotState=data;
  paintProgress();paintTimers();
 }finally{refreshing=false;}
}
async function boot(){
 const {data:{session},error:sessionError}=await supabase.auth.getSession();
 if(sessionError)throw sessionError;
 if(!session){location.replace("../index.html");return;}
 const {data:farm,error}=await supabase.from("yarnhub_farms")
  .select("id,farm_name,level,available_fp").maybeSingle();
 if(error)throw error;
 if(!farm){
  $("#my-farm-name").textContent="Your Farm";
  $("#my-farm-subtitle").textContent="Your farming journey is waiting.";
  renderEmpty("Create your farm from the Farm Dashboard to begin.",false);
  $("#farm-status").textContent="No farm has been created yet.";
  return;
 }
 $("#my-farm-name").textContent=farm.farm_name;
 $("#my-farm-subtitle").textContent="Level "+fmt(farm.level)+" · "+fmt(farm.available_fp)+" FP available";
 $("#farm-level").textContent=fmt(farm.level);
 $("#farm-fp").textContent=fmt(farm.available_fp);
 $("#my-farm-wallet").hidden=false;
 const {data:plots,error:plotError}=await supabase.from("yarnhub_farm_plots")
  .select("id,plot_number,plot_status,crop_key,planted_at,growth_progress,growth_completed_at")
  .eq("farm_id",farm.id).order("plot_number");
 if(plotError)throw plotError;
 const all=plots||[];
 const active=all.filter(p=>p.crop_key&&["planted","growing","mature"].includes(String(p.plot_status).toLowerCase()));
 if(active.length){
  activePlot=active[0];
  renderActive(activePlot);
  if(active.length>1)setMessage("We found more than one active legacy crop record. Only the first is shown here; the one-crop rule is enforced for new planting. Existing crops have not been deleted.",true);
  else setMessage("Your crop is safe here. Its growth and any active countdowns continue while you are offline.");
  await refreshGrowth();
  poll=setInterval(()=>refreshGrowth().catch(e=>setMessage(e.message||"Could not refresh crop status.",true)),15000);
  clock=setInterval(paintTimers,1000);
 }else{
  const empty=all.some(p=>String(p.plot_status).toLowerCase()==="empty");
  renderEmpty(empty?"Your field is clear. Choose any crop you have permanently unlocked and plant it for free.":"There is no empty field available yet. Check your existing farm records before planting again.",empty);
  setMessage("Only one crop can grow at a time. After harvest, you can plant another crop for free.");
 }
 $("#farm-status").textContent="Farm Level "+fmt(farm.level)+" · Available FP "+fmt(farm.available_fp);
}
window.addEventListener("pagehide",()=>{if(poll)clearInterval(poll);if(clock)clearInterval(clock);});
boot().catch(error=>{
 console.error("YarnHub My Farm:",error);
 $("#farm-status").textContent=error.message||"Could not load your farm.";
 setMessage(error.message||"Please refresh and try again.",true);
});
