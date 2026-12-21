import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s),fmt=v=>new Intl.NumberFormat("en-NG").format(Number(v||0));
const cropNames={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const statusNames={pending:"Awaiting response",accepted:"Accepted",rejected:"Rejected",expired:"Expired"};
function message(t,error=false){$("#telegram-message").textContent=t;$("#telegram-message").classList.toggle("farm-error",error);}
function countdown(at){const seconds=Math.max(0,Math.ceil((new Date(at).getTime()-Date.now())/1000));if(!seconds)return "Expired";if(seconds>=3600){const hours=seconds/3600;return (Number.isInteger(hours)?hours:hours.toFixed(1))+" hours left";}if(seconds>=60)return Math.ceil(seconds/60)+" minutes left";return seconds+" seconds left";}
function card(t,otherName,incoming){const el=document.createElement("article");el.className="farm-plot";const title=document.createElement("strong");title.textContent=(cropNames[t.crop_key]||t.crop_key)+" Telegram";const who=document.createElement("span");who.textContent=(incoming?"From ":"To ")+otherName;const amount=document.createElement("p");amount.className="farm-muted";amount.textContent=fmt(t.fp_amount)+" FP";const status=document.createElement("p");status.className="farm-muted";status.textContent=statusNames[t.status]||t.status;el.append(title,who,amount,status);
 if(t.status==="pending"){const time=document.createElement("small");time.className="farm-plot-time";time.textContent=incoming?"Expires in "+countdown(t.expires_at):"Waiting for recipient · "+countdown(t.expires_at);el.append(time);}
 if(incoming&&t.status==="pending"){const actions=document.createElement("div");actions.className="farm-telegram-actions";for(const [label,accept] of [["Accept",true],["Reject",false]]){const b=document.createElement("button");b.className="farm-button";b.type="button";b.textContent=label;b.addEventListener("click",()=>respond(t.id,accept,b));actions.append(b);}el.append(actions);}
 return el;}
async function respond(id,accept,button){button.disabled=true;message("Processing your response…");try{const {data,error}=await supabase.rpc("yarnhub_respond_farm_telegram",{p_telegram_id:id,p_accept:accept});if(error)throw error;const result=Array.isArray(data)?data[0]:data;message(result?.result_status==="accepted"?"Accepted! FP has been added to your farm and the sender's crop wait is reduced by 50%.":result?.result_status==="rejected"?"Telegram rejected. The sender's reserved FP has been returned.":result?.result_status==="expired"?"This Telegram expired. The sender's reserved FP has been returned.":"Telegram updated.");await load();}catch(e){message(e.message||"Could not process this Telegram.",true);button.disabled=false;}}
async function load(){const {data:{session},error:se}=await supabase.auth.getSession();if(se)throw se;if(!session){location.replace("../index.html");return;}
 const {error:xe}=await supabase.rpc("yarnhub_expire_farm_telegrams");if(xe)throw xe;
 const [inc,sent]=await Promise.all([supabase.from("yarnhub_farm_telegrams").select("*").eq("recipient_user_id",session.user.id).order("created_at",{ascending:false}),supabase.from("yarnhub_farm_telegrams").select("*").eq("sender_user_id",session.user.id).order("created_at",{ascending:false})]);
 if(inc.error)throw inc.error;if(sent.error)throw sent.error;
 const ids=[...new Set([...(inc.data||[]).map(x=>x.sender_user_id),...(sent.data||[]).map(x=>x.recipient_user_id)])];let profiles={};
 if(ids.length){const {data,error}=await supabase.from("profiles").select("id,username,display_name").in("id",ids);if(error)throw error;for(const p of data||[])profiles[p.id]=p.display_name||p.username;}
 const inbox=$("#telegram-inbox"),out=$("#telegram-sent");inbox.replaceChildren();out.replaceChildren();
 for(const t of inc.data||[])inbox.append(card(t,profiles[t.sender_user_id]||"YarnHub member",true));
 for(const t of sent.data||[])out.append(card(t,profiles[t.recipient_user_id]||"Random member",false));
 if(!inc.data?.length)inbox.innerHTML='<p class="farm-muted">No incoming Telegrams yet.</p>';
 if(!sent.data?.length)out.innerHTML='<p class="farm-muted">You have not sent a Telegram yet.</p>';
}
load().catch(e=>{message(e.message||"Could not load Telegrams.",true);console.error("Farm Telegrams:",e);});
