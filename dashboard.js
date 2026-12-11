import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
import { mountShoutNotifications } from "./shout-notifications.js?v=20261211-2";
const supabase=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
const $=s=>document.querySelector(s);
const setText=(selector,value)=>{const el=$(selector);if(el)el.textContent=value;};
const paintDate=()=>setText("#member-date",new Intl.DateTimeFormat(undefined,{weekday:"short",day:"2-digit",month:"short",year:"2-digit",hour:"2-digit",minute:"2-digit"}).format(new Date()));
paintDate();
setInterval(paintDate,60000);
const messages=["A good conversation can turn a stranger into a friend.","Your story matters. Share it with kindness.","Across every border, a friendly hello brings us closer.","Respect is the language every community understands."];
setText("#creative-sms","“"+messages[Math.floor(Math.random()*messages.length)]+"”");
setText("#member-day-leader","Loading today’s No. 1…");
setText("#friends-nav-count","(Friends unavailable)");
setText("#friends-menu-count","Friends unavailable");
setText("#inbox-count","(—)");
setText("#inbox-menu-count","[Inbox unavailable]");
setText("#users-count","Loading…");setText("#staff-count","Loading…");setText("#vip-count","Loading…");
const {data:sessionData,error:sessionError}=await supabase.auth.getSession();
const session=sessionData?.session;
if(sessionError||!session){window.location.replace("index.html");throw new Error("A valid YarnHub sign-in is required.");}
mountShoutNotifications(supabase,session).catch(error=>console.warn("YarnHub notifications did not load:",error));
async function rankPulse(){if(document.visibilityState==="visible"){const {error}=await supabase.rpc("yarnhub_rank_heartbeat");if(error)console.warn("YarnHub rank heartbeat:",error.message);}}
rankPulse().catch(error=>console.warn("YarnHub rank heartbeat failed:",error));
setInterval(()=>rankPulse().catch(error=>console.warn("YarnHub rank heartbeat failed:",error)),60000);
document.addEventListener("visibilitychange",()=>{if(document.visibilityState==="visible")rankPulse().catch(error=>console.warn("YarnHub rank heartbeat failed:",error));});
async function loadProfile(){
 const {data:profile,error:profileError}=await supabase.from("profiles").select("username,display_name,country").eq("id",session.user.id).single();
if(profileError||!profile){
 setText("#member-greeting","Welcome to YarnHub");
 setText("#member-country","We couldn't load your member details. Please refresh or sign in again.");
 console.error("YarnHub profile load failed:",profileError);
}else{
 const hour=new Date().getHours();
 const greetingLine=hour>=22||hour<5?"You night owl!":hour<12?"Good morning!":hour<17?"Good afternoon!":"Good evening!";
 const greeting=$("#member-greeting");
 if(greeting){
  greeting.replaceChildren(document.createTextNode(greetingLine+" "));
  const link=document.createElement("a");link.className="greeting-profile-link";link.href="profile.html?username="+encodeURIComponent(profile.username);link.textContent=profile.display_name||profile.username;
  greeting.append(link,document.createTextNode("!"));
 }
 setText("#member-country","@"+profile.username+(profile.country?" · "+profile.country:""));
}

}
async function loadInbox(){
 const {count,error}=await supabase.from("messages").select("id",{count:"exact",head:true}).neq("sender_id",session.user.id).is("read_at",null);
 if(error)throw error;
 const label=count?"("+count+" New)":"(0)";
 setText("#inbox-count",label);setText("#inbox-menu-count","["+(count||0)+" New Messages]");
}
async function loadFriends(){
 const {data,error}=await supabase.from("friend_requests").select("requester_id,recipient_id,status").or("requester_id.eq."+session.user.id+",recipient_id.eq."+session.user.id);
 if(error)throw error;
 const rows=data||[];
 const friends=rows.filter(x=>x.status==="accepted").length;
 const requests=rows.filter(x=>x.status==="pending"&&x.recipient_id===session.user.id).length;
 setText("#friends-nav-count","("+friends+" friends · "+requests+" requests)");
 const alert=$("#friend-request-alert");
 if(alert){alert.hidden=requests===0;setText("#friend-request-alert-count",String(requests));}
 setText("#friends-menu-count","["+friends+" friends]: "+requests+" requests");
}
async function loadStats(){
 const results=await Promise.all([
  supabase.from("profiles").select("id",{count:"exact",head:true}),
  supabase.rpc("yarnhub_list_staff_members"),
  supabase.rpc("yarnhub_list_vip_members")
 ]);
 const [users,staff,vip]=results;
 setText("#users-count",users.error?"Retry":String(users.count??0));
 setText("#staff-count",staff.error?"Retry":String(staff.data?.length??0));
 setText("#vip-count",vip.error?"Retry":String(vip.data?.length??0));
 if(users.error)console.warn("YarnHub user count:",users.error.message);
 if(staff.error)console.warn("YarnHub staff list:",staff.error.message);
 if(vip.error)console.warn("YarnHub VIP list:",vip.error.message);
}
async function loadMemberDayLeader(){
 const {data,error}=await supabase.rpc("yarnhub_get_member_day_page",{p_page:1});
 const leader=data?.[0];
 const link=$("#member-day-leader");
 if(!link)return;
 if(error||!leader?.username){
  link.textContent="No. 1 is temporarily unavailable — tap to retry";
  link.href="#member-day";
  link.onclick=event=>{event.preventDefault();link.textContent="Loading today’s No. 1…";loadMemberDayLeader();};
  if(error)console.warn("YarnHub Member of the Day:",error.message);
  return;
 }
 link.onclick=null;
 link.textContent="@"+leader.username;
 link.href="profile.html?username="+encodeURIComponent(leader.username);
 link.setAttribute("aria-label","View profile of today's number one member, "+leader.username);
}
async function loadOwnerLink(){
 const {data,error}=await supabase.rpc("yarnhub_is_platform_owner");
 if(error){console.warn("YarnHub owner check:",error.message);return;}
 if(data===true){
  const menu=$(".member-menu-list");
  if(menu&&!menu.querySelector('a[href="owner.html"]')){
   const link=document.createElement("a");link.href="owner.html";link.textContent="👑 Owner Control Panel";link.className="owner-menu-link";menu.append(link);
  }
 }
}

