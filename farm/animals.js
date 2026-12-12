import { supabase } from "../yarnhub-client.js?v=20261212-farm";
const $=s=>document.querySelector(s),fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
let state=null,clock=null,busy=false;
const escText=(el,v)=>{el.textContent=v??"";};
function msg(t,error=false){const e=$("#animal-message");escText(e,t);e.classList.toggle("farm-error",error);}
function timeLeft(date){return Math.max(0,Math.ceil((new Date(date).getTime()-Date.now())/1000));}
function clockText(s){const h=Math.floor(s/3600),m=Math.floor(s%3600/60),sec=s%60;return h+"h "+String(m).padStart(2,"0")+"m "+String(sec).padStart(2,"0")+"s";}
async function load(){const {data,error}=await supabase.rpc("yarnhub_get_my_animal_farm");if(error)throw error;state=data;render();}
function render(){
 const farm=state.farm;$("#animal-level").textContent=farm?fmt(farm.level):"—";$("#animal-fp").textContent=farm?fmt(farm.available_fp):"—";
 const owned=state.animal,box=$("#owned-animal");box.replaceChildren();
 if(!farm){box.textContent="Create your farm first.";$("#animal-subtitle").textContent="Your farm is needed before buying an animal.";return;}
 if(!owned){const p=document.createElement("p");p.className="farm-muted";p.textContent="You do not own an animal yet. Choose one from the shop below.";box.append(p);}
 else{
  const top=document.createElement("div");top.className="animal-owned-head";
  const icon=document.createElement("div");icon.className="animal-big-icon";icon.textContent=owned.icon;
  const title=document.createElement("div");const name=document.createElement("strong");name.textContent="My "+owned.animal_name;const product=document.createElement("small");product.textContent="Produces: "+owned.product_name;title.append(name,product);top.append(icon,title);box.append(top);
  const progress=document.createElement("div");progress.className="animal-progress-card";
  const stage=document.createElement("strong");stage.textContent=owned.product_ready?"Product ready to collect":owned.production_stage===1?"Production stage 1 of 2 · 50% after care":"Production stage 2 of 2 · 50% remaining";
  const track=document.createElement("div");track.className="farm-growth-track";const fill=document.createElement("div");fill.className="farm-growth-fill";fill.style.width=owned.product_ready?"100%":owned.production_stage===2?"50%":"0%";track.append(fill);
  const hint=document.createElement("small");hint.textContent=owned.product_ready?"Your product is ready. Collect it to start the next circle.":owned.production_stage===1?"When the 12-hour countdown ends, give food, water and medicine to complete 50%.": "Second care stage opens in "+clockText(timeLeft(owned.stage_available_at))+".";
  progress.append(stage,track,hint);box.append(progress);
  if(!owned.product_ready){
   const actions=document.createElement("div");actions.className="animal-care-grid";
   for(const [key,label,iconName] of [["food","Give Food","🥬"],["water","Give Water","💧"],["medicine","Give Medicine","💊"]]){
    const done=owned[key+"_given"],locked=timeLeft(owned.stage_available_at)>0;
    const b=document.createElement("button");b.className="farm-button animal-care-button";b.type="button";b.disabled=done||locked||busy;b.textContent=done?"✓ "+label+" done":iconName+" "+label;b.addEventListener("click",()=>care(key));actions.append(b);
   }
   box.append(actions);
   const status=document.createElement("p");status.className="farm-muted";status.textContent="All three care actions are required in each stage. Each stage opens after 12 hours. Complete all three care actions in stage 1 for 50%, then repeat after another 12 hours to reach 100%.";box.append(status);
  }else{
   const b=document.createElement("button");b.className="farm-button";b.type="button";b.textContent="Collect "+owned.product_name;b.disabled=busy;b.addEventListener("click",collect);box.append(b);
  }
  const sell=document.createElement("button");sell.className="farm-button farm-button-secondary animal-sell";sell.type="button";sell.textContent="Sell Animal · Earn 5,000 FP";sell.disabled=busy;sell.addEventListener("click",sellAnimal);box.append(sell);
 }
 const catalog=$("#animal-catalog");catalog.replaceChildren();
 for(const a of state.catalog||[]){
  const card=document.createElement("article");card.className="animal-shop-card";
  const art=document.createElement("div");art.className="animal-big-icon";art.textContent=a.icon;
  const details=document.createElement("div");details.className="animal-shop-details";
  const name=document.createElement("strong");name.textContent=a.animal_name;
  const unlock=document.createElement("small");unlock.textContent="Unlock at Farm Level "+fmt(a.unlock_level);
  const cost=document.createElement("b");cost.textContent=fmt(a.price_fp)+" FP";
  const reward=document.createElement("small");reward.textContent=a.product_name+" · "+a.product_gold_coins+" Gold Coins each";
  details.append(name,unlock,cost,reward);
  const b=document.createElement("button");b.className="farm-button";b.type="button";
  const unlocked=Number(farm?.level||0)>=Number(a.unlock_level),has=Boolean(owned);
  b.textContent=has?"One animal limit":!unlocked?"Level "+fmt(a.unlock_level)+" required":"Buy animal";
  b.disabled=busy||!unlocked||has||Number(farm?.available_fp||0)<Number(a.price_fp);
  if(!has&&unlocked)b.addEventListener("click",()=>buy(a.animal_key,a.animal_name));
  if(!unlocked)b.title="Reach Farm Level "+a.unlock_level+" to unlock.";
  card.append(art,details,b);catalog.append(card);
 }
}
async function act(name,args){if(busy)return;busy=true;render();try{const {data,error}=await supabase.rpc(name,args||{});if(error)throw error;msg(data?.message||"Done.");await load();}catch(e){msg(e.message||"Action failed.",true);await load().catch(()=>{});}finally{busy=false;render();}}
function care(action){act("yarnhub_care_for_animal",{p_action:action});}
function collect(){act("yarnhub_collect_animal_product");}
function buy(key,name){if(!confirm("Buy "+name+"? This will use Farm Points and you can own only one animal."))return;act("yarnhub_buy_farm_animal",{p_animal_key:key});}
function sellAnimal(){if(!confirm("Sell your animal for 5,000 FP? Your stored products will remain in your inventory."))return;act("yarnhub_sell_farm_animal");}
async function boot(){const {data:{session},error}=await supabase.auth.getSession();if(error)throw error;if(!session){location.replace("../index.html");return;}await load();clock=setInterval(()=>{if(state?.animal&&!state.animal.product_ready&&state.animal.production_stage===2)render();},1000);}
window.addEventListener("pagehide",()=>clearInterval(clock));boot().catch(e=>msg(e.message||"Could not load Animal Farm.",true));