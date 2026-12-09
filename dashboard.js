import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
const supabase=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
const $=s=>document.querySelector(s);
const bonusButton=$("#bonus-claim"),bonusStatus=$("#bonus-status"),bonusBalance=$("#bonus-balance");
const goldButton=$("#gold-claim"),goldStatus=$("#gold-status"),goldBalance=$("#gold-balance");
const usersCount=$("#users-count"),greeting=$("#member-greeting"),countryLabel=$("#member-country");
function formatWait(seconds){const m=Math.floor(seconds/60),r=seconds%60;return m?m+"m "+String(r).padStart(2,"0")+"s":r+"s";}
function paintTimer(data,status,button){const paint=()=>{const left=data?.next_available_at?Math.max(0,Math.ceil((new Date(data.next_available_at).getTime()-Date.now())/1000)):0;status.textContent=left?"Available in "+formatWait(left):"Ready to collect";button.disabled=left>0;};paint();return setInterval(paint,1000);}
let bonusTicker=null,goldTicker=null;
async function callBonus(action){const {data,error}=await supabase.functions.invoke("bonus-credit",{body:{action}});if(error)throw new Error(data?.error||"Reward service could not load.");return data;}
async function refreshBonus(action="status"){const data=await callBonus(action);bonusBalance.textContent=Number(data?.balance??0).toLocaleString();if(bonusTicker)clearInterval(bonusTicker);bonusTicker=paintTimer(data,bonusStatus,bonusButton);return data;}
async function refreshGold(action="gold_status"){const data=await callBonus(action);goldBalance.textContent=Number(data?.balance??0).toLocaleString();if(goldTicker)clearInterval(goldTicker);goldTicker=paintTimer(data,goldStatus,goldButton);return data;}
async function loadMemberDay(){
  const list=$("#member-day-leaderboard");
  const {data,error}=await supabase.rpc("yarnhub_get_member_day_leaderboard");
  if(error){list.textContent="Today's leaderboard is temporarily unavailable.";return;}
  list.replaceChildren();
  if(!data?.length){const empty=document.createElement("p");empty.className="empty-feed";empty.textContent="No points recorded yet today. Claim your bonuses to enter the Top 10!";list.append(empty);return;}
  data.forEach(row=>{
    const item=document.createElement("div");item.className="member-day-row";
    const place=document.createElement("strong");place.className="member-day-rank";place.textContent="#"+row.rank;
    const name=document.createElement("span");name.className="member-day-name";name.textContent=row.display_name||row.username;
    const country=document.createElement("small");country.className="member-day-country";country.textContent=row.country||"";
    const points=document.createElement("b");points.className="member-day-points";points.textContent=Number(row.total_points)+" pts";
    item.append(place,name,country,points);list.append(item);
  });
}
const {data:{session}}=await supabase.auth.getSession();
if(!session){window.location.replace("index.html");throw new Error("Sign in required");}
const {data:profile,error:profileError}=await supabase.from("profiles").select("username,display_name,country").eq("id",session.user.id).single();
if(profileError){document.body.innerHTML="<p>We could not load your YarnHub profile. Please return to login.</p>";throw profileError;}
const hour=new Date().getHours();const greetingLine=hour>=22||hour<5?"You night owl!":hour<12?"Good morning!":hour<17?"Good afternoon!":"Good evening!";greeting.textContent=greetingLine+" "+(profile.display_name||profile.username)+"!";
countryLabel.textContent="@"+profile.username+(profile.country?" · "+profile.country:"");
const {count:unreadInboxCount}=await supabase.from("messages").select("id",{count:"exact",head:true}).neq("sender_id",session.user.id).is("read_at",null);
const unreadLabel=unreadInboxCount?"("+unreadInboxCount+" New)":"(0)";
if($("#inbox-count"))$("#inbox-count").textContent=unreadLabel;
if($("#inbox-menu-count"))$("#inbox-menu-count").textContent="["+(unreadInboxCount||0)+" New Messages]";
const {data:friendRows}=await supabase.from("friend_requests").select("requester_id,recipient_id,status").or("requester_id.eq."+session.user.id+",recipient_id.eq."+session.user.id);
const friendData=friendRows||[];
const acceptedFriends=friendData.filter(x=>x.status==="accepted").length;
const incomingRequests=friendData.filter(x=>x.status==="pending"&&x.recipient_id===session.user.id).length;
if($("#friends-nav-count"))$("#friends-nav-count").textContent="("+acceptedFriends+" friends · "+incomingRequests+" requests)";
if($("#friends-menu-count"))$("#friends-menu-count").textContent="["+acceptedFriends+" friends]: "+incomingRequests+" requests";
const paintDate=()=>$("#member-date").textContent=new Intl.DateTimeFormat(undefined,{weekday:"short",day:"2-digit",month:"short",year:"2-digit",hour:"2-digit",minute:"2-digit"}).format(new Date());
paintDate();setInterval(paintDate,60000);
const messages=["A good conversation can turn a stranger into a friend.","Your story matters. Share it with kindness.","Across every border, a friendly hello brings us closer.","Respect is the language every community understands."];
$("#creative-sms").textContent="“"+messages[Math.floor(Math.random()*messages.length)]+"”";
const {count}=await supabase.from("profiles").select("id",{count:"exact",head:true});usersCount.textContent=count==null?"—":String(count);
try{await refreshBonus("login");await refreshGold("gold_status");}catch(e){bonusStatus.textContent=e.message;goldStatus.textContent=e.message;}
await loadMemberDay();
async function loadWalletHistory(){
 const {data,error}=await supabase.rpc("yarnhub_get_my_wallet_transactions");
 const credits=$("#credits-history"),gold=$("#gold-history");
 if(error){credits.textContent="History unavailable.";gold.textContent="History unavailable.";return;}
 const render=(target,rows)=>{
  target.replaceChildren();
  if(!rows.length){target.append(node("p","muted","No transactions yet."));return;}
  rows.forEach(tx=>{
   const line=node("div","wallet-history-row");
   const left=node("span","",tx.source+" · "+new Date(tx.created_at).toLocaleString());
   const right=node("strong","",(tx.amount>0?"+":"")+Number(tx.amount).toLocaleString());
   line.append(left,right);target.append(line);
  });
 };
 render(credits,(data||[]).filter(x=>x.currency==="credits"));
 render(gold,(data||[]).filter(x=>x.currency==="gold_coins"));
}
function node(tag,cls,text){const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e;}
await loadWalletHistory();
bonusButton.addEventListener("click",async()=>{
  bonusButton.disabled=true;bonusStatus.textContent="Collecting…";
  try{const result=await callBonus("claim");bonusBalance.textContent=Number(result?.balance??0).toLocaleString();await refreshBonus("status");if(result?.ok){bonusStatus.textContent="200 Credits added · +3 points";await loadMemberDay();await loadWalletHistory();}else bonusStatus.textContent="Not ready yet.";}
  catch(e){bonusStatus.textContent=e.message||"Try again.";bonusButton.disabled=false;}
});
goldButton.addEventListener("click",async()=>{
  goldButton.disabled=true;goldStatus.textContent="Collecting…";
  try{const result=await callBonus("gold_claim");goldBalance.textContent=Number(result?.balance??0).toLocaleString();await refreshGold("gold_status");if(result?.ok){goldStatus.textContent="3 Gold Coins added · +2 points";await loadMemberDay();await loadWalletHistory();}else goldStatus.textContent="Not ready yet.";}
  catch(e){goldStatus.textContent=e.message||"Try again.";goldButton.disabled=false;}
});
$("#logout-button").addEventListener("click",async()=>{
  try{await refreshBonus("logout");}catch(e){alert("Could not start your 30-minute reward wait. Check your connection and try again.");return;}
  await supabase.auth.signOut();window.location.replace("index.html");
});
