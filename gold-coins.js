import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";

const $=s=>document.querySelector(s);
const button=$("#gold-claim"),status=$("#gold-status"),balance=$("#gold-balance"),lastClaim=$("#gold-last-claim");
const fmt=n=>Number(n||0).toLocaleString();
function waitText(seconds){const m=Math.floor(seconds/60),s=seconds%60;return m?m+"m "+String(s).padStart(2,"0")+"s":s+"s";}
function paintTimer(data){const paint=()=>{const left=data?.next_available_at?Math.max(0,Math.ceil((new Date(data.next_available_at).getTime()-Date.now())/1000)):0;button.disabled=left>0;status.textContent=left?"Next Gold Coin available in "+waitText(left):"Your Gold Coin is ready to collect!";};paint();return setInterval(paint,1000);}
let ticker;
async function callGold(action){const {data,error}=await supabase.functions.invoke("bonus-credit",{body:{action}});if(error)throw new Error(data?.error||"Gold Coin service is unavailable.");return data;}
const {data:{session}}=await supabase.auth.getSession();
if(!session){window.location.replace("index.html");throw new Error("Sign in required");}
async function refreshStatus(action="gold_status"){const data=await callGold(action);balance.textContent=fmt(data?.balance)+" GC";if(ticker)clearInterval(ticker);ticker=paintTimer(data);return data;}
let goldHistoryRows=[],goldHistoryPage=0;
function renderGoldHistory(){
 const target=$("#gold-history");target.replaceChildren();
 const total=goldHistoryRows.length,start=goldHistoryPage*5,visible=goldHistoryRows.slice(start,start+5);
 if(!total){target.textContent="No Gold Coin transactions yet.";return;}
 visible.forEach(tx=>{const row=document.createElement("div");row.className="gold-history-row";const left=document.createElement("span");left.textContent=(tx.source||"Gold Coin activity").replaceAll("_"," ")+" · "+new Date(tx.created_at).toLocaleString();const right=document.createElement("strong");right.textContent=(tx.amount>0?"+":"")+fmt(tx.amount)+" GC";row.append(left,right);target.append(row);});
 const nav=document.createElement("div");nav.className="wallet-history-pagination";nav.style.cssText="display:flex;align-items:center;justify-content:space-between;gap:10px;margin-top:12px;font-size:13px";
 const info=document.createElement("span");info.textContent="Showing "+(start+1)+"–"+Math.min(start+5,total)+" of "+total;
 const controls=document.createElement("div");controls.style.cssText="display:flex;gap:8px";
 const prev=document.createElement("button");prev.type="button";prev.textContent="Previous";prev.disabled=goldHistoryPage===0;
 const next=document.createElement("button");next.type="button";next.textContent="Next";next.disabled=start+5>=total;
 [prev,next].forEach(b=>{b.style.cssText="padding:7px 12px;border:1px solid var(--border-color,#c8d2cc);border-radius:8px;background:transparent;color:inherit";});
 prev.addEventListener("click",()=>{goldHistoryPage=Math.max(0,goldHistoryPage-1);renderGoldHistory();});
 next.addEventListener("click",()=>{goldHistoryPage++;renderGoldHistory();});
 controls.append(prev,next);nav.append(info,controls);target.append(nav);
}
async function loadHistory(){const {data,error}=await supabase.rpc("yarnhub_my_wallet_history",{p_limit:100,p_offset:0,p_currency:"gold_coins"});const target=$("#gold-history");target.replaceChildren();if(error){target.textContent="Transaction history is unavailable.";return;}goldHistoryRows=data||[];goldHistoryPage=0;renderGoldHistory();const latest=goldHistoryRows[0];lastClaim.textContent=latest?"Last Gold Coin activity: "+new Date(latest.created_at).toLocaleString():"No Gold Coin activity in the last 48 hours.";}
try{await refreshStatus();await loadHistory();}catch(e){status.textContent=e.message;lastClaim.textContent="Unable to load claim information.";}
button.addEventListener("click",async()=>{button.disabled=true;status.textContent="Collecting your Gold Coins…";try{const result=await callGold("gold_claim");balance.textContent=fmt(result?.balance)+" GC";await refreshStatus();if(result?.ok){await loadHistory();window.location.href="claim-success.html?reward=gold";}else status.textContent="Your next claim is not ready yet.";}catch(e){status.textContent=e.message||"Please try again.";button.disabled=false;}});
$("#logout-button").addEventListener("click",async()=>{try{await callGold("logout");}catch(e){alert("Could not start your 30-minute reward wait. Check your connection and try again.");return;}await supabase.auth.signOut();window.location.replace("index.html");});

