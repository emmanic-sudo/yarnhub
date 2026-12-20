import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s);
const fmt=n=>Number(n||0).toLocaleString("en-NG");
let page=0,filter="",rows=[],totalLoaded=0;
const pageSize=20;
function render(){
 const target=$("#wallet-history");target.replaceChildren();
 if(!rows.length){const empty=document.createElement("div");empty.className="empty";empty.textContent="No transactions found for this filter.";target.append(empty);$("#wallet-pagination").textContent="";return;}
 rows.forEach(tx=>{
  const row=document.createElement("article");row.className="wallet-row";
  const left=document.createElement("div");const label=document.createElement("strong");
  const currency=tx.currency==="gold_coins"?"GC":"YC";
  label.textContent=(tx.source||tx.transaction_type||"Wallet activity").replaceAll("_"," ");
  const meta=document.createElement("small");meta.textContent=currency+" · "+new Date(tx.created_at).toLocaleString("en-NG",{dateStyle:"medium",timeStyle:"short"});
  if(tx.balance_after!==null&&tx.balance_after!==undefined){const after=document.createElement("small");after.textContent="Balance after: "+fmt(tx.balance_after)+" "+currency;left.append(label,meta,after);}else left.append(label,meta);
  const amount=document.createElement("div");amount.className="wallet-amount "+(Number(tx.amount)>=0?"positive":"negative");amount.textContent=(Number(tx.amount)>0?"+":"")+fmt(tx.amount)+" "+currency;
  row.append(left,amount);target.append(row);
 });
 const nav=$("#wallet-pagination");nav.replaceChildren();
 const info=document.createElement("span");info.textContent="Page "+(page+1)+" · "+rows.length+" records shown";
 const controls=document.createElement("div");controls.style.cssText="display:flex;gap:7px";
 const prev=document.createElement("button");prev.type="button";prev.textContent="Previous";prev.disabled=page===0;
 const next=document.createElement("button");next.type="button";next.textContent="Next";next.disabled=rows.length<pageSize;
 prev.addEventListener("click",()=>{page=Math.max(0,page-1);loadHistory();});next.addEventListener("click",()=>{page++;loadHistory();});
 controls.append(prev,next);nav.append(info,controls);
}
async function loadWallet(){
 const {data,error}=await supabase.rpc("yarnhub_my_wallet");
 if(error)throw error;
 $("#wallet-yc").textContent=fmt(data.yarnhub_coins)+" YC";
 $("#wallet-gc").textContent=fmt(data.gold_coins)+" GC";
 if(data.yc_wallet_frozen){const notice=$("#wallet-freeze");notice.hidden=false;notice.textContent="Your YC wallet is temporarily frozen. Spending and transfers are disabled. Reason: "+(data.yc_freeze_reason||"Contact YarnHub support.");}
}
async function loadHistory(){
 if(!rows.length&&!$("#wallet-history").children.length)$("#wallet-history").innerHTML='<div class="empty">Your transaction history will appear here.</div>';
 $("#wallet-status").textContent=rows.length?"Updating transaction history…":"";
 const {data,error}=await supabase.rpc("yarnhub_my_wallet_history",{p_limit:pageSize,p_offset:page*pageSize,p_currency:filter||null});
 if(error){$("#wallet-history").textContent="Transaction history is temporarily unavailable.";$("#wallet-status").textContent=error.message;return;}
 rows=data||[];totalLoaded=rows.length;render();$("#wallet-status").textContent="";
}
const {data:{session}}=await supabase.auth.getSession();
if(!session){window.location.replace("index.html");throw new Error("Sign in required");}
try{await loadWallet();await loadHistory();}catch(error){$("#wallet-status").textContent=error.message||"Wallet could not be loaded.";}
$("#wallet-filter").addEventListener("change",()=>{filter=$("#wallet-filter").value;page=0;loadHistory();});
