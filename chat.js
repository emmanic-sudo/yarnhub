import { supabase } from "./yarnhub-client.js?v=20261214-nickname-colors";

const $=s=>document.querySelector(s);
const roomSlug=document.body.dataset.room||"jack-n-mate";
let session,profile,role="member",chatChannel,presenceChannel,roomMessages=[],roundPoll,clockPoll,activeEndsAt=null,lastSettledRound="",presenceHeartbeat,lastActivity=Date.now();
let knownPresenceIds=null,nicknameColors=new Map();
const roomPresenceCache=new Map();
async function loadNicknameColors(ids){const list=[...new Set((ids||[]).filter(Boolean))];if(!list.length)return;const {data,error}=await supabase.rpc("yarnhub_get_nickname_colors",{p_user_ids:list});if(!error)(data||[]).forEach(x=>nicknameColors.set(x.user_id,x.nickname_color));}
let lastJackmateStatus=null;
let lastObservedRoundId=null;
const fmt=n=>Number(n||0).toLocaleString();
const escapeHtml=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function setStatus(text,error=false){const el=$("#chat-connection");if(!el)return;el.textContent=text;el.classList.toggle("is-error",error);}
function ensureStickerStyles(){
 if(document.getElementById("yh-sticker-styles"))return;
 const style=document.createElement("style");style.id="yh-sticker-styles";
 style.textContent=`.yh-sticker-announcement{display:flex;align-items:center;gap:10px;padding:11px 10px;border:1px solid #55734c;border-radius:12px;background:linear-gradient(115deg,#183b2a,#10251b 72%);box-shadow:inset 0 0 0 1px #e8c36e22;animation:yhStickerIn .35s ease-out}
.yh-sticker-art{width:52px;height:52px;flex:0 0 52px;display:grid;place-items:center;border-radius:14px;background:linear-gradient(145deg,#e8c36e,#a77b2e);border:2px solid #f7dfa0;box-shadow:0 3px 10px #0004}
.yh-sticker-art svg{width:42px;height:42px;display:block}
.yh-sticker-copy{min-width:0;flex:1}.yh-sticker-kicker{display:block;color:#e8c36e;font-size:9px;font-weight:950;letter-spacing:.13em;text-transform:uppercase}
.yh-sticker-title{display:block;margin-top:2px;color:#fff;font-size:14px;font-weight:950;line-height:1.2;overflow-wrap:anywhere}
.yh-sticker-sub{display:block;margin-top:3px;color:#d5e3d7;font-size:11px;line-height:1.35}
.yh-sticker-tail{font-size:22px;flex:0 0 auto}
.yh-sticker-announcement.winner{border-color:#c6a34f;background:linear-gradient(115deg,#3a321a,#172a1e 72%)}
.yh-sticker-announcement.winner .yh-sticker-art{background:linear-gradient(145deg,#f4d77f,#bb8c36)}
@keyframes yhStickerIn{from{opacity:0;transform:translateY(8px) scale(.98)}to{opacity:1;transform:translateY(0) scale(1)}}
@media(prefers-reduced-motion:reduce){.yh-sticker-announcement{animation:none}}`;
 document.head.append(style);
}
function roleGreeting(member){
 const r=String(member.role||"member").toLowerCase();
 if(r.includes("owner"))return {label:"OWNER",title:"Welcome, Owner!",icon:"crown",tail:"👑"};
 if(r.includes("admin"))return {label:"ADMIN",title:"Welcome, Admin!",icon:"shield",tail:"🛡️"};
 if(r.includes("moderator")||r==="mod")return {label:"MODERATOR",title:"Welcome, Moderator!",icon:"star",tail:"⭐"};
 return {label:"NEW ARRIVAL",title:"Welcome to the room!",icon:"wave",tail:"🎉"};
}
function stickerSvg(kind){
 const paths={
 crown:'<path d="M8 17h32l-3-19-9 9-6-13-6 13-9-9z" fill="#fff2b8" stroke="#755018" stroke-width="2.5" stroke-linejoin="round"/><path d="M11 21h26v5H11z" fill="#fff" stroke="#755018" stroke-width="2"/>',
 shield:'<path d="M24 4 40 10v12c0 10-7 16-16 21C15 38 8 32 8 22V10z" fill="#f5f8ed" stroke="#28543b" stroke-width="3"/><path d="m16 24 5 5 11-12" fill="none" stroke="#b58a35" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>',
 star:'<path d="m24 3 6 14 15 1-11 10 3 15-13-8-13 8 3-15L3 18l15-1z" fill="#fff3b9" stroke="#79591e" stroke-width="2.5" stroke-linejoin="round"/>',
 wave:'<circle cx="24" cy="24" r="19" fill="#fff4c6" stroke="#79591e" stroke-width="2.5"/><path d="M14 26q5 8 10 0t10 0" fill="none" stroke="#39734a" stroke-width="3.5" stroke-linecap="round"/><circle cx="17" cy="17" r="2" fill="#513d1d"/><circle cx="31" cy="17" r="2" fill="#513d1d"/>'
 };
 return '<svg viewBox="0 0 48 48" role="img" aria-label="YarnHub welcome sticker">'+(paths[kind]||paths.wave)+'</svg>';
}
function appendStickerAnnouncement({name,title,subtitle="",kind="wave",tail="🎉",winner=false}){
 ensureStickerStyles();
 const box=$("#room-messages");if(!box)return;
 if(box.querySelector(".jm-empty"))box.replaceChildren();
 const card=document.createElement("article");card.className="yh-sticker-announcement"+(winner?" winner":"");
 const art=document.createElement("div");art.className="yh-sticker-art";art.innerHTML=stickerSvg(kind);
 const copy=document.createElement("div");copy.className="yh-sticker-copy";
 const kicker=document.createElement("span");kicker.className="yh-sticker-kicker";kicker.textContent=winner?"GAME RESULT":"YARNHUB ROOM";
 const heading=document.createElement("strong");heading.className="yh-sticker-title";heading.textContent=winner?title:(name+" — "+title);
 const sub=document.createElement("span");sub.className="yh-sticker-sub";sub.textContent=subtitle;
 copy.append(kicker,heading);if(subtitle)copy.append(sub);
 const badge=document.createElement("span");badge.className="yh-sticker-tail";badge.textContent=tail;
 card.append(art,copy,badge);box.append(card);box.scrollTop=box.scrollHeight;
}
function notice(text){const p=document.createElement("p");p.className="jm-empty";p.textContent=text;$("#room-messages").replaceChildren(p);}
async function init(){
 const {data,error}=await supabase.auth.getSession();session=data?.session;
 if(error||!session){location.replace("index.html");return;}
 const {data:me}=await supabase.from("profiles").select("username,display_name").eq("id",session.user.id).single();
 profile=me||{username:"member",display_name:"Member"};
 const {data:myRole}=await supabase.rpc("yarnhub_get_my_chat_role");role=typeof myRole==="string"?myRole:(myRole?.role||"member");
 await enterRoom();
}
async function enterRoom(){
 setStatus("Connecting…");
 const {error}=await supabase.rpc("yarnhub_game_enter_room",{p_room_slug:roomSlug});
 if(error){setStatus("Room unavailable",true);notice(error.message);return;}
 await loadMessages();
 chatChannel=supabase.channel("game-room-messages-"+roomSlug)
  .on("postgres_changes",{event:"INSERT",schema:"public",table:"game_room_messages",filter:"room_slug=eq."+roomSlug},async payload=>{
   if(new Date(payload.new.expires_at).getTime()>Date.now()){await loadNicknameColors([payload.new.user_id]);appendMessage(payload.new);}
  }).subscribe(status=>setStatus(status==="SUBSCRIBED"?"Live chat":status,status==="CHANNEL_ERROR"));
 presenceChannel=supabase.channel("presence-"+roomSlug,{config:{presence:{key:session.user.id}}});
 presenceChannel.on("presence",{event:"sync"},handlePresenceSync).subscribe(async status=>{
  if(status==="SUBSCRIBED"){
   await presenceChannel.track({user_id:session.user.id,username:profile.username,display_name:profile.display_name,role,last_activity:new Date(lastActivity).toISOString(),seen_at:new Date().toISOString()});
   presenceHeartbeat=setInterval(()=>presenceChannel.track({user_id:session.user.id,username:profile.username,display_name:profile.display_name,role,last_activity:new Date(lastActivity).toISOString(),seen_at:new Date().toISOString()}),10000);
   renderPresence();
  }
 });
 await loadCreditBalance();
 await loadJackmateState();
 startJackmatePolling();
}
async function loadMessages(){
 const {data,error}=await supabase.from("game_room_messages")
  .select("id,room_slug,user_id,author_name,body,is_system,system_kind,created_at,expires_at")
  .eq("room_slug",roomSlug).gt("expires_at",new Date().toISOString())
  .order("created_at",{ascending:true}).limit(60);
 if(error){notice("Could not load room messages.");console.warn(error);return;}
 $("#room-messages").replaceChildren();roomMessages=[];await loadNicknameColors((data||[]).map(x=>x.user_id));(data||[]).forEach(appendMessage);
}
function appendMessage(m){
 if(m.room_slug!==roomSlug||new Date(m.expires_at).getTime()<=Date.now())return;
 if(roomMessages.some(x=>String(x.id)===String(m.id)))return;
 roomMessages.push(m);roomMessages=roomMessages.filter(x=>new Date(x.expires_at).getTime()>Date.now()).slice(-80);
 const box=$("#room-messages");if(box.querySelector(".jm-empty"))box.replaceChildren();
 const el=document.createElement("article");el.className="jm-message"+(m.is_system?" system":"");
 const head=document.createElement("div");head.className="jm-message-head";
 const name=document.createElement("strong");name.textContent=m.is_system?"*System*":m.author_name||"Member";if(m.user_id&&nicknameColors.has(m.user_id))name.style.color=nicknameColors.get(m.user_id);
 const time=document.createElement("time");time.textContent=new Date(m.created_at).toLocaleTimeString([],{hour:"2-digit",minute:"2-digit"});
 head.append(name,time);const body=document.createElement("p");body.textContent=m.body||"";
 el.append(head,body);box.append(el);box.scrollTop=box.scrollHeight;
}
function handlePresenceSync(){
 const state=presenceChannel?.presenceState()||{};
 const members=Object.values(state).flat().filter((v,i,a)=>a.findIndex(x=>x.user_id===v.user_id)===i);
 const ids=new Set(members.map(m=>m.user_id).filter(Boolean));
 if(knownPresenceIds===null){
  knownPresenceIds=ids;
  const self=members.find(m=>m.user_id===session?.user?.id);
  if(self)maybeWelcome(self);
 }else{
  members.filter(m=>m.user_id&&!knownPresenceIds.has(m.user_id)).forEach(m=>maybeWelcome(m));
  knownPresenceIds=ids;
 }
 renderPresence();
}
function appendPlainRoomLine(text,system=false){
 const box=$("#room-messages");if(!box)return;
 if(box.querySelector(".jm-empty"))box.replaceChildren();
 const el=document.createElement("article");el.className="jm-message"+(system?" system":"");
 const body=document.createElement("p");body.textContent=text;el.append(body);box.append(el);box.scrollTop=box.scrollHeight;
}
function maybeWelcome(member){
 const key="yh-room-welcome:"+roomSlug+":"+member.user_id;
 const last=Number(localStorage.getItem(key)||0),now=Date.now();
 if(last&&now-last<3600000)return;
 localStorage.setItem(key,String(now));
 const username=member.username||member.display_name||"Member";
 appendPlainRoomLine("».hai. "+username+" Welcome to CL Chat room .hug.");
}
function markRoomActivity(){lastActivity=Date.now();}
["pointerdown","keydown","touchstart","click"].forEach(eventName=>document.addEventListener(eventName,markRoomActivity,{passive:true}));
document.addEventListener("visibilitychange",()=>{if(!document.hidden){markRoomActivity();if(presenceChannel)presenceChannel.track({user_id:session.user.id,username:profile.username,display_name:profile.display_name,role,last_activity:new Date(lastActivity).toISOString(),seen_at:new Date().toISOString()});}});
function renderPresence(){
 const state=presenceChannel?.presenceState()||{};
 const liveMembers=Object.values(state).flat().filter((v,i,a)=>a.findIndex(x=>x.user_id===v.user_id)===i);
 const now=Date.now();
 liveMembers.forEach(member=>{
  if(!member.user_id)return;
  const seenAt=Date.parse(member.seen_at||"")||now;
  roomPresenceCache.set(member.user_id,{...member,seen_at:new Date(seenAt).toISOString()});
 });
 for(const [id,member] of roomPresenceCache){
  if(now-(Date.parse(member.seen_at)||0)>=300000)roomPresenceCache.delete(id);
 }
 const members=[...roomPresenceCache.values()];
 $("#room-online-count").textContent=members.length+" online";
 const list=$("#room-members");if(!list)return;list.replaceChildren();
 if(!members.length){list.textContent="No one else is here yet.";return;}
 loadNicknameColors(members.map(m=>m.user_id)).then(()=>{members.forEach(m=>{const chip=document.createElement("span");chip.className="jm-member-chip";chip.textContent=m.display_name||m.username;if(nicknameColors.has(m.user_id))chip.style.color=nicknameColors.get(m.user_id);list.append(chip);});});
}
setInterval(renderPresence,10000);
$("#room-chat-form")?.addEventListener("submit",async e=>{
 e.preventDefault();const input=$("#room-chat-input"),body=input.value.trim();if(!body)return;
 const btn=e.submitter;btn.disabled=true;
 const {error}=await supabase.from("game_room_messages").insert({
  room_slug:roomSlug,user_id:session.user.id,author_name:profile.display_name||profile.username,body
 });
 if(error)setStatus(error.message,true);else input.value="";
 btn.disabled=false;input.focus();
});
$("#room-write")?.addEventListener("click",()=>{$("#room-chat-input").focus();$("#room-chat-input").scrollIntoView({behavior:"smooth",block:"center"});});
$("#room-refresh")?.addEventListener("click",async()=>{
 const btn=$("#room-refresh");btn.disabled=true;
 await Promise.all([loadMessages(),loadCreditBalance(),loadJackmateState()]);
 btn.disabled=false;
});
$("#room-options-toggle")?.addEventListener("click",()=>{
 const panel=$("#room-chat-options"),open=panel.hidden;panel.hidden=!open;
 $("#room-options-toggle").setAttribute("aria-expanded",String(open));
});
$("#room-toggle-feed")?.addEventListener("click",()=>{
 const wrap=$("#room-messages-wrap");wrap.hidden=!wrap.hidden;
 $("#room-toggle-feed").textContent=wrap.hidden?"Show messages":"Hide messages";
});
$("#room-toggle-members")?.addEventListener("click",()=>{
 const wrap=$("#room-members-wrap");wrap.hidden=!wrap.hidden;
 $("#room-toggle-members").textContent=wrap.hidden?"Show who's inside":"Hide who's inside";
});
async function loadCreditBalance(){
 if(!$("#game-credit-balance"))return;
 const {data,error}=await supabase.rpc("yarnhub_get_bonus_status",{p_user_id:session.user.id});
 if(error){$("#game-credit-balance").textContent="Unavailable";return;}
 $("#game-credit-balance").textContent=fmt(data?.[0]?.balance)+" Credits";
}
async function jackmateAction(fn,args={}){
 const {data,error}=await supabase.rpc(fn,args);if(error)throw error;return data;
}
function startJackmatePolling(){
 if(!$("#jackmate-status"))return;
 stopJackmatePolling();
 roundPoll=setInterval(()=>loadJackmateState().catch(console.warn),1800);
 clockPoll=setInterval(renderClock,200);
}
function stopJackmatePolling(){if(roundPoll)clearInterval(roundPoll);if(clockPoll)clearInterval(clockPoll);roundPoll=null;clockPoll=null;}
function remainingSeconds(){return activeEndsAt?Math.max(0,Math.ceil((activeEndsAt-Date.now())/1000)):0;}
function renderClock(){
 const open=$("#jackmate-status").dataset.open==="true";
 const remaining=remainingSeconds();
 const clock=open?(String(Math.floor(remaining/60)).padStart(2,"0")+":"+String(remaining%60).padStart(2,"0")):($("#jackmate-status").textContent==="No active game"?"01:00":"00:00");
 $("#jackmate-timer").textContent=clock;
 if(open&&$("#jackmate-join").dataset.joined!=="true")$("#jackmate-join").disabled=remaining<=0;
 if(open&&$("#jackmate-active-join"))$("#jackmate-active-join").disabled=$("#jackmate-active-join").textContent==="You're In"||remaining<=0;
 if(open&&$("#jackmate-join").dataset.joined){
  const count=Number($("#jackmate-card-count").dataset.count||0);
  $("#jackmate-pick").disabled=remaining<=0||count>=2;
 }
}
async function joinJackmate(){
 const btn=$("#jackmate-join"),activeBtn=$("#jackmate-active-join");btn.disabled=true;if(activeBtn)activeBtn.disabled=true;
 try{
  const current=await jackmateAction("yarnhub_jackmate_state");
  const isOpen=current?.status==="open"&&new Date(current.ends_at).getTime()>Date.now();
  if(isOpen&&(current.players||[]).some(p=>p.username===profile.username)){
   $("#jackmate-pick-hint").textContent="You are already in this game. Your first card was issued automatically.";
   await loadJackmateState();return;
  }
  const bet=isOpen?Number(current.bet):Number($("#jackmate-bet").value);
  if(!Number.isInteger(bet)||bet<200||bet>50000){
   alert("Choose a card price between 200 and 50,000 Credits.");return;
  }
  $("#jackmate-bet").value=String(bet);
  const systemEnabled=!isOpen&&$("#jackmate-system-enabled").checked;
  const result=await jackmateAction("yarnhub_jackmate_join",{p_bet:bet,p_system_enabled:systemEnabled});
  await Promise.all([loadCreditBalance(),loadJackmateState()]);
  $("#jackmate-pick-hint").textContent="Your first card has been picked automatically and is private.";
 }catch(e){alert(e.message||"Could not start or join this game.");}
 finally{await loadJackmateState();}
}
$("#jackmate-join")?.addEventListener("click",joinJackmate);
$("#jackmate-active-join")?.addEventListener("click",joinJackmate);
$("#jackmate-pick")?.addEventListener("click",async()=>{
 const btn=$("#jackmate-pick");btn.disabled=true;
 try{
  const result=await jackmateAction("yarnhub_jackmate_pick");
  await Promise.all([loadCreditBalance(),loadJackmateState()]);
  $("#jackmate-pick-hint").textContent="Your second card was picked privately. "+fmt(result.card_cost)+" Credits deducted.";
 }catch(e){alert(e.message||"Could not pick your second card.");}
 finally{await loadJackmateState();}
});
async function loadJackmateState(){
 if(!$("#jackmate-status"))return;
 let state;try{state=await jackmateAction("yarnhub_jackmate_state");}catch(e){console.warn(e);return;}
 const hasRound=!!state?.round_id;
 if(!hasRound){
  $("#jackmate-start-controls").hidden=false;
  $("#jackmate-system-option").hidden=false;
  $("#jackmate-active-controls").hidden=true;
  activeEndsAt=null;
  $("#jackmate-status").textContent="No active game";$("#jackmate-status").dataset.open="false";
  $("#jackmate-timer").textContent="01:00";$("#jackmate-current-bet").textContent="—";
  $("#jackmate-pot").textContent="0";$("#jackmate-player-count").textContent="0";
  $("#jackmate-players").innerHTML='<p class="jm-empty">No game yet. Start one to play.</p>';
  $("#jackmate-bet").disabled=false;
  $("#jackmate-join").textContent="Start Game";$("#jackmate-join").disabled=false;$("#jackmate-join").dataset.joined="false";
  $("#jackmate-pick").disabled=true;$("#jackmate-pick").textContent="Pick Second Card";
  $("#jackmate-pick-hint").textContent="Choose your card price and start a game.";
  $("#jackmate-card-count").textContent="0 / 2 cards";$("#jackmate-card-count").dataset.count="0";
  $("#jackmate-my-cards").textContent="";
  return;
 }
 const players=state.players||[];
 const isOpen=state.status==="open";
 if(lastObservedRoundId!==state.round_id){lastObservedRoundId=state.round_id;lastJackmateStatus=isOpen?"open":"settled";}
 else if(lastJackmateStatus==="open"&&!isOpen){
  const winner=players.find(p=>p.is_winner);
  const issued=players.reduce((sum,p)=>sum+Number(p.card_count||0),0);
  const winningCard=state.best_card??winner?.score??"—";
  if(winner){
   const winnerName=winner.username||winner.display_name||"Winner";
   appendPlainRoomLine("*System* »Totally "+players.length+" Players Joined the Game and "+issued+" Cards issued. Max Valued Wining Card is "+winningCard+" .Winner is "+winnerName+" with "+fmt(state.pot)+" credits .congratz !! .cheers.",true);
  }else{
   appendPlainRoomLine("*System* »Totally "+players.length+" Players Joined the Game and "+issued+" Cards issued. No winning card was recorded .cheers.",true);
  }
  lastJackmateStatus="settled";
 }
 $("#jackmate-start-controls").hidden=isOpen;
 $("#jackmate-system-option").hidden=isOpen;
 $("#jackmate-active-controls").hidden=!isOpen;
 activeEndsAt=isOpen?new Date(state.ends_at).getTime():null;
 const remaining=remainingSeconds();
 const mine=players.find(p=>p.username===profile.username);
 const joined=isOpen&&!!mine;
 const starter=players[0]?.display_name||players[0]?.username||"A member";
 $("#jackmate-active-message").textContent=starter+" Started the game. one card for "+fmt(state.bet)+" credits";
 $("#jackmate-active-join").textContent=joined?"You're In":"» Take a Card (Cost "+fmt(state.bet)+" credits)";
 $("#jackmate-active-join").disabled=joined||(isOpen&&remaining<=0);
 $("#jackmate-status").textContent=isOpen?"Game in progress":"Game complete";
 $("#jackmate-status").dataset.open=String(isOpen);
 $("#jackmate-current-bet").textContent=fmt(state.bet)+" Credits";
 $("#jackmate-pot").textContent=fmt(state.pot)+" Credits";
 $("#jackmate-player-count").textContent=String(state.player_count??players.length);
 if(isOpen){$("#jackmate-bet").value=String(state.bet);}
 $("#jackmate-bet").disabled=isOpen;
 $("#jackmate-bet-limit").textContent=isOpen?"This game's card price is fixed until it ends.":"Choose 200–50,000 Credits per card.";
 $("#jackmate-join").dataset.joined=String(joined);
 $("#jackmate-join").textContent=joined?"You're In":(isOpen?"Take a Card · "+fmt(state.bet):"Start the Game");
 $("#jackmate-join").disabled=joined||(isOpen&&remaining<=0);
 $("#jackmate-players").replaceChildren();
 players.forEach(p=>{
  const chip=document.createElement("div");chip.className="jm-player"+(p.is_winner?" winner":"");
  const name=document.createElement("span");name.textContent=p.username===profile.username?"You":(p.display_name||p.username);
  const count=document.createElement("b");count.textContent=p.is_system?"SYSTEM":p.card_count+"/2";
  chip.append(name,count);
  if(!isOpen&&p.is_winner){const win=document.createElement("b");win.textContent="🏆";chip.append(win);}
  if(!isOpen&&p.score!==null&&p.score!==undefined){const score=document.createElement("b");score.textContent=String(p.score);chip.append(score);}
  $("#jackmate-players").append(chip);
 });
 if(!players.length)$("#jackmate-players").innerHTML='<p class="jm-empty">Waiting for players…</p>';
 const cards=mine?.cards||[];
 $("#jackmate-card-count").textContent=(mine?.card_count||0)+" / 2 cards";
 $("#jackmate-card-count").dataset.count=String(mine?.card_count||0);
 $("#jackmate-my-cards").textContent=cards.length?"Your private card"+(cards.length>1?"s":"")+": "+cards.join(" · "):"";
 $("#jackmate-pick").textContent=(mine?.card_count||0)===1?"🎴 Second Card · "+fmt(state.bet):"Second Card Picked";
 $("#jackmate-pick").disabled=!isOpen||!joined||remaining<=0||(mine?.card_count||0)>=2;
 if(!isOpen){
  const winner=players.find(p=>p.is_winner);
  $("#jackmate-pick-hint").textContent=winner
   ?"🏆 Winner: "+(winner.display_name||winner.username)+" · Highest card "+state.best_card+"."
   :"Game complete. No card winner.";
  $("#jackmate-pick").disabled=true;
  $("#jackmate-join").disabled=false;
  if(lastSettledRound!==state.round_id){lastSettledRound=state.round_id;await loadCreditBalance();}
 }else if(!joined){
  $("#jackmate-pick-hint").textContent="Game is live. Join before the timer reaches zero. Your first card is automatic.";
 }else if((mine?.card_count||0)>=2){
  $("#jackmate-pick-hint").textContent="You have used both card picks. Keep your numbers secret!";
 }else{
  $("#jackmate-pick-hint").textContent="Your first card is private. You can choose one more card before time runs out.";
 }
 renderClock();
}
window.addEventListener("pagehide",()=>{if(presenceHeartbeat)clearInterval(presenceHeartbeat);if(presenceChannel)supabase.removeChannel(presenceChannel);if(chatChannel)supabase.removeChannel(chatChannel);stopJackmatePolling();});
init().catch(error=>{console.error(error);setStatus("Unable to load",true);});
