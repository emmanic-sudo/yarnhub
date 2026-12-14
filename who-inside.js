import { supabase } from "./yarnhub-client.js?v=20261214-nickname-colors";
const $=s=>document.querySelector(s);
const params=new URLSearchParams(location.search);
const room=params.get("room");
const names={"jack-n-mate":"Jack n Mate","online-cricket":"Online Cricket","yarnhub-poker":"YarnHub Poker"};
if(!names[room])location.replace("chat-lobby.html");
$("#inside-room").textContent=names[room]||"Game Room";
$("#inside-back").href=room==="jack-n-mate"?"chat.html":room==="online-cricket"?"chat-cricket.html":"chat-poker.html";
const {data:{session}}=await supabase.auth.getSession();
if(!session){location.replace("index.html");throw new Error("Sign in required");}
const nicknameColors=new Map();
async function loadNicknameColors(ids){if(!ids.length)return;const {data,error}=await supabase.rpc("yarnhub_get_nickname_colors",{p_user_ids:ids});if(!error){nicknameColors.clear();(data||[]).forEach(x=>nicknameColors.set(x.user_id,x.nickname_color));}}
const channel=supabase.channel("presence-"+room,{config:{presence:{key:session.user.id}}});
channel.on("presence",{event:"sync"},render).subscribe(async status=>{
 if(status==="SUBSCRIBED"){
  const {data:me}=await supabase.from("profiles").select("username,display_name").eq("id",session.user.id).single();
  const {data:myRole}=await supabase.rpc("yarnhub_get_my_chat_role");
  const role=typeof myRole==="string"?myRole:(myRole?.role||"member");
  await channel.track({user_id:session.user.id,username:me?.username||"member",display_name:me?.display_name||me?.username||"Member",role});
 }
});
async function render(){
 const state=channel.presenceState()||{};
 const members=Object.values(state).flat().filter((m,i,a)=>m.user_id&&a.findIndex(x=>x.user_id===m.user_id)===i);
 $("#inside-count").textContent=members.length+" member"+(members.length===1?"":"s")+" online";
 await loadNicknameColors(members.map(m=>m.user_id));
 const list=$("#inside-list");list.replaceChildren();
 if(!members.length){const p=document.createElement("p");p.className="inside-empty";p.textContent="Nobody is inside this room right now.";list.append(p);return;}
 members.sort((a,b)=>(a.display_name||a.username||"").localeCompare(b.display_name||b.username||""));
 members.forEach(m=>{
  const row=document.createElement("div");row.className="inside-person";
  const avatar=document.createElement("div");avatar.className="inside-avatar";avatar.textContent=(m.display_name||m.username||"M").trim().charAt(0).toUpperCase();
  const info=document.createElement("div");const name=document.createElement("a");name.className="inside-name";name.textContent=m.display_name||m.username||"Member";name.style.color=nicknameColors.get(m.user_id)||"#e8c36e";name.style.textDecoration="none";if(room==="jack-n-mate")name.href="jackmate-member.html?user="+encodeURIComponent(m.user_id);
  const role=document.createElement("div");role.className="inside-role";role.textContent=String(m.role||"member").toUpperCase();
  info.append(name,role);row.append(avatar,info);list.append(row);
 });
}
window.addEventListener("pagehide",()=>supabase.removeChannel(channel));
