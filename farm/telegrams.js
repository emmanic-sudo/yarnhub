import { supabase } from "../yarnhub-client.js?v=20261212-farm";
const $=s=>document.querySelector(s),fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
const cropNames={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const telegramCosts={chili:100,beet:250,pumpkin:400,pineapple:600,apple:900,orange:1300,grapes:1800,strawberry:2400,watermelon:3000};
const statusNames={pending:"Awaiting response",accepted:"Accepted",rejected:"Rejected",expired:"Expired"};
function date(v){return new Date(v).toLocaleString();}
function say(text,error=false){const el=$("#telegram-message");el.textContent=text;el.classList.toggle("farm-error",error);}
function card(t,profile,isInbox){
 const who=profile?.display_name||profile?.username||"YarnHub member";
 const el=document.createElement("article");el.className="farm-telegram-card";
 const title=document.createElement("strong");title.textContent=(cropNames[t.crop_key]||t.crop_key)+" Telegram";
 const details=document.createElement("p");details.textContent=(isInbox?"From: ":"To: ")+who+" · "+fmt(t.fp_amount)+" FP";
 const status=document.createElement("span");status.className="farm-telegram-status";status.textContent=statusNames[t.status]||t.status;
 const deadline=document.createElement("small");deadline.textContent=t.status==="pending"?"Expires: "+date(t.expires_at):"Sent: "+date(t.created_at);
 el.append(title,details,status,deadline);
 if(isInbox&&t.status==="pending"){
  const actions=document.createElement("div");actions.className="farm-telegram-actions";
  for(const [label,accept] of [["Accept Telegram",true],["Reject",false]]){
   const b=document.createElement("button");b.className=accept?"farm-button":"farm-button farm-button-secondary";b.type="button";b.textContent=label;
   b.addEventListener("click",async()=>{b.disabled=true;try{const {data,error}=await supabase.rpc("yarnhub_respond_farm_telegram",{p_telegram_id:t.id,p_accept:accept});if(error)throw error;const result=Array.isArray(data)?data[0]:data;if(result?.result_status==="accepted")say("Accepted! "+fmt(result.fp_transferred)+" FP has been credited to your farm.");else if(result?.result_status==="rejected")say("Telegram rejected. The sender's reserved FP has been returned.");else say("This Telegram has expired.");await load();}catch(e){say(e.message||"Could not respond to this Telegram.",true);b.disabled=false;}});
   actions.append(b);
  }
  el.append(actions);
 }
 return el;
}
async function loadSendablePlots(userId){
 const select=$("#telegram-plot"),hint=$("#telegram-send-hint"),button=$("#telegram-send-button");
 select.replaceChildren();
 const empty=document.createElement("option");empty.value="";empty.textContent="Select a fully grown crop";select.append(empty);
 const {data:farm,error:fe}=await supabase.from("yarnhub_farms").select("id,available_fp").eq("user_id",userId).maybeSingle();
 if(fe)throw fe;
 if(!farm){hint.textContent="Create your farm before sending a Telegram.";button.disabled=true;return;}
 const {data:plots,error:pe}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,crop_key,planted_at,ready_at,plot_status").eq("farm_id",farm.id).not("crop_key","is",null).lte("ready_at",new Date().toISOString()).order("plot_number");
 if(pe)throw pe;
 const {data:sent,error:te}=await supabase.from("yarnhub_farm_telegrams").select("plot_id,crop_planted_at").eq("sender_user_id",userId);
 if(te)throw te;
 const alreadySent=new Set((sent||[]).map(t=>t.plot_id+"|"+t.crop_planted_at));
 const eligible=(plots||[]).filter(p=>["planted","growing","mature"].includes(p.plot_status)&&!alreadySent.has(p.id+"|"+p.planted_at));
 for(const p of eligible){const option=document.createElement("option");option.value=p.id;const cost=telegramCosts[p.crop_key];option.textContent=(cropNames[p.crop_key]||p.crop_key)+" · Plot "+p.plot_number+" · "+fmt(cost)+" FP";option.dataset.cost=String(cost||0);select.append(option);}
 if(!eligible.length){hint.textContent="No eligible crops yet. A crop must finish growing, and each crop cycle can send only one Telegram.";button.disabled=true;}
 else{hint.textContent="Available Farm Points: "+fmt(farm.available_fp)+". Telegram costs are shown beside each crop.";button.disabled=false;}
}
async function sendTelegram(event){
 event.preventDefault();const select=$("#telegram-plot"),button=$("#telegram-send-button"),plotId=select.value;
 if(!plotId){say("Choose a fully grown crop first.",true);return;}
 const option=select.selectedOptions[0],cost=Number(option?.dataset.cost||0);
 if(!confirm("Send a "+(option?.textContent||"crop")+" Telegram? The FP cost will be reserved from your farm."))return;
 button.disabled=true;button.textContent="Sending…";say("");
 try{
  const {data,error}=await supabase.rpc("yarnhub_send_farm_telegram",{p_plot_id:plotId});
  if(error)throw error;
  const result=Array.isArray(data)?data[0]:data;
  say("Telegram sent successfully to "+(result?.recipient_display_name||"a YarnHub member")+". "+fmt(result?.fp_cost||cost)+" FP reserved. They have 24 hours to respond.");
  await load();
 }catch(e){say(e.message||"Could not send your Telegram. Please try again.",true);button.disabled=false;}
 finally{button.textContent="Send Telegram";}
}
async function load(){
 const {data:{session},error:se}=await supabase.auth.getSession();if(se)throw se;if(!session){location.replace("../index.html");return;}
 const {error:expireError}=await supabase.rpc("yarnhub_expire_farm_telegrams");if(expireError)throw expireError;
 await loadSendablePlots(session.user.id);
 const {data:rows,error}=await supabase.from("yarnhub_farm_telegrams").select("id,sender_user_id,recipient_user_id,plot_id,crop_key,fp_amount,status,created_at,expires_at").or("sender_user_id.eq."+session.user.id+",recipient_user_id.eq."+session.user.id).order("created_at",{ascending:false});
 if(error)throw error;
 const ids=[...new Set((rows||[]).flatMap(t=>[t.sender_user_id,t.recipient_user_id]))];
 const {data:profiles,error:pe}=ids.length?await supabase.from("profiles").select("id,display_name,username").in("id",ids):{data:[],error:null};if(pe)throw pe;
 const byId=new Map((profiles||[]).map(p=>[p.id,p]));
 const inbox=$("#telegram-inbox"),outbox=$("#telegram-outbox");inbox.replaceChildren();outbox.replaceChildren();
 const incoming=(rows||[]).filter(t=>t.recipient_user_id===session.user.id),outgoing=(rows||[]).filter(t=>t.sender_user_id===session.user.id);
 if(!incoming.length)inbox.textContent="No Telegrams received yet.";
 if(!outgoing.length)outbox.textContent="You have not sent a Telegram yet.";
 incoming.forEach(t=>inbox.append(card(t,byId.get(t.sender_user_id),true)));
 outgoing.forEach(t=>outbox.append(card(t,byId.get(t.recipient_user_id),false)));
}
$("#telegram-send-form").addEventListener("submit",sendTelegram);
load().catch(e=>{say(e.message||"Could not load Telegrams.",true);console.error("Farm Telegrams:",e);});
