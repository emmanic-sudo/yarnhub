import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s),fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
const cropNames={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const statusNames={pending:"Awaiting response",accepted:"Accepted — FP credited",rejected:"Declined — fee refunded",expired:"Expired — fee refunded",cancelled:"Cancelled by sender — fee refunded"};
let expiryClock=null;
function date(v){return new Date(v).toLocaleString();}
function countdown(at){const seconds=Math.max(0,Math.ceil((new Date(at).getTime()-Date.now())/1000));if(!seconds)return "Ready";const h=Math.floor(seconds/3600),m=Math.floor(seconds%3600/60),s=seconds%60;return h?h+"h "+String(m).padStart(2,"0")+"m "+String(s).padStart(2,"0")+"s":m?m+"m "+String(s).padStart(2,"0")+"s":s+"s";}
function say(text,error=false){const el=$("#telegram-message");el.textContent=text;el.classList.toggle("farm-error",error);}
function card(t,otherLabel,isInbox){
 const who=otherLabel||"YarnHub member",el=document.createElement("article");el.className="farm-telegram-card";
 const title=document.createElement("strong");title.textContent=(cropNames[t.crop_key]||t.crop_key)+" Telegram";
 const details=document.createElement("p");details.textContent=(isInbox?"From: YH Farm System · ":"To: ")+who+" · Telegram amount "+fmt(t.fp_amount)+" FP";
 const status=document.createElement("span");status.className="farm-telegram-status";status.textContent=statusNames[t.status]||t.status;
 const deadline=document.createElement("small");
 if(!isInbox&&t.harvest_ready_at){deadline.dataset.harvestReadyAt=t.harvest_ready_at;deadline.textContent="Your crop harvest wait: "+countdown(t.harvest_ready_at);}
 else if(t.status==="pending"){deadline.dataset.expiresAt=t.expires_at;deadline.textContent="Response expires in "+countdown(t.expires_at);}
 else deadline.textContent="Sent: "+date(t.created_at);
 el.append(title,details,status,deadline);
 if(!isInbox&&t.status==="pending"){
  const cancel=document.createElement("button");cancel.type="button";cancel.className="farm-button secondary";cancel.textContent="Cancel Telegram and refund fee";
  cancel.addEventListener("click",async()=>{if(!confirm("Cancel this pending Telegram? Your sending fee will be refunded and you can send another Telegram for this crop."))return;cancel.disabled=true;try{const {error}=await supabase.rpc("yarnhub_cancel_farm_telegram",{p_telegram_id:t.id});if(error)throw error;say("Telegram cancelled. "+fmt(t.fp_amount)+" FP has been refunded.");await load();}catch(e){say(e.message||"Could not cancel this Telegram.",true);cancel.disabled=false;}});
  el.append(cancel);
 }
 if(isInbox&&t.status==="pending"){
  const note=document.createElement("p");note.textContent="Accept to receive "+fmt(t.fp_amount)+" FP immediately. The sender keeps the crop and their remaining harvest wait is reduced by 50%.";
  const actions=document.createElement("div");actions.className="farm-telegram-actions";
  for(const [label,accept] of [["Accept",true],["Decline",false]]){
   const button=document.createElement("button");button.type="button";button.className="farm-button";button.textContent=label;
   button.addEventListener("click",async()=>{button.disabled=true;say("Processing your response…");try{const {data,error}=await supabase.rpc("yarnhub_respond_farm_telegram",{p_telegram_id:t.id,p_accept:accept});if(error)throw error;const result=Array.isArray(data)?data[0]:data;say(result?.result_status==="accepted"?"Accepted. "+fmt(result.fp_transferred)+" FP has been added to your farm.":result?.result_status==="rejected"?"Declined. The sender's fee has been refunded.":result?.result_status==="expired"?"This Telegram expired and the sender's fee was refunded.":"Telegram updated.");await load();}catch(e){say(e.message||"Could not process this Telegram.",true);button.disabled=false;}});
   actions.append(button);
  }
  el.append(note,actions);
 }
 return el;
}
async function load(){
 const {data:{session},error:se}=await supabase.auth.getSession();if(se)throw se;if(!session){location.replace("../index.html");return;}
 const {error:xe}=await supabase.rpc("yarnhub_expire_farm_telegrams");if(xe)throw xe;
 const {data:rows,error}=await supabase.from("yarnhub_farm_telegrams").select("id,sender_user_id,recipient_user_id,sender_farm_id,sender_farm_name_snapshot,plot_id,crop_key,fp_amount,crop_reward_fp,status,created_at,expires_at").or("sender_user_id.eq."+session.user.id+",recipient_user_id.eq."+session.user.id).order("created_at",{ascending:false});if(error)throw error;
 const {data:notices,error:ne}=await supabase.from("yarnhub_farm_system_notifications").select("id,title,body,is_read,created_at").order("created_at",{ascending:false}).limit(30);if(ne)throw ne;
 const noticeHost=$("#telegram-notifications");noticeHost.replaceChildren();
 if(!notices?.length)noticeHost.textContent="No Farm System messages yet.";
 (notices||[]).forEach(n=>{const item=document.createElement("article");item.className="farm-telegram-card";const title=document.createElement("strong");title.textContent=n.title;const body=document.createElement("p");body.textContent=n.body;const meta=document.createElement("small");meta.textContent=date(n.created_at)+(n.is_read?"":" · New");item.append(title,body,meta);if(!n.is_read){const read=document.createElement("button");read.type="button";read.className="farm-button secondary";read.textContent="Mark as read";read.addEventListener("click",async()=>{read.disabled=true;const {error}=await supabase.from("yarnhub_farm_system_notifications").update({is_read:true}).eq("id",n.id);if(error){say(error.message,true);read.disabled=false;return;}await load();});item.append(read);}noticeHost.append(item);});
 const incoming=(rows||[]).filter(t=>t.recipient_user_id===session.user.id),outgoing=(rows||[]).filter(t=>t.sender_user_id===session.user.id);
 const recipientIds=[...new Set(outgoing.map(t=>t.recipient_user_id))];
 const {data:profiles,error:pe}=recipientIds.length?await supabase.from("profiles").select("id,display_name,username").in("id",recipientIds):{data:[],error:null};if(pe)throw pe;
 const byId=new Map((profiles||[]).map(p=>[p.id,p.display_name||p.username||"YarnHub member"]));
 const plotIds=[...new Set(outgoing.map(t=>t.plot_id).filter(Boolean))],plotTimes=new Map();
 if(plotIds.length){const {data:plots,error:ple}=await supabase.from("yarnhub_farm_plots").select("id,harvest_ready_at").in("id",plotIds);if(ple)throw ple;(plots||[]).forEach(p=>plotTimes.set(p.id,p.harvest_ready_at));}
 const inbox=$("#telegram-inbox"),outbox=$("#telegram-outbox");inbox.replaceChildren();outbox.replaceChildren();
 if(!incoming.length)inbox.textContent="No Telegrams received yet.";if(!outgoing.length)outbox.textContent="You have not sent a Telegram yet.";
 incoming.forEach(t=>inbox.append(card(t,t.sender_farm_name_snapshot||"Farm",true)));
 outgoing.forEach(t=>{t.harvest_ready_at=plotTimes.get(t.plot_id);outbox.append(card(t,byId.get(t.recipient_user_id),false));});
 updateExpiryCountdowns();if(expiryClock)clearInterval(expiryClock);expiryClock=setInterval(updateExpiryCountdowns,1000);
}
function updateExpiryCountdowns(){document.querySelectorAll("[data-expires-at]").forEach(el=>{el.textContent="Response expires in "+countdown(el.dataset.expiresAt);});document.querySelectorAll("[data-harvest-ready-at]").forEach(el=>{el.textContent="Your crop harvest wait: "+countdown(el.dataset.harvestReadyAt);});}
window.addEventListener("pagehide",()=>{if(expiryClock)clearInterval(expiryClock);});
load().catch(e=>{say(e.message||"Could not load Telegrams.",true);console.error("Farm Telegrams:",e);});
