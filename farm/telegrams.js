import { supabase } from "../yarnhub-client.js?v=20261212-farm";
const $=s=>document.querySelector(s),fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
const cropNames={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const statusNames={pending:"Awaiting response",accepted:"Accepted",rejected:"Rejected",expired:"Expired"};
const esc=s=>String(s||"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function date(v){return new Date(v).toLocaleString();}
function card(t,profile,isInbox){
 const who=isInbox?(profile?.display_name||profile?.username||"YarnHub member"):(profile?.display_name||profile?.username||"YarnHub member");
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
   b.addEventListener("click",async()=>{b.disabled=true;try{const {data,error}=await supabase.rpc("yarnhub_respond_farm_telegram",{p_telegram_id:t.id,p_accept:accept});if(error)throw error;const result=Array.isArray(data)?data[0]:data;if(result?.result_status==="accepted")$("#telegram-message").textContent="Accepted! "+fmt(result.fp_transferred)+" FP has been credited to your farm.";else if(result?.result_status==="rejected")$("#telegram-message").textContent="Telegram rejected. The sender's reserved FP has been returned.";else $("#telegram-message").textContent="This Telegram has expired.";await load();}catch(e){$("#telegram-message").textContent=e.message||"Could not respond to this Telegram.";b.disabled=false;}});
   actions.append(b);
  }
  el.append(actions);
 }
 return el;
}
async function load(){
 const {data:{session},error:se}=await supabase.auth.getSession();if(se)throw se;if(!session){location.replace("../index.html");return;}
 await supabase.rpc("yarnhub_expire_farm_telegrams");
 const {data:rows,error}=await supabase.from("yarnhub_farm_telegrams").select("id,sender_user_id,recipient_user_id,crop_key,fp_amount,status,created_at,expires_at").or("sender_user_id.eq."+session.user.id+",recipient_user_id.eq."+session.user.id).order("created_at",{ascending:false});
 if(error)throw error;
 const ids=[...new Set((rows||[]).flatMap(t=>[t.sender_user_id,t.recipient_user_id]))];
 const {data:profiles,error:pe}=ids.length?await supabase.from("profiles").select("id,display_name,username").in("id",ids):{data:[],error:null};if(pe)throw pe;
 const byId=new Map((profiles||[]).map(p=>[p.id,p]));
 const inbox=$("#telegram-inbox"),outbox=$("#telegram-outbox");inbox.replaceChildren();outbox.replaceChildren();
 const incoming=(rows||[]).filter(t=>t.recipient_user_id===session.user.id),outgoing=(rows||[]).filter(t=>t.sender_user_id===session.user.id);
 if(!incoming.length)inbox.innerHTML='<p class="farm-muted">No Telegrams received yet.</p>';
 if(!outgoing.length)outbox.innerHTML='<p class="farm-muted">You have not sent a Telegram yet.</p>';
 incoming.forEach(t=>inbox.append(card(t,byId.get(t.sender_user_id),true)));
 outgoing.forEach(t=>outbox.append(card(t,byId.get(t.recipient_user_id),false)));
}
load().catch(e=>{$("#telegram-message").textContent=e.message||"Could not load Telegrams.";console.error("Farm Telegrams:",e);});
