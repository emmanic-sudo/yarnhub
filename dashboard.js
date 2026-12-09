import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
const supabase=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
const dashboard=document.querySelector("#dashboard");
const bonusButton=document.querySelector("#bonus-claim"),bonusStatus=document.querySelector("#bonus-status"),bonusBalance=document.querySelector("#bonus-balance");
const usersCount=document.querySelector("#users-count");
const greeting=document.querySelector("#member-greeting"),countryLabel=document.querySelector("#member-country");
function formatWait(s){const m=Math.floor(s/60),r=s%60;return m?m+"m "+String(r).padStart(2,"0")+"s":r+"s";}
let bonusTicker=null;
async function refreshBonus(action="status"){const {data,error}=await supabase.functions.invoke("bonus-credit",{body:{action}});if(error)throw new Error(data?.error||"Bonus Credits could not load.");bonusBalance.textContent=String(data?.balance??0);if(bonusTicker)clearInterval(bonusTicker);const paint=()=>{const left=data?.next_available_at?Math.max(0,Math.ceil((new Date(data.next_available_at).getTime()-Date.now())/1000)):0;bonusStatus.textContent=left?"Available in "+formatWait(left):"Ready to collect";bonusButton.disabled=left>0;};paint();if(data?.next_available_at&&new Date(data.next_available_at).getTime()>Date.now())bonusTicker=setInterval(paint,1000);}
const {data:{session}}=await supabase.auth.getSession();if(!session){window.location.replace("index.html");throw new Error("Sign in required");}
const {data:profile,error}=await supabase.from("profiles").select("username,display_name,country").eq("id",session.user.id).single();
const {count:unreadInboxCount}=await supabase.from("messages").select("id",{count:"exact",head:true}).neq("sender_id",session.user.id).is("read_at",null);const unreadLabel=unreadInboxCount?"("+unreadInboxCount+" New)":"(0)";const inboxCount=document.querySelector("#inbox-count");if(inboxCount)inboxCount.textContent=unreadLabel;const inboxMenuCount=document.querySelector("#inbox-menu-count");if(inboxMenuCount)inboxMenuCount.textContent="["+ (unreadInboxCount||0)+" New Messages]";if(error){document.body.innerHTML="<p>We could not load your YarnHub profile. Please return to login.</p>";throw error;}
greeting.textContent="Welcome, "+(profile.display_name||profile.username)+"!";countryLabel.textContent="@"+profile.username+(profile.country?" · "+profile.country:"");
const {data:friendRows}=await supabase.from("friend_requests").select("requester_id,recipient_id,status").or("requester_id.eq."+session.user.id+",recipient_id.eq."+session.user.id);
const friendData=friendRows||[];
const acceptedFriends=friendData.filter(x=>x.status==="accepted").length;
const incomingRequests=friendData.filter(x=>x.status==="pending"&&x.recipient_id===session.user.id).length;
const friendNav=document.querySelector("#friends-nav-count"),friendMenu=document.querySelector("#friends-menu-count");
if(friendNav)friendNav.textContent="("+acceptedFriends+" friends · "+incomingRequests+" requests)";
if(friendMenu)friendMenu.textContent="["+acceptedFriends+" friends]: "+incomingRequests+" requests";

document.querySelector("#member-date").textContent=new Intl.DateTimeFormat(undefined,{weekday:"short",day:"2-digit",month:"short",year:"2-digit",hour:"2-digit",minute:"2-digit"}).format(new Date());
setInterval(()=>{document.querySelector("#member-date").textContent=new Intl.DateTimeFormat(undefined,{weekday:"short",day:"2-digit",month:"short",year:"2-digit",hour:"2-digit",minute:"2-digit"}).format(new Date());},60000);
const messages=["A good conversation can turn a stranger into a friend.","Your story matters. Share it with kindness.","Across every border, a friendly hello brings us closer.","Respect is the language every community understands."];document.querySelector("#creative-sms").textContent="“"+messages[Math.floor(Math.random()*messages.length)]+"”";
const {count}=await supabase.from("profiles").select("id",{count:"exact",head:true});usersCount.textContent=count==null?"—":String(count);
try{await refreshBonus("login");}catch(e){bonusStatus.textContent=e.message;}
bonusButton.addEventListener("click",async()=>{bonusButton.disabled=true;bonusStatus.textContent="Collecting…";try{const {data,error}=await supabase.functions.invoke("bonus-credit",{body:{action:"claim"}});if(error)throw new Error(data?.error||"Could not collect Bonus Credits.");bonusBalance.textContent=String(data?.balance??0);await refreshBonus("status");if(data?.ok)bonusStatus.textContent="200 credits added!";}catch(e){bonusStatus.textContent=e.message||"Try again.";bonusButton.disabled=false;}});
document.querySelector("#logout-button").addEventListener("click",async()=>{try{await refreshBonus("logout");}catch(e){alert("Could not start your 30-minute Bonus Credits wait. Check your connection and try again.");return;}await supabase.auth.signOut();window.location.replace("index.html");});
