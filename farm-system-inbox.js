import {supabase} from "./yarnhub-client.js?v=20261214-nickname-colors";
const $=s=>document.querySelector(s),esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
let user,items=[];
const fmt=d=>new Date(d).toLocaleString();
function card(item){
 const t=item.telegram,done=t.status!=="pending",status=t.status==="accepted"?"Accepted · "+Number(t.crop_reward_fp).toLocaleString()+" FP credited":t.status==="rejected"?"Declined · fee refunded":t.status==="expired"?"Expired · fee refunded":t.status==="cancelled"?"Cancelled · fee refunded":"Waiting for your response";
 return '<article class="notice"><div class="brandline"><span class="logo">Y</span><div><strong>YH Farm System</strong><small>From '+esc(item.village)+'</small></div></div><h2>🌾 Farm Telegram</h2><p>A farm Telegram has arrived from <strong>'+esc(item.village)+'</strong>.</p><p class="detail">Accept to receive '+Number(t.crop_reward_fp).toLocaleString()+' FP immediately. The sender keeps their crop.</p><small>'+fmt(item.message.created_at)+'</small><div class="actions">'+(done?'<strong class="status">'+esc(status)+'</strong>':'<button data-id="'+t.id+'" data-accept="true">Accept</button><button class="secondary" data-id="'+t.id+'" data-accept="false">Decline</button>')+'</div></article>';
}
async function load(){
 $("#list").innerHTML='<p class="muted">Loading system notifications…</p>';
 const {data:messages,error}=await supabase.from("messages").select("id,body,created_at").ilike("body","%YH_FARM_TELEGRAM:%").order("created_at",{ascending:false}).limit(100);
 if(error)throw error;
 const ids=(messages||[]).map(m=>m.body.match(/\[YH_FARM_TELEGRAM:([0-9a-f-]+)\]/i)?.[1]).filter(Boolean);
 if(!ids.length){items=[];$("#list").innerHTML='<p class="empty">No Farm System notifications yet.</p>';return;}
 const {data:telegrams,error:te}=await supabase.from("yarnhub_farm_telegrams").select("id,sender_user_id,recipient_user_id,crop_reward_fp,status,expires_at").in("id",ids);
 if(te)throw te;
 const mine=(telegrams||[]).filter(t=>t.recipient_user_id===user.id);
 const senderIds=[...new Set(mine.map(t=>t.sender_user_id))];
 const {data:farms,error:fe}=senderIds.length?await supabase.from("yarnhub_farms").select("user_id,farm_name").in("user_id",senderIds):{data:[],error:null};
 if(fe)throw fe;
 const names=new Map((farms||[]).map(f=>[f.user_id,f.farm_name||"Farm Village"]));
 const byId=new Map((messages||[]).map(m=>[m.body.match(/\[YH_FARM_TELEGRAM:([0-9a-f-]+)\]/i)?.[1],m]));
 items=mine.map(t=>({telegram:t,message:byId.get(t.id),village:names.get(t.sender_user_id)||"Farm Village"})).filter(x=>x.message);
 $("#list").innerHTML=items.length?items.map(card).join(""):'<p class="empty">No Farm System notifications yet.</p>';
 $("#list").querySelectorAll("button[data-id]").forEach(b=>b.addEventListener("click",async()=>{
  b.disabled=true;const {data,error}=await supabase.rpc("yarnhub_respond_farm_telegram",{p_telegram_id:b.dataset.id,p_accept:b.dataset.accept==="true"});
  if(error){alert(error.message);b.disabled=false;return;}
  const r=Array.isArray(data)?data[0]:data;
  alert(r?.result_status==="accepted"?"Accepted. FP has been credited to your Farm balance.":r?.result_status==="rejected"?"Declined. Sender fee refunded.":"This Telegram has expired.");
  await load();
 }));
}
async function boot(){const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}user=session.user;await load();}
boot().catch(e=>{$("#list").innerHTML='<p class="empty">Could not load Farm System notifications: '+esc(e.message)+'</p><button id="retry">Try again</button>';$("#retry")?.addEventListener("click",()=>load().catch(x=>alert(x.message)));});
