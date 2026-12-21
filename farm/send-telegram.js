import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s),fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
const cropNames={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const cropIcons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
let userId=null,farm=null,readyCrops=[],catalog=new Map(),candidate=null,picking=false;
function say(message,error=false){const el=$("#telegram-message");el.textContent=message;el.classList.toggle("farm-error",error);}
function fee(crop){return Math.ceil(Number(catalog.get(crop)?.harvest_reward_fp||0)*0.30);}
function syncButton(){const p=readyCrops.find(x=>x.id===$("#telegram-plot").value),cost=p?fee(p.crop_key):0;$("#telegram-cost").textContent=p?fmt(cost)+" FP":"—";$("#telegram-crop").textContent=p?(cropNames[p.crop_key]||p.crop_key):"—";$("#telegram-send-button").disabled=!(candidate&&p&&farm&&Number(farm.available_fp)>=cost);}
function renderCandidate(member){
 candidate=member||null;const host=$("#telegram-recipient");host.replaceChildren();
 if(!member){const note=document.createElement("p");note.className="farm-muted";note.textContent="No member is available right now. Try reloading.";host.append(note);syncButton();return;}
 const row=document.createElement("div");row.className="telegram-member";
 if(member.avatar_url){const img=document.createElement("img");img.className="telegram-avatar";img.src=member.avatar_url;img.alt="";row.append(img);}
 else{const avatar=document.createElement("div");avatar.className="telegram-avatar telegram-avatar-fallback";avatar.textContent="👤";row.append(avatar);}
 const details=document.createElement("div"),link=document.createElement("a");link.className="telegram-member-name";link.href="../profile.html?username="+encodeURIComponent(member.username);link.textContent=member.display_name||member.username;link.target="_blank";link.rel="noopener";
 const handle=document.createElement("span");handle.className="telegram-member-handle";handle.textContent="@"+member.username;
 const presence=document.createElement("span");presence.className="telegram-presence"+(member.is_online?" online":"");const dot=document.createElement("i");dot.setAttribute("aria-hidden","true");presence.append(dot,document.createTextNode(member.is_online?"Online now":"Offline"));
 details.append(link,handle,presence);row.append(details);host.append(row);
 const actions=document.createElement("div");actions.className="telegram-recipient-actions";
 const reload=document.createElement("button");reload.type="button";reload.className="farm-button secondary";reload.textContent="↻ Reload another member";reload.disabled=picking;reload.addEventListener("click",pickCandidate);
 const profile=document.createElement("a");profile.className="farm-button secondary";profile.href="../profile.html?username="+encodeURIComponent(member.username);profile.textContent="View profile";profile.target="_blank";profile.rel="noopener";
 actions.append(reload,profile);host.append(actions);
 const note=document.createElement("p");note.className="telegram-recipient-note";note.textContent="Online status is informational only. Offline members can receive Telegrams too.";host.append(note);syncButton();
}
async function pickCandidate(){
 if(picking)return;picking=true;const host=$("#telegram-recipient");host.querySelectorAll("button").forEach(b=>b.disabled=true);$("#telegram-recipient-message").textContent="Selecting another random member…";
 try{const {data,error}=await supabase.rpc("yarnhub_pick_farm_telegram_member");if(error)throw error;const member=Array.isArray(data)?data[0]:data;if(!member)throw new Error("No other YarnHub member is available.");renderCandidate(member);$("#telegram-recipient-message").textContent="A new random member has been selected.";}
 catch(e){$("#telegram-recipient-message").textContent=e.message||"Could not select a member.";renderCandidate(null);}
 finally{picking=false;host.querySelectorAll("button").forEach(b=>b.disabled=false);syncButton();}
}
async function loadFarm(){
 const {data,error}=await supabase.from("yarnhub_farms").select("id,available_fp").eq("user_id",userId).maybeSingle();if(error)throw error;farm=data;
 $("#telegram-fp").textContent=farm?fmt(farm.available_fp):"No farm";
 const {data:items,error:ce}=await supabase.from("yarnhub_farm_crop_catalog").select("crop_key,crop_name,harvest_reward_fp").eq("active",true);if(ce)throw ce;
 catalog=new Map((items||[]).map(x=>[x.crop_key,x]));
 const select=$("#telegram-plot");select.replaceChildren();const first=document.createElement("option");first.value="";first.textContent="Select a fully grown crop";select.append(first);
 if(!farm){$("#telegram-send-hint").textContent="Create your farm before sending a Telegram.";return;}
 const {data:plots,error:pe}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,crop_key,planted_at,ready_at,plot_status").eq("farm_id",farm.id).not("crop_key","is",null).lte("ready_at",new Date().toISOString()).in("plot_status",["planted","growing","mature"]).order("plot_number");if(pe)throw pe;
 const {data:sent,error:se}=await supabase.from("yarnhub_farm_telegrams").select("plot_id,crop_planted_at,status").eq("sender_user_id",userId);if(se)throw se;
 // Cancelled Telegrams must not block a fresh attempt for the same crop cycle.
 const used=new Set((sent||[]).filter(t=>t.status!=="cancelled").map(t=>t.plot_id+"|"+t.crop_planted_at));
 readyCrops=(plots||[]).filter(p=>!used.has(p.id+"|"+p.planted_at));
 readyCrops.forEach(p=>{const o=document.createElement("option");o.value=p.id;o.textContent=(cropIcons[p.crop_key]||"🌱")+" "+(cropNames[p.crop_key]||p.crop_key)+" · Plot "+p.plot_number+" · 30% fee: "+fmt(fee(p.crop_key))+" FP";select.append(o)});
 const requestedPlot=new URLSearchParams(location.search).get("plot");if(requestedPlot&&readyCrops.some(p=>p.id===requestedPlot))select.value=requestedPlot;
 if(!readyCrops.length)$("#telegram-send-hint").textContent="No eligible crops. A crop must reach 100% growth, and each crop cycle can send only one Telegram.";
 select.addEventListener("change",syncButton);syncButton();
}
async function sendTelegram(e){
 e.preventDefault();const p=readyCrops.find(x=>x.id===$("#telegram-plot").value),button=$("#telegram-send-button");if(!p){say("Choose a fully grown crop first.",true);return;}if(!candidate){say("Reload and select a random member first.",true);return;}
 const cost=fee(p.crop_key);if(Number(farm?.available_fp||0)<cost){say("You need "+fmt(cost)+" FP to send this Telegram.",true);return;}
 button.disabled=true;button.textContent="Sending…";say("");
 try{const {data,error}=await supabase.rpc("yarnhub_send_farm_telegram",{p_plot_id:p.id});if(error)throw error;const r=Array.isArray(data)?data[0]:data;
 say("Telegram sent to "+(r?.recipient_display_name||candidate.display_name||candidate.username)+". "+fmt(r?.fp_cost||cost)+" FP deducted. They have 24 hours to accept or decline. Your crop stays in your farm; acceptance credits the recipient immediately and reduces your remaining harvest wait by 50%.");
 $("#telegram-recipient-message").textContent="This recipient has been sent your Telegram.";
 candidate=null;$("#telegram-recipient").replaceChildren();const done=document.createElement("p");done.className="farm-muted";done.textContent="Telegram sent. Reload to select another random member.";$("#telegram-recipient").append(done);
 await loadFarm();
 }catch(err){say(err.message||"Could not send your Telegram.",true);await loadFarm().catch(()=>{});}
 finally{button.textContent="Send Telegram to this member";syncButton();}
}
async function init(){const {data:{session},error}=await supabase.auth.getSession();if(error)throw error;if(!session){location.replace("../index.html");return;}userId=session.user.id;await Promise.all([loadFarm(),pickCandidate()]);}
$("#telegram-send-form").addEventListener("submit",sendTelegram);
init().catch(e=>say(e.message||"Could not load the Send Telegram page.",true));