const vipStatus=$("#vip-status"),renewToggle=$("#vip-auto-renew"),renewMessage=$("#vip-renew-message");
function showDate(value){return value?new Date(value).toLocaleString():"Never";}
async function loadVip(){const {data,error}=await supabase.rpc("yarnhub_get_my_vip_status");if(error){vipStatus.textContent="VIP status is currently unavailable.";return;}const v=Array.isArray(data)?data[0]:data;if(v?.is_vip){vipStatus.textContent=v.plan_code==="lifetime"?"You have Lifetime VIP — membership never expires.":"You have "+String(v.plan_code||"").replaceAll("_"," ")+" VIP until "+showDate(v.expires_at)+".";renewToggle.checked=!!v.auto_renew;renewToggle.disabled=v.plan_code==="lifetime"||!v.expires_at;renewMessage.textContent=v.auto_renew?"Automatic renewal is enabled. Next charge: "+showDate(v.next_renewal_at):"Automatic renewal is off.";}else{vipStatus.textContent="You do not currently have an active VIP membership.";renewToggle.checked=false;renewToggle.disabled=true;renewMessage.textContent="Choose a plan below to become a YarnHub VIP.";}}
async function purchaseVip(plan,btn){if(!confirm("Purchase this VIP plan using Gold Coins?"))return;btn.disabled=true;try{const {data,error}=await supabase.rpc("yarnhub_purchase_vip",{p_plan_code:plan});if(error)throw error;const r=Array.isArray(data)?data[0]:data;alert(r?.message||"VIP purchase completed.");await refreshStatus();await loadHistory();await loadVip();}catch(e){alert(e.message||"VIP purchase failed. Please try again.");}finally{btn.disabled=false;}}
document.querySelectorAll(".vip-buy-button").forEach(btn=>btn.addEventListener("click",()=>purchaseVip(btn.dataset.plan,btn)));
renewToggle.addEventListener("change",async()=>{renewToggle.disabled=true;try{const {data,error}=await supabase.rpc("yarnhub_set_vip_auto_renew",{p_enabled:renewToggle.checked});if(error)throw error;const r=Array.isArray(data)?data[0]:data;renewMessage.textContent=r?.message||"Renewal preference updated.";await loadVip();}catch(e){renewMessage.textContent=e.message||"Could not update renewal setting.";await loadVip();}});
$("#vip-gift-button").addEventListener("click",async()=>{const username=$("#vip-gift-user").value.trim(),plan=$("#vip-gift-plan").value,btn=$("#vip-gift-button"),msg=$("#vip-gift-status");if(!username){msg.textContent="Enter the recipient's UserID.";return;}if(!confirm("Send this VIP membership gift to "+username+"? Gold Coins will be deducted from your wallet."))return;btn.disabled=true;msg.textContent="Sending VIP gift…";try{const {data,error}=await supabase.rpc("yarnhub_gift_vip",{p_recipient_username:username,p_plan_code:plan});if(error)throw error;const r=Array.isArray(data)?data[0]:data;msg.textContent=r?.message||"Gift request completed.";if(r?.ok){$("#vip-gift-user").value="";await refreshStatus();await loadHistory();}}catch(e){msg.textContent=e.message||"Could not send the VIP gift.";}finally{btn.disabled=false;}});
await loadVip();


// Gold Coin area: compact internal pages keep each feature easy to find.
const goldPageTabs=[...document.querySelectorAll("[data-gold-page]")];
const goldPagePanels=[...document.querySelectorAll(".gold-subpage")];
function showGoldPage(page,updateHash=true){
 const allowed=["overview","premium","gifts","activity"];
 const selected=allowed.includes(page)?page:"overview";
 goldPageTabs.forEach(tab=>{const active=tab.dataset.goldPage===selected;tab.classList.toggle("is-active",active);tab.setAttribute("aria-selected",String(active));});
 goldPagePanels.forEach(panel=>{panel.hidden=panel.id!=="gold-page-"+selected;});
 if(updateHash&&location.hash!=="#"+selected)history.replaceState(null,"","#"+selected);
}
goldPageTabs.forEach(tab=>tab.addEventListener("click",()=>showGoldPage(tab.dataset.goldPage)));
showGoldPage(location.hash.slice(1)||"overview",false);

async function refreshWalletBalances(){const {data,error}=await supabase.rpc("yarnhub_my_wallet");if(error)throw error;$("#gc-current-balance").textContent=fmt(data.gold_coins)+" GC";$("#yc-current-balance").textContent=fmt(data.yarnhub_coins)+" YC";}
$("#gc-convert-amount")?.addEventListener("input",()=>{const n=Math.max(0,Math.floor(Number($("#gc-convert-amount").value)||0));$("#yc-convert-preview").textContent=fmt(n*10)+" YC";});
$("#gc-convert-button")?.addEventListener("click",async()=>{const amount=Number($("#gc-convert-amount").value),button=$("#gc-convert-button"),message=$("#gc-convert-status");if(!Number.isSafeInteger(amount)||amount<1){message.textContent="Enter at least 1 GC.";return;}if(!confirm("Convert "+fmt(amount)+" GC into "+fmt(amount*10)+" YC? This conversion cannot be reversed."))return;button.disabled=true;message.textContent="Converting securely…";try{const {data,error}=await supabase.rpc("yarnhub_convert_gc_to_yc",{p_gc_amount:amount});if(error)throw error;message.textContent="Conversion complete: "+fmt(data.gc_spent)+" GC converted into "+fmt(data.yc_received)+" YC.";$("#gc-convert-amount").value="";$("#yc-convert-preview").textContent="0 YC";await refreshWalletBalances();await refreshStatus();await loadHistory();}catch(error){message.textContent=error.message||"Conversion could not be completed.";}finally{button.disabled=false;}});
refreshWalletBalances().catch(()=>{const msg=$("#gc-convert-status");if(msg)msg.textContent="Wallet balances are temporarily unavailable.";});
