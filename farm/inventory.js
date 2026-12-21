import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s);
const names={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const icons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
let items=[],timer=null,anchor=performance.now();
const fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
function left(item){return Math.max(0,Math.ceil(Number(item.seconds_until_sale||0)-(performance.now()-anchor)/1000));}
function duration(s){const h=Math.floor(s/3600),m=Math.floor((s%3600)/60),sec=s%60;return h+"h "+m+"m "+sec+"s";}
function card(item){
 const el=document.createElement("article");el.className="farm-tend-action";
 const title=document.createElement("strong");title.textContent=(icons[item.crop_key]||"🌱")+" "+(names[item.crop_key]||"Crop");
 const detail=document.createElement("span");detail.textContent="Reward: "+fmt(item.reward_fp)+" FP";
 const status=document.createElement("small");status.dataset.timer=item.id;
 const button=document.createElement("button");button.type="button";button.className="farm-button";button.dataset.sell=item.id;
 button.addEventListener("click",()=>sell(item.id,button));el.append(title,detail,status,button);return el;
}
function paint(){
 const box=$("#inventory-list");box.replaceChildren();
 if(!items.length){const p=document.createElement("p");p.className="farm-muted";p.textContent="No harvested crops yet. Harvest a fully grown crop and it will appear here.";box.append(p);return;}
 for(const item of items){const el=card(item),status=el.querySelector("small"),button=el.querySelector("button");
  if(item.sold_at){status.textContent="Sold on "+new Date(item.sold_at).toLocaleString();button.textContent="Sold";button.disabled=true;}
  else{const s=left(item);status.textContent=s>0?"Available to sell in "+duration(s):"Ready to sell";button.textContent=s>0?"Waiting for timer":"Sell crop";button.disabled=s>0;}
  box.append(el);
 }
}
async function load(){
 $("#inventory-message").textContent="Loading your inventory…";
 const {data,error}=await supabase.rpc("yarnhub_get_harvest_inventory");if(error)throw error;
 items=data?.items||[];anchor=performance.now();paint();
 $("#inventory-message").textContent=items.filter(x=>!x.sold_at).length+" unsold harvest(s) · each timer runs independently.";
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
 await load();timer=setInterval(()=>{for(const item of items)if(!item.sold_at){const s=left(item),el=document.querySelector('[data-timer="'+item.id+'"]'),b=document.querySelector('[data-sell="'+item.id+'"]');if(el)el.textContent=s>0?"Available to sell in "+duration(s):"Ready to sell";if(b){b.disabled=s>0;b.textContent=s>0?"Waiting for timer":"Sell crop";}}},1000);
}
window.addEventListener("pagehide",()=>{if(timer)clearInterval(timer);});
boot().catch(e=>{$("#inventory-message").textContent=e.message||"Could not load your farm inventory.";});
