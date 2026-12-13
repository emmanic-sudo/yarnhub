import { supabase } from "./yarnhub-client.js?v=20261212-shared-client";

const $=s=>document.querySelector(s);
const button=$("#credits-claim"),timer=$("#credits-timer"),balance=$("#credits-balance"),feedback=$("#credits-feedback"),last=$("#credits-last-claim");
const fmt=n=>Number(n||0).toLocaleString();
const waitText=n=>{const h=Math.floor(n/3600),m=Math.floor((n%3600)/60),s=n%60;return h?h+"h "+m+"m":m?m+"m "+String(s).padStart(2,"0")+"s":s+"s";};
async function callBonus(action){const {data,error}=await supabase.functions.invoke("bonus-credit",{body:{action}});if(error){let detail="";try{detail=(await error.context?.json())?.error||"";}catch{}throw new Error(detail||data?.error||error.message||"Bonus Credit service is unavailable. Please try again.");}if(data?.error)throw new Error(data.error);return data;}
let ticker;
function showTimer(data){if(ticker)clearInterval(ticker);const paint=()=>{const left=data?.next_available_at?Math.max(0,Math.ceil((new Date(data.next_available_at).getTime()-Date.now())/1000)):0;button.disabled=left>0;timer.textContent=left?"Next claim available in "+waitText(left):"Your 200 Credits are ready to collect!";};paint();ticker=setInterval(paint,1000);}
let creditsHistoryRows=[],creditsHistoryPage=0;
function renderCreditsHistory(){
 const target=$("#credits-history");target.replaceChildren();
 const total=creditsHistoryRows.length,start=creditsHistoryPage*5,visible=creditsHistoryRows.slice(start,start+5);
 if(!total){target.textContent="No Credits transactions in the last 48 hours.";return;}
 visible.forEach(tx=>{const row=document.createElement("div");row.className="gold-history-row";const label=document.createElement("span");label.textContent=(tx.source||tx.transaction_type||"Credits")+" · "+new Date(tx.created_at).toLocaleString();const amount=document.createElement("strong");amount.textContent=(tx.amount>0?"+":"")+fmt(tx.amount);row.append(label,amount);target.append(row);});
 const nav=document.createElement("div");nav.className="wallet-history-pagination";nav.style.cssText="display:flex;align-items:center;justify-content:space-between;gap:10px;margin-top:12px;font-size:13px";
 const info=document.createElement("span");info.textContent="Showing "+(start+1)+"–"+Math.min(start+5,total)+" of "+total;
 const controls=document.createElement("div");controls.style.cssText="display:flex;gap:8px";
 const prev=document.createElement("button");prev.type="button";prev.textContent="Previous";prev.disabled=creditsHistoryPage===0;
 const next=document.createElement("button");next.type="button";next.textContent="Next";next.disabled=start+5>=total;
 [prev,next].forEach(b=>{b.style.cssText="padding:7px 12px;border:1px solid var(--border-color,#c8d2cc);border-radius:8px;background:transparent;color:inherit";});
 prev.addEventListener("click",()=>{creditsHistoryPage=Math.max(0,creditsHistoryPage-1);renderCreditsHistory();});
 next.addEventListener("click",()=>{creditsHistoryPage++;renderCreditsHistory();});
 controls.append(prev,next);nav.append(info,controls);target.append(nav);
}
async function loadHistory(){const {data,error}=await supabase.rpc("yarnhub_get_my_wallet_transactions");const target=$("#credits-history");target.replaceChildren();if(error){target.textContent="Transaction history is temporarily unavailable.";return;}creditsHistoryRows=(data||[]).filter(x=>x.currency==="credits"&&new Date(x.created_at).getTime()>=Date.now()-48*60*60*1000);creditsHistoryPage=0;renderCreditsHistory();}
const {data:{session}}=await supabase.auth.getSession();if(!session){window.location.replace("index.html");throw new Error("Sign in required");}
async function refresh(){const data=await callBonus("status");balance.textContent=fmt(data.balance);showTimer(data);if(data.last_claim_at)last.textContent="Last successful claim: "+new Date(data.last_claim_at).toLocaleString();else last.textContent="You have not claimed your bonus yet.";return data;}
try{await refresh();await loadHistory();}catch(e){timer.textContent=e.message;feedback.textContent="Please refresh the page or try again shortly.";}
button.addEventListener("click",async()=>{button.disabled=true;feedback.textContent="Processing your claim…";try{const result=await callBonus("claim");if(!result?.ok)throw new Error(result?.message||"Your bonus is not available yet.");balance.textContent=fmt(result.balance);await refresh();await loadHistory();feedback.textContent="Successful claim! 200 Credits have been added to your wallet. Come back in the next 30 minutes."; }catch(e){feedback.textContent=e.message||"Claim could not be completed. Please try again.";try{await refresh();}catch{} }});
$("#logout-button").addEventListener("click",async()=>{try{await callBonus("logout");}catch(e){feedback.textContent="Could not prepare your reward timer. Please try again.";return;}await supabase.auth.signOut();window.location.replace("index.html");});
