import {supabase} from "./yarnhub-client.js?v=20261212-shared-client";
const $=s=>document.querySelector(s);
const {data}=await supabase.auth.getSession();const session=data.session;if(!session){location.replace("index.html");throw new Error("Sign in required")}
const {data:p}=await supabase.from("profiles").select("username,display_name").eq("id",session.user.id).single();const me=p||{username:"Member"};
await supabase.rpc("yarnhub_game_enter_room",{p_room_slug:"rock-paper-scissors"});
let lastActivity=Date.now(),heartbeat,idleTicker;
const ch=supabase.channel("presence-rock-paper-scissors",{config:{presence:{key:session.user.id+"-"+Math.random().toString(36).slice(2)}}});
function markActive(){lastActivity=Date.now()}
async function track(){await ch.track({user_id:session.user.id,username:me.username,display_name:me.display_name||me.username,last_activity:new Date(lastActivity).toISOString(),seen_at:new Date().toISOString()})}
function idleText(stamp){const sec=Math.max(0,Math.floor((Date.now()-new Date(stamp||Date.now()).getTime())/1000));if(sec<60)return "Idle: "+sec+" Seconds";const min=Math.floor(sec/60),rest=sec%60;return "Idle: "+min+" Minute"+(min===1?"":"s")+(rest?" "+rest+" Seconds":"")}
function render(){const arr=Object.values(ch.presenceState()||{}).flat().filter((x,i,a)=>x.user_id&&a.findIndex(y=>y.user_id===x.user_id)===i);$("#count").textContent=arr.length;$("#people").replaceChildren();if(!arr.length){$("#people").textContent="Nobody is inside this room.";return}arr.forEach(m=>{const row=document.createElement("div");row.className="person";const a=document.createElement("a");a.textContent=m.user_id===session.user.id?(m.display_name||m.username||"You")+" (You)":m.display_name||m.username||"Member";if(m.user_id!==session.user.id)a.href="rps-member.html?user="+encodeURIComponent(m.user_id);const idle=document.createElement("span");idle.className="muted";idle.textContent=idleText(m.last_activity||m.seen_at);row.append(a,idle);$("#people").append(row)})}
ch.on("presence",{event:"sync"},render).subscribe(async s=>{if(s==="SUBSCRIBED"){await track();heartbeat=setInterval(track,10000);idleTicker=setInterval(render,1000)}});
["pointerdown","keydown","touchstart","click"].forEach(ev=>document.addEventListener(ev,markActive,{passive:true}));
document.addEventListener("visibilitychange",()=>{if(!document.hidden){markActive();track()}});
window.addEventListener("pagehide",()=>{clearInterval(heartbeat);clearInterval(idleTicker);ch.untrack();supabase.removeChannel(ch)});
