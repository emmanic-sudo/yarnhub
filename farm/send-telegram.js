import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s),fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
const cropNames={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const cropIcons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
let userId=null,farm=null,readyCrops=[],catalog=new Map();
function say(message,error=false){const el=$("#telegram-message");el.textContent=message;el.classList.toggle("farm-error",error);}
function fee(crop){return Math.ceil(Number(catalog.get(crop)?.harvest_reward_fp||0)*0.30);}
function syncButton(){const p=readyCrops.find(x=>x.id===$("#telegram-plot").value),cost=p?fee(p.crop_key):0;$("#telegram-cost").textContent=p?fmt(cost)+" FP":"—";$("#telegram-crop").textContent=p?(cropNames[p.crop_key]||p.crop_key):"—";$("#telegram-send-button").disabled=!(p&&farm&&Number(farm.available_fp)>=cost);}
async function load(){
 const {data,error}=await supabase.from("yarnhub_farms").select("id,available_fp").eq("user_id",userId).maybeSingle();if(error)throw error;farm=data;
 $("#telegram-fp").textContent=farm?fmt(farm.available_fp):"No farm";
 const {data:items,error:ce}=await supabase.from("yarnhub_farm_crop_catalog").select("crop_key,crop_name,harvest_reward_fp").eq("active",true);if(ce)throw ce;
 catalog=new Map((items||[]).map(x=>[x.crop_key,x]));
 const select=$("#telegram-plot");select.replaceChildren();const first=document.createElement("option");first.value="";first.textContent="Select a fully grown crop";select.append(first);
 if(!farm){$("#telegram-send-hint").textContent="Create your farm before sending a Telegram.";return;}
 const {data:plots,error:pe}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,crop_key,planted_at,ready_at,plot_status").eq("farm_id",farm.id).not("crop_key","is",null).lte("ready_at",new Date().toISOString()).in("plot_status",["planted","growing","mature"]).order("plot_number");if(pe)throw pe;
 const {data:sent,error:se}=await supabase.from("yarnhub_farm_telegrams").select("plot_id,crop_planted_at").eq("sender_user_id",userId);if(se)throw se;
 const used=new Set((sent||[]).map(t=>t.plot_id+"|"+t.crop_planted_at));
 readyCrops=(plots||[]).filter(p=>!used.has(p.id+"|"+p.planted_at));
 readyCrops.forEach(p=>{const c=catalog.get(p.crop_key),o=document.createElement("option");o.value=p.id;o.textContent=(cropIcons[p.crop_key]||"🌱")+" "+(cropNames[p.crop_key]||p.crop_key)+" · Plot "+p.plot_number+" · 30% fee: "+fmt(fee(p.crop_key))+" FP";select.append(o)});
 if(!readyCrops.length)$("#telegram-send-hint").textContent="No eligible crops. A crop must reach 100% growth, and each crop cycle can send only one Telegram.";
 select.addEventListener("change",syncButton);syncButton();
}
async function sendTelegram(e){
 e.preventDefault();const p=readyCrops.find(x=>x.id===$("#telegram-plot").value),button=$("#telegram-send-button");if(!p){say("Choose a fully grown crop first.",true);return;}
 const cost=fee(p.crop_key);if(Number(farm?.available_fp||0)<cost){say("You need "+fmt(cost)+" FP to send this Telegram.",true);return;}
 button.disabled=true;button.textContent="Sending…";say("");
 try{
  const {data,error}=await supabase.rpc("yarnhub_send_farm_telegram",{p_plot_id:p.id});if(error)throw error;
  const r=Array.isArray(data)?data[0]:data;
  say("Telegram sent! YarnHub randomly selected "+(r?.recipient_display_name||"a member")+". "+fmt(r?.fp_cost||cost)+" FP (30% of crop value) deducted. They have 24 hours to accept or decline. Your crop stays in your farm; when they accept, they receive its full FP value immediately and your remaining harvest wait is reduced by 50%.");
  await load();
 }catch(err){say(err.message||"Could not send your Telegram.",true);await load().catch(()=>{});}
 finally{button.textContent="Send Telegram";syncButton();}
}
async function init(){const {data:{session},error}=await supabase.auth.getSession();if(error)throw error;if(!session){location.replace("../index.html");return;}userId=session.user.id;await load();}
$("#telegram-send-form").addEventListener("submit",sendTelegram);
init().catch(e=>say(e.message||"Could not load the Send Telegram page.",true));