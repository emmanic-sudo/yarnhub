import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s);
const names={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const boostPrices={chili:{quick:100,super:300,instant:500},beet:{quick:100,super:300,instant:500},pumpkin:{quick:200,super:600,instant:1000},pineapple:{quick:200,super:600,instant:1000},apple:{quick:300,super:900,instant:1500},orange:{quick:300,super:900,instant:1500},grapes:{quick:400,super:1200,instant:2000},strawberry:{quick:400,super:1200,instant:2000},watermelon:{quick:500,super:1500,instant:2500}};
const icons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
let items=[],timer=null,anchor=performance.now();
const fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
function left(item){return Math.max(0,Math.ceil(Number(item.seconds_until_sale||0)-(performance.now()-anchor)/1000));}
function duration(s){const h=Math.floor(s/3600),m=Math.floor((s%3600)/60),sec=s%60;return h+"h "+m+"m "+sec+"s";}
function requestKey(){if(crypto.randomUUID)return crypto.randomUUID();const a=new Uint8Array(16);crypto.getRandomValues(a);a[6]=(a[6]&15)|64;a[8]=(a[8]&63)|128;const h=[...a].map(x=>x.toString(16).padStart(2,"0")).join("");return h.slice(0,8)+"-"+h.slice(8,12)+"-"+h.slice(12,16)+"-"+h.slice(16,20)+"-"+h.slice(20);}
function card(item){
 const el=document.createElement("article");el.className="farm-tend-action";
 const title=document.createElement("strong");title.textContent=(icons[item.crop_key]||"🌱")+" "+(names[item.crop_key]||"Crop");
 const detail=document.createElement("span");detail.textContent="Reward: "+fmt(item.reward_fp)+" FP";
 const status=document.createElement("small");status.dataset.timer=item.id;
 const button=document.createElement("button");button.type="button";button.className="farm-button";button.dataset.sell=item.id;
 button.addEventListener("click",()=>sell(item.id,button));el.append(title,detail,status,button);
 const boosts=document.createElement("div");boosts.className="farm-countdown-list";const prices=boostPrices[item.crop_key]||{};
 for(const type of ["quick","super","instant"]){const b=document.createElement("button");b.type="button";b.className="farm-button farm-button-secondary";b.textContent=type[0].toUpperCase()+type.slice(1)+" · "+fmt(prices[type]||0)+" FP";b.dataset.boost=type;b.addEventListener("click",()=>accelerateSale(item.id,type,b));boosts.append(b);}
 el.append(boosts);return el;
}
function paint(){
 const box=$("#inventory-list");box.replaceChildren();
 if(!items.length){const p=document.createElement("p");p.className="farm-muted";p.textContent="No harvested crops yet. Harvest a fully grown crop and it will appear here.";box.append(p);return;}
 for(const item of items){const el=card(item),status=el.querySelector("small"),button=el.querySelector("button");
  if(item.sold_at){status.textContent="Sold on "+new Date(item.sold_at).toLocaleString();button.textContent="Sold";button.disabled=true;el.querySelectorAll("[data-boost]").forEach(b=>b.disabled=true);}
  else{const s=left(item);status.textContent=s>0?"Available to sell in "+duration(s):"Ready to sell";button.textContent=s>0?"Waiting for timer":"Sell crop";button.disabled=s>0;el.querySelectorAll("[data-boost]").forEach(b=>b.disabled=s<=0);}
  box.append(el);
 }
}
async function load(){
 $("#inventory-message").textContent="Loading your inventory…";
 const {data,error}=await supabase.rpc("yarnhub_get_harvest_inventory");if(error)throw error;
 items=data?.items||[];anchor=performance.now();paint();
 $("#inventory-message").textContent=items.filter(x=>!x.sold_at).length+" unsold harvest(s) · each timer runs independently.";
}
async function accelerateSale(id,type,button){
 button.disabled=true;$("#inventory-message").textContent="Applying "+type+" sale accelerator…";
 const {data,error}=await supabase.rpc("yarnhub_apply_sale_boost",{p_inventory_id:id,p_boost_type:type,p_idempotency_key:requestKey()});
 if(error){$("#inventory-message").textContent=error.message||"Could not accelerate this selling timer.";await load().catch(()=>{});return;}
 $("#inventory-message").textContent=type.toUpperCase()+" sale accelerator used: "+fmt(data.fp_cost)+" FP spent; "+duration(data.seconds_removed)+" removed. Remaining FP: "+fmt(data.available_fp)+".";
 await load();
}
async function sell(id,button){
 button.disabled=true;$("#inventory-message").textContent="Completing sale…";
 const {data,error}=await supabase.rpc("yarnhub_sell_harvested_crop",{p_inventory_id:id});
 if(error){$("#inventory-message").textContent=error.message||"Could not sell this crop.";await load().catch(()=>{});return;}
 $("#inventory-message").textContent="Sale complete: +"+fmt(data.farm_points_awarded)+" FP. Available FP: "+fmt(data.available_fp)+".";
 await load();
}
async function boot(){
 const {data:{session},error}=await supabase.auth.getSession();if(error)throw error;if(!session){location.replace("../index.html");return;}
 $("#inventory-refresh").addEventListener("click",()=>load().catch(e=>$("#inventory-message").textContent=e.message));
 await load();timer=setInterval(()=>{for(const item of items)if(!item.sold_at){const s=left(item),el=document.querySelector('[data-timer="'+item.id+'"]'),b=document.querySelector('[data-sell="'+item.id+'"]');if(el)el.textContent=s>0?"Available to sell in "+duration(s):"Ready to sell";if(b){b.disabled=s>0;b.textContent=s>0?"Waiting for timer":"Sell crop";}const card=b?.closest("article");if(card)card.querySelectorAll("[data-boost]").forEach(x=>x.disabled=s<=0);}},1000);
}
window.addEventListener("pagehide",()=>{if(timer)clearInterval(timer);});
boot().catch(e=>{$("#inventory-message").textContent=e.message||"Could not load your farm inventory.";});
