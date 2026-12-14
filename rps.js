import {supabase} from "./yarnhub-client.js?v=20261212-shared-client";
const $=s=>document.querySelector(s), room="rock-paper-scissors";let session,me,channel,poll,heartbeat,idleTicker,lastActivity=Date.now();
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const fmt=n=>Number(n||0).toLocaleString();
async function init(){const {data}=await supabase.auth.getSession();session=data.session;if(!session){location.replace("index.html");return}
 const {data:p}=await supabase.from("profiles").select("username,display_name").eq("id",session.user.id).single();me=p||{username:"Member"};const staffCheck=await supabase.rpc("yarnhub_is_support_staff");if(!staffCheck.error&&staffCheck.data){const link=document.querySelector("#staffReportsLink");if(link)link.hidden=false;}
 const {error}=await supabase.rpc("yarnhub_game_enter_room",{p_room_slug:room});if(error){alert(error.message);return}
 channel=supabase.channel("presence-"+room,{config:{presence:{key:session.user.id}}});
 channel.on("presence",{event:"sync"},renderMembers).subscribe(async status=>{if(status==="SUBSCRIBED"){await track();setInterval(track,10000)}});
 await Promise.all([loadBalance(),loadFeed(),loadChallenges()]);
 supabase.channel("rps-room-feed").on("postgres_changes",{event:"INSERT",schema:"public",table:"game_room_messages",filter:"room_slug=eq."+room},()=>loadFeed()).subscribe();
 poll=setInterval(()=>{loadChallenges();loadBalance()},2500);
}
function markActive(){lastActivity=Date.now()}
async function track(){if(channel)await channel.track({user_id:session.user.id,username:me.username,display_name:me.display_name||me.username,last_activity:new Date(lastActivity).toISOString(),seen_at:new Date().toISOString()})}
function idleText(stamp){const sec=Math.max(0,Math.floor((Date.now()-new Date(stamp||Date.now()).getTime())/1000));if(sec<60)return "Idle: "+sec+" Seconds";const min=Math.floor(sec/60),rest=sec%60;return "Idle: "+min+" Minute"+(min===1?"":"s")+(rest?" "+rest+" Seconds":"")}
["pointerdown","keydown","touchstart","click"].forEach(ev=>document.addEventListener(ev,markActive,{passive:true}));
document.addEventListener("visibilitychange",()=>{if(!document.hidden){markActive();track()}});

function renderMembers(){const state=channel?.presenceState()||{},list=Object.values(state).flat().filter((x,i,a)=>x.user_id&&a.findIndex(y=>y.user_id===x.user_id)===i);$("#onlineCount").textContent=list.length;const box=$("#members");box.replaceChildren();if(!list.length){box.textContent="Nobody is inside yet.";return}list.forEach(m=>{const row=document.createElement("div");row.className="member";const a=document.createElement("a");a.textContent=m.user_id===session.user.id?(m.display_name||m.username||"You")+" (You)":m.display_name||m.username||"Member";if(m.user_id!==session.user.id)a.href="rps-member.html?user="+encodeURIComponent(m.user_id);const small=document.createElement("span");small.className="sub";small.textContent=idleText(m.last_activity||m.seen_at);row.append(a,small);box.append(row)})}