async function loadDashboardShouts(){
 const feed=$("#shout-feed");if(!feed)return;
 const {data,error}=await supabase.rpc("yarnhub_shout_list",{p_limit:4,p_offset:0});
 feed.replaceChildren();
 if(error){const p=document.createElement("p");p.className="empty-feed";p.textContent="Shouts are temporarily unavailable. Please refresh.";feed.append(p);console.warn("YarnHub Shouts:",error.message);return;}
 if(!data?.length){const p=document.createElement("p");p.className="empty-feed";p.textContent="No Shouts yet. Be the first to share something with YarnHub.";feed.append(p);return;}
 for(const shout of data){
  const card=document.createElement("article");card.className="shout-card";
  const meta=document.createElement("div");meta.className="shout-card-meta";
  const name=document.createElement("a");name.href="profile.html?username="+encodeURIComponent(shout.username);name.className="shout-author";name.textContent=(shout.display_name||shout.username)+" · @"+shout.username;
  const time=document.createElement("time");time.dateTime=shout.created_at;time.textContent=new Intl.DateTimeFormat("en-NG",{day:"numeric",month:"short",hour:"2-digit",minute:"2-digit",timeZone:"Africa/Lagos"}).format(new Date(shout.created_at));
  meta.append(name,time);const body=document.createElement("p");body.className="shout-card-content";body.textContent=shout.content;card.append(meta,body);feed.append(card);
 }
}

const jobs=[["profile",loadProfile],["inbox",loadInbox],["friends",loadFriends],["stats",loadStats],["member-day",loadMemberDayLeader],["owner",loadOwnerLink],["shouts",loadDashboardShouts]];
await Promise.allSettled(jobs.map(async([name,fn])=>{try{await fn();}catch(error){console.warn("YarnHub "+name+" did not load:",error.message||error);}}));
const logout=$("#logout-button");
logout?.addEventListener("click",()=>{logout.disabled=true;logout.textContent="Signing out…";window.location.assign("logout.html");});
