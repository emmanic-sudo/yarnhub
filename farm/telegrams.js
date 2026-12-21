import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s),fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
const cropNames={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const statusNames={pending:"Awaiting response",accepted:"Accepted — crop transferred",rejected:"Declined — fee refunded",expired:"Expired — fee refunded"};
function date(v){return new Date(v).toLocaleString();}
function say(text,error=false){const el=$("#telegram-message");el.textContent=text;el.classList.toggle("farm-error",error);}
function card(t,profile,isInbox){
 const who=profile?.display_name||profile?.username||"YarnHub member",el=document.createElement("article");el.className="farm-telegram-card";
 const title=document.createElement("strong");title.textContent=(cropNames[t.crop_key]||t.crop_key)+" Telegram";
 const details=document.createElement("p");details.textContent=(isInbox?"From: ":"To: ")+who+" · Crop value "+fmt(t.crop_reward_fp)+" FP · Sending fee "+fmt(t.fp_amount)+" FP";
 const status=document.createElement("span");status.className="farm-telegram-status";status.textContent=statusNames[t.status]||t.status;
 const deadline=document.createElement("small");deadline.textContent=t.status==="pending"?"Expires: "+date(t.expires_at):"Sent: "+date(t.created_at);
 el.append(title,details,status,deadline);
 if(isInbox&&t.status==="pending"){
  const note=document.createElement("p");note.textContent="Accept to receive this actual crop in your Farm Inventory. Its normal four-hour selling wait will be reduced to two hours.";el.append(note);
  const actions=document.createElement("div");actions.className="farm-telegram-actions";
  for(const [label,accept] of [["Accept Telegram",true],["Decline",false]]){
   const b=document.createElement("button");b.className=accept?"farm-button":"farm-button farm-button-secondary";b.type="button";b.textContent=label;
   b.addEventListener("click",async()=>{b.disabled=true;try{const {data,error}=await supabase.rpc("yarnhub_respond_farm_telegram",{p_telegram_id:t.id,p_accept:accept});if(error)throw error;const r=Array.isArray(data)?data[0]:data;if(r?.result_status==="accepted")say("Accepted! The "+(cropNames[t.crop_key]||t.crop_key)+" is now in your Farm Inventory with a two-hour selling wait.");else if(r?.result_status==="rejected")say("Telegram declined. The sender's 30% fee has been refunded and the crop remains with them.");else say("This Telegram expired. The sender's fee has been refunded.");await load();}catch(e){say(e.message||"Could not respond to this Telegram.",true);b.disabled=false;}});
   actions.append(b);
  }
  el.append(actions);
 }
 return el;
}
async function load(){
 const {data:{session},error:se}=await supabase.auth.getSession();if(se)throw se;if(!session){location.replace("../index.html");return;}
 const {error:xe}=await supabase.rpc("yarnhub_expire_farm_telegrams");if(xe)throw xe;
 const {data:rows,error}=await supabase.from("yarnhub_farm_telegrams").select("id,sender_user_id,recipient_user_id,plot_id,crop_key,fp_amount,crop_reward_fp,status,created_at,expires_at").or("sender_user_id.eq."+session.user.id+",recipient_user_id.eq."+session.user.id).order("created_at",{ascending:false});if(error)throw error;
 const ids=[...new Set((rows||[]).flatMap(t=>[t.sender_user_id,t.recipient_user_id]))];
 const {data:profiles,error:pe}=ids.length?await supabase.from("profiles").select("id,display_name,username").in("id",ids):{data:[],error:null};if(pe)throw pe;
 const byId=new Map((profiles||[]).map(p=>[p.id,p]));
 const inbox=$("#telegram-inbox"),outbox=$("#telegram-outbox");inbox.replaceChildren();outbox.replaceChildren();
 const incoming=(rows||[]).filter(t=>t.recipient_user_id===session.user.id),outgoing=(rows||[]).filter(t=>t.sender_user_id===session.user.id);
 if(!incoming.length)inbox.textContent="No Telegrams received yet.";if(!outgoing.length)outbox.textContent="You have not sent a Telegram yet.";
 incoming.forEach(t=>inbox.append(card(t,byId.get(t.sender_user_id),true)));outgoing.forEach(t=>outbox.append(card(t,byId.get(t.recipient_user_id),false)));
}
load().catch(e=>{say(e.message||"Could not load Telegrams.",true);console.error("Farm Telegrams:",e);});