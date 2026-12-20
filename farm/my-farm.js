import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s),fmt=v=>new Intl.NumberFormat("en-NG").format(Number(v||0));
const names={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const icons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
const labels={water:"Water",fertilizer:"Fertilizer",boost:"Boost"};
let plotStates=new Map(),poll=null,clock=null,refreshing=false;
function secondsLeft(a){return Math.max(0,Math.ceil((Number(a._secondsLeft||0)-(performance.now()-Number(a._anchor||performance.now()))/1000)));}
function durationText(s){const m=Math.floor(s/60),r=s%60;return m+"m "+String(r).padStart(2,"0")+"s";}
function paintTimers(){
 for(const [id,state] of plotStates){
  const box=document.querySelector('[data-countdowns="'+id+'"]');if(!box)continue;
  box.replaceChildren();
  const actions=state.actions||[];
  if(!actions.length){const empty=document.createElement("small");empty.className="farm-plot-time";empty.textContent="No active countdown";box.append(empty);continue;}
  for(const a of actions){const line=document.createElement("small");line.className="farm-plot-time";const left=secondsLeft(a);line.textContent=(labels[a.action_type]||a.action_type)+": "+(left?durationText(left)+" remaining":"Finishing…");box.append(line);}
 }
}
async function refreshPlotStates(plots){
 if(refreshing)return;refreshing=true;
 try{
  const results=await Promise.allSettled(plots.map(async p=>{
   const {data,error}=await supabase.rpc("yarnhub_get_plot_growth",{p_plot_id:p.id});
   if(error)throw error;
   const anchor=performance.now();for(const a of data.actions||[]){a._anchor=anchor;a._secondsLeft=Number(a.seconds_left||0);}
   plotStates.set(p.id,data);
   const card=document.querySelector('[data-plot-card="'+p.id+'"]');
   if(card){const progress=card.querySelector("[data-growth]");if(progress)progress.textContent=Number(data.growth_progress||0)+"% growth";}
  }));
  paintTimers();
  const failed=results.find(result=>result.status==="rejected");
  if(failed)throw failed.reason;
 }finally{refreshing=false;}
}
async function boot(){
 const {data:{session},error:se}=await supabase.auth.getSession();if(se)throw se;if(!session){location.replace("../index.html");return;}
 const {data:farm,error}=await supabase.from("yarnhub_farms").select("id,farm_name,level,available_fp,lifetime_fp").maybeSingle();if(error)throw error;
 if(!farm){$("#farm-status").textContent="You haven't created your farm yet.";$("#farm-plots").innerHTML='<p class="farm-muted">Create your farm first.</p><a class="farm-button" href="index.html">Create my farm</a>';return;}
 $("#my-farm-name").textContent=farm.farm_name;$("#my-farm-subtitle").textContent="Level "+fmt(farm.level)+" · "+fmt(farm.available_fp)+" Farm Points";
 const {data:plots,error:pe}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,plot_status,crop_key,planted_at,growth_progress,growth_completed_at").eq("farm_id",farm.id).order("plot_number");if(pe)throw pe;
 const grid=$("#farm-plots");grid.replaceChildren();
 for(const p of plots||[]){
  const c=document.createElement("article");c.className="farm-plot";c.dataset.plotCard=p.id;
  const i=document.createElement("div");i.className="farm-plot-icon";i.textContent=p.crop_key?(icons[p.crop_key]||"🌱"):"🌱";
  const t=document.createElement("strong");t.textContent="Plot "+p.plot_number;
  const st=document.createElement("span");st.textContent=p.crop_key?(names[p.crop_key]||p.crop_key):"Empty land";c.append(i,t,st);
  if(p.plot_status==="empty"){const a=document.createElement("a");a.className="farm-plot-action";a.href="crop-selection.html";a.textContent="Choose a free crop";c.append(a);}
  else if(p.crop_key){
   const progress=document.createElement("small");progress.className="farm-plot-time";progress.dataset.growth="";progress.textContent=Number(p.growth_progress||0)+"% growth";c.append(progress);
   const countdowns=document.createElement("div");countdowns.className="farm-plot-countdowns";countdowns.dataset.countdowns=p.id;c.append(countdowns);
   const a=document.createElement("a");a.className="farm-plot-action";a.href="plot-details.html?plot="+encodeURIComponent(p.id);a.textContent="Open plantation";c.append(a);
  }
  grid.append(c);
 }
 $("#farm-status").textContent="Farm Level "+fmt(farm.level)+" · Available FP "+fmt(farm.available_fp)+" · Lifetime FP "+fmt(farm.lifetime_fp);
 $("#my-farm-message").textContent="Planting is free. Water, fertilizer and boost actions grow your crops while you are offline.";
 await refreshPlotStates((plots||[]).filter(p=>p.crop_key));
 poll=setInterval(()=>refreshPlotStates((plots||[]).filter(p=>p.crop_key)).catch(e=>{$("#farm-status").textContent=e.message||"Could not refresh plot timers.";console.error("Farm timer refresh:",e);}),15000);
 clock=setInterval(paintTimers,1000);
}
window.addEventListener("pagehide",()=>{if(poll)clearInterval(poll);if(clock)clearInterval(clock);});
boot().catch(e=>{$("#farm-status").textContent=e.message||"Could not load your farm. Please refresh.";console.error("My Farm:",e);});
