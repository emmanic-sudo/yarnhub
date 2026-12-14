import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s),fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
const cropNames={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const cropIcons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
let state=null,busy=false,clock=null,refreshTimer=null;
function node(tag,cls,text){const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e;}
function dateText(v){return v?new Date(v).toLocaleString():"—";}
function secondsUntil(v){return v?Math.max(0,Math.ceil((new Date(v).getTime()-Date.now())/1000)):0;}
function duration(v){const h=Math.floor(v/3600),m=Math.floor(v%3600/60),s=v%60;return h+"h "+String(m).padStart(2,"0")+"m "+String(s).padStart(2,"0")+"s";}
function message(t,error=false){const el=$("#robbery-message");el.textContent=t||"";el.classList.toggle("farm-error",error);}
function render(){
 const cd=$("#robbery-cooldown");const left=secondsUntil(state?.next_robbery_at);
 cd.textContent=left>0?"Your next robbery attempt opens in "+duration(left)+".":"You are eligible to attempt one robbery.";
 const targets=$("#robbery-targets");targets.replaceChildren();
 const list=state?.targets||[];
 if(!list.length){targets.append(node("p","farm-muted","No harvests are currently ready to rob. Check again later."));}
 for(const t of list){
  const card=node("article","farm-robbery-card");
  const art=node("div","farm-robbery-icon",cropIcons[t.crop_key]||"🌾");
  const details=node("div","farm-robbery-details");
  details.append(node("strong","",cropNames[t.crop_key]||t.crop_key),node("span","","Farm: "+t.farm_name),node("small","","Owner: "+t.owner_name),node("b","","Reward: "+fmt(t.reward_fp)+" FP"));
  const btn=node("button","farm-button","Rob harvest");btn.type="button";btn.disabled=busy||left>0;btn.addEventListener("click",()=>steal(t.plot_id,t.farm_name,t.crop_key));
  card.append(art,details,btn);targets.append(card);
 }
 const hist=$("#robbery-history");hist.replaceChildren();
 const history=(state?.history||[]).filter(h=>Date.now()-new Date(h.stolen_at).getTime()<=7*24*60*60*1000);
 if(!history.length){hist.append(node("p","farm-muted","No robbery activity yet."));return;}
 for(const h of history){
  const row=node("article","farm-robbery-history-card");
  const direction=h.direction==="outgoing"?"You stole from ":"Your farm was robbed by ";
  row.append(node("strong","",direction+h.other_member),node("span","",(cropNames[h.crop_key]||h.crop_key)+" · "+fmt(h.reward_fp)+" FP"),node("small","",h.farm_name+" · "+dateText(h.stolen_at)));
  hist.append(row);
 }
}
async function load(){const {data,error}=await supabase.rpc("yarnhub_get_robbery_targets");if(error)throw error;state=data;render();}
async function steal(plotId,farm,crop){if(busy)return;if(!confirm("Steal this "+(cropNames[crop]||crop)+" harvest from "+farm+"? The owner will lose this crop, and you will receive its FP reward."))return;busy=true;message("");render();try{const {data,error}=await supabase.rpc("yarnhub_steal_farm_harvest",{p_plot_id:plotId});if(error)throw error;message(data.message);await load();}catch(e){message(e.message||"Robbery failed.",true);await load().catch(()=>{});}finally{busy=false;render();}}
async function boot(){const {data:{session},error}=await supabase.auth.getSession();if(error)throw error;if(!session){location.replace("../index.html");return;}$("#robbery-refresh").addEventListener("click",()=>load().catch(e=>message(e.message,true)));await load();clock=setInterval(()=>{if(state)render();},1000);refreshTimer=setInterval(()=>{if(!document.hidden&&!busy)load().catch(e=>message(e.message,true));},30000);document.addEventListener("visibilitychange",()=>{if(document.visibilityState==="visible"&&!busy)load().catch(e=>message(e.message,true));});}
window.addEventListener("pagehide",()=>{clearInterval(clock);clearInterval(refreshTimer);});boot().catch(e=>message(e.message||"Could not load Farm Robbery.",true));