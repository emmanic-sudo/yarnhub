import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s),fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
const cropNames={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const cropIcons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
const costs={chili:100,beet:250,pumpkin:400,pineapple:600,apple:900,orange:1300,grapes:1800,strawberry:2400,watermelon:3000};
let userId=null,farm=null,target=null,readyCrops=[];
function say(message,error=false){const el=$("#telegram-message");el.textContent=message;el.classList.toggle("farm-error",error);}
function previousTarget(){try{return sessionStorage.getItem("yarnhub_last_telegram_target")||null}catch{return null}}
function rememberTarget(id){try{sessionStorage.setItem("yarnhub_last_telegram_target",id)}catch{}}
async function chooseTarget(){
 const box=$("#telegram-recipient"),change=$("#change-recipient");change.disabled=true;box.innerHTML='<p class="farm-muted">Finding a community member…</p>';target=null;$("#telegram-send-button").disabled=true;
 try{
  const excluded=previousTarget();
  let {data,error}=await supabase.rpc("yarnhub_get_farm_telegram_target",{p_exclude_user_id:excluded});
  if(error)throw error;
  let person=Array.isArray(data)?data[0]:data;
  if(!person&&excluded){({data,error}=await supabase.rpc("yarnhub_get_farm_telegram_target",{p_exclude_user_id:null}));if(error)throw error;person=Array.isArray(data)?data[0]:data;}
  if(!person){box.innerHTML='<p class="farm-muted">No other registered members are available yet.</p>';return;}
  target=person;rememberTarget(person.id);
  const avatar=document.createElement("div");avatar.className="farm-recipient-avatar";
  if(person.avatar_url){const img=document.createElement("img");img.src=person.avatar_url;img.alt="";img.referrerPolicy="no-referrer";img.onerror=()=>{avatar.textContent="👤"};avatar.append(img)}else avatar.textContent="👤";
  const info=document.createElement("div");info.className="farm-recipient-info";
  const name=document.createElement("strong");name.textContent=person.display_name||person.username||"YarnHub Member";
  const username=document.createElement("span");username.textContent=person.username?"@"+person.username:"Community member";
  const member=document.createElement("small");member.textContent=person.member_number?"Member ID: "+person.member_number:"YarnHub member";
  info.append(name,username,member);box.replaceChildren(avatar,info);
  syncButton();
 }catch(e){box.textContent="Could not load a recipient. Please try again.";say(e.message||"Could not select a recipient.",true)}
 finally{change.disabled=false}
}
function syncButton(){const crop=$("#telegram-plot").value,selected=readyCrops.find(p=>p.id===crop),cost=selected?Number(costs[selected.crop_key]||0):0;$("#telegram-cost").textContent=selected?fmt(cost)+" FP":"—";$("#telegram-crop").textContent=selected?(cropNames[selected.crop_key]||selected.crop_key):"—";$("#telegram-send-button").disabled=!(target&&selected&&farm&&Number(farm.available_fp)>=cost)}
async function loadCrops(){
 const {data,error}=await supabase.from("yarnhub_farms").select("id,available_fp").eq("user_id",userId).maybeSingle();if(error)throw error;farm=data;
 $("#telegram-fp").textContent=farm?fmt(farm.available_fp):"No farm";
 const select=$("#telegram-plot");select.replaceChildren();const first=document.createElement("option");first.value="";first.textContent="Select a fully grown crop";select.append(first);
 if(!farm){$("#telegram-send-hint").textContent="Create your farm before sending a Telegram.";return}
 const {data:plots,error:pe}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,crop_key,planted_at,ready_at,plot_status").eq("farm_id",farm.id).not("crop_key","is",null).lte("ready_at",new Date().toISOString()).order("plot_number");if(pe)throw pe;
 const {data:sent,error:se}=await supabase.from("yarnhub_farm_telegrams").select("plot_id,crop_planted_at").eq("sender_user_id",userId);if(se)throw se;
 const used=new Set((sent||[]).map(t=>t.plot_id+"|"+t.crop_planted_at));
 readyCrops=(plots||[]).filter(p=>["planted","growing","mature"].includes(p.plot_status)&&!used.has(p.id+"|"+p.planted_at));
 readyCrops.forEach(p=>{const o=document.createElement("option");o.value=p.id;o.textContent=(cropIcons[p.crop_key]||"🌱")+" "+(cropNames[p.crop_key]||p.crop_key)+" · Plot "+p.plot_number+" · "+fmt(costs[p.crop_key])+" FP";select.append(o)});
 if(!readyCrops.length)$("#telegram-send-hint").textContent="No eligible crops found. A crop must be fully grown and each crop cycle can send only one Telegram.";
 select.addEventListener("change",syncButton);syncButton();
}
async function sendTelegram(event){
 event.preventDefault();const plotId=$("#telegram-plot").value,selected=readyCrops.find(p=>p.id===plotId),button=$("#telegram-send-button");
 if(!target||!selected){say("Choose a recipient and a fully grown crop first.",true);return}
 const cost=Number(costs[selected.crop_key]||0);if(Number(farm?.available_fp||0)<cost){say("You need "+fmt(cost)+" FP to send this Telegram.",true);return}
 button.disabled=true;button.textContent="Sending Telegram…";say("");
 try{
  const recipientName=target.display_name||target.username||"your selected member";
  const {data,error}=await supabase.rpc("yarnhub_send_farm_telegram_to",{p_plot_id:plotId,p_recipient_id:target.id});if(error)throw error;
  const result=Array.isArray(data)?data[0]:data;
  say("Telegram sent to "+(result?.recipient_display_name||recipientName)+" successfully. "+fmt(result?.fp_cost||cost)+" FP reserved. They have 24 hours to respond.");
  await loadCrops();await chooseTarget();
 }catch(e){say(e.message||"Could not send your Telegram. Please try again.",true);syncButton()}
 finally{button.textContent="Send Telegram"}
}
async function init(){
 const {data:{session},error}=await supabase.auth.getSession();if(error)throw error;if(!session){location.replace("../index.html");return}userId=session.user.id;
 const {error:expireError}=await supabase.rpc("yarnhub_expire_farm_telegrams");if(expireError)throw expireError;
 await Promise.all([loadCrops(),chooseTarget()]);
}
$("#telegram-send-form").addEventListener("submit",sendTelegram);
$("#change-recipient").addEventListener("click",chooseTarget);
init().catch(e=>{say(e.message||"Could not load the Send Telegram page.",true);console.error("Send Farm Telegram:",e)});
