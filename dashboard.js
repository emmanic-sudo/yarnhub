import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
const supabase=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
const $=s=>document.querySelector(s);
const usersCount=$("#users-count"),greeting=$("#member-greeting"),countryLabel=$("#member-country");
const {data:{session}}=await supabase.auth.getSession();
if(!session){window.location.replace("index.html");throw new Error("Sign in required");}
async function rankPulse(){if(document.visibilityState==="visible")await supabase.rpc("yarnhub_rank_heartbeat");}
await rankPulse();setInterval(rankPulse,60000);document.addEventListener("visibilitychange",()=>{if(document.visibilityState==="visible")rankPulse();});
const {data:profile,error:profileError}=await supabase.from("profiles").select("username,display_name,country").eq("id",session.user.id).single();
if(profileError){document.body.innerHTML="<p>We could not load your YarnHub profile. Please return to login.</p>";throw profileError;}
const hour=new Date().getHours();const greetingLine=hour>=22||hour<5?"You night owl!":hour<12?"Good morning!":hour<17?"Good afternoon!":"Good evening!";greeting.replaceChildren(document.createTextNode(greetingLine+" "));const greetingUser=document.createElement("a");greetingUser.className="greeting-profile-link";greetingUser.href="profile.html?username="+encodeURIComponent(profile.username);greetingUser.textContent=profile.display_name||profile.username;greeting.append(greetingUser,document.createTextNode("!"));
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
const [{count:userTotal,error:userCountError},{data:staffRows,error:staffError},{data:vipRows,error:vipError}]=await Promise.all([
  supabase.from("profiles").select("id",{count:"exact",head:true}),
  supabase.rpc("yarnhub_list_staff_members"),
  supabase.rpc("yarnhub_list_vip_members")
]);
usersCount.textContent=userCountError?"—":String(userTotal??0);
$("#staff-count").textContent=staffError?"—":String(staffRows?.length??0);
$("#vip-count").textContent=vipError?"—":String(vipRows?.length??0);

async function loadMemberDayLeader(){
  const leaderLink=$("#member-day-leader");
  if(!leaderLink)return;
  const {data,error}=await supabase.rpc("yarnhub_get_member_day_page",{p_page:1});
  const leader=data?.[0];
  if(error||!leader?.username){
    leaderLink.textContent="No. 1: Not available yet";
    leaderLink.href="member-day.html";
    return;
  }
  leaderLink.textContent="@"+leader.username;
  leaderLink.href="profile.html?username="+encodeURIComponent(leader.username);
  leaderLink.setAttribute("aria-label","View profile of today's number one member, "+leader.username);
}
await loadMemberDayLeader();

const {data:isPlatformOwner}=await supabase.rpc("yarnhub_is_platform_owner");
if(isPlatformOwner===true){
  const menu=$(".member-menu-list");
  const ownerLink=document.createElement("a");
  ownerLink.href="owner.html";
  ownerLink.textContent="👑 Owner Control Panel";
  ownerLink.className="owner-menu-link";
  menu?.append(ownerLink);
}


function node(tag,cls,text){const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e;}
$("#logout-button").addEventListener("click",async()=>{
  await supabase.auth.signOut();window.location.replace("index.html");
});
