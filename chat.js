import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
const supabase=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
const $=s=>document.querySelector(s);
const rooms={
 "jack-n-mate":{title:"Jack n Mate",subtitle:"Pick one or two cards. Highest individual card wins."},
 "online-cricket":{title:"Online Cricket",subtitle:"Six-ball cricket challenges with friends."},
 "yarnhub-poker":{title:"YarnHub Poker",subtitle:"Draw a card against YarnHub System."}
};
let session,profile,role="member",isVip=false,maxJackmateBet=50000,currentRoom=document.body.dataset.room||new URLSearchParams(location.search).get("room")||"jack-n-mate",chatChannel,presenceChannel,roomMessages=[],roundTimer,roundPoll,ownCards=[],lastSettledRound="";
const fmt=n=>Number(n||0).toLocaleString();
setInterval(()=>{const now=Date.now();roomMessages=roomMessages.filter(m=>new Date(m.expires_at).getTime()>now);document.querySelectorAll(".room-message[data-expires-at]").forEach(el=>{if(new Date(el.dataset.expiresAt).getTime()<=now)el.remove();});},5000);
const escapeHtml=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function setStatus(text,error=false){const el=$("#chat-connection");el.textContent=text;el.classList.toggle("is-error",error);}
async function init(){
 const {data,error}=await supabase.auth.getSession();session=data?.session;
 if(error||!session){location.replace("index.html");return;}
 const {data:me}=await supabase.from("profiles").select("username,display_name").eq("id",session.user.id).single();
 profile=me||{username:"member",display_name:"Member"};
 const {data:myRole}=await supabase.rpc("yarnhub_get_my_chat_role");role=myRole||"member";
 const {data:vipStatus,error:vipError}=await supabase.rpc("yarnhub_get_my_vip_status");
 if(!vipError){isVip=!!vipStatus?.[0]?.is_vip;maxJackmateBet=isVip?100000:50000;}
 $("#jackmate-bet").min="200";$("#jackmate-bet").max=String(maxJackmateBet);
 $("#jackmate-bet-limit").textContent="Minimum 200 Credits · Maximum "+fmt(maxJackmateBet)+" Credits"+(isVip?" (VIP)":" (Non-VIP)");
 if(!rooms[currentRoom])currentRoom="jack-n-mate";
 await enterRoom(currentRoom);
}
async function enterRoom(slug){
 currentRoom=slug;
 document.querySelectorAll(".game-room-choice").forEach(b=>b.classList.toggle("active",b.dataset.room===slug));
 $("#room-title").textContent=rooms[slug].title;$("#room-subtitle").textContent=rooms[slug].subtitle;
 $("#jackmate-game").hidden=slug!=="jack-n-mate";
 $("#cricket-info").hidden=slug!=="online-cricket";$("#poker-info").hidden=slug!=="yarnhub-poker";
 if(chatChannel){await supabase.removeChannel(chatChannel);chatChannel=null;}
 if(presenceChannel){await supabase.removeChannel(presenceChannel);presenceChannel=null;}
 setStatus("Connecting…");$("#room-messages").replaceChildren();
 const {error}=await supabase.rpc("yarnhub_game_enter_room",{p_room_slug:slug});
 if(error){setStatus("Room unavailable",true);addLocalNotice(error.message);return;}
 await loadMessages();
 chatChannel=supabase.channel("game-room-messages-"+slug).on("postgres_changes",{event:"INSERT",schema:"public",table:"game_room_messages",filter:"room_slug=eq."+slug},payload=>{if(new Date(payload.new.expires_at).getTime()>Date.now())appendMessage(payload.new);}).subscribe(status=>setStatus(status==="SUBSCRIBED"?"Live chat":status,status==="CHANNEL_ERROR"));
 presenceChannel=supabase.channel("presence-"+slug,{config:{presence:{key:session.user.id}}});
 presenceChannel.on("presence",{event:"sync"},renderPresence).subscribe(async status=>{if(status==="SUBSCRIBED"){await presenceChannel.track({user_id:session.user.id,username:profile.username,display_name:profile.display_name,role});renderPresence();}});
 if(slug==="jack-n-mate"){await loadJackmateState();await loadCreditBalance();startJackmatePolling();}
 else stopJackmatePolling();
}
function addLocalNotice(text){const p=document.createElement("p");p.className="games-empty";p.textContent=text;$("#room-messages").replaceChildren(p);}
async function loadMessages(){
 const {data,error}=await supabase.from("game_room_messages").select("id,room_slug,user_id,author_name,body,is_system,system_kind,created_at,expires_at").eq("room_slug",currentRoom).gt("expires_at",new Date().toISOString()).order("created_at",{ascending:true}).limit(60);
 if(error){addLocalNotice("Could not load room messages.");console.warn(error);return;}
 $("#room-messages").replaceChildren();roomMessages=[];(data||[]).forEach(appendMessage);
}
function appendMessage(m){
 if(m.room_slug!==currentRoom||new Date(m.expires_at).getTime()<=Date.now())return;
 if(roomMessages.some(x=>String(x.id)===String(m.id)))return;
 roomMessages.push(m);roomMessages=roomMessages.filter(x=>new Date(x.expires_at).getTime()>Date.now()).slice(-80);
 const box=$("#room-messages");if(box.querySelector(".games-empty"))box.replaceChildren();
 const el=document.createElement("article");el.className="room-message"+(m.is_system?" system-message":"");el.dataset.expiresAt=m.expires_at;
 const head=document.createElement("div");head.className="room-message-head";
 if(m.is_system&&/YarnHub System|System bot|bot has joined/i.test(m.body||""))return;
 const name=document.createElement("strong");name.textContent=m.is_system?"YarnHub":m.author_name;
 const time=document.createElement("time");time.textContent=new Date(m.created_at).toLocaleTimeString([],{hour:"2-digit",minute:"2-digit"});
 head.append(name,time);const body=document.createElement("p");body.textContent=m.body;el.append(head,body);box.append(el);box.scrollTop=box.scrollHeight;
}
function renderPresence(){
 const state=presenceChannel?.presenceState()||{};const members=Object.values(state).flat().filter((v,i,a)=>a.findIndex(x=>x.user_id===v.user_id)===i);
 $("#room-online-count").textContent=members.length+" online";$("#count-"+currentRoom).textContent=members.length;
 const list=$("#room-members");list.replaceChildren();
 if(!members.length){list.textContent="No one else is here yet.";return;}
 members.forEach(m=>{const chip=document.createElement("span");chip.className="room-member-chip";chip.textContent=m.display_name||m.username;list.append(chip);});
}
$("#room-chat-form").addEventListener("submit",async e=>{
 e.preventDefault();const input=$("#room-chat-input"),body=input.value.trim();if(!body)return;
 const btn=e.submitter;btn.disabled=true;
 const {error}=await supabase.from("game_room_messages").insert({room_slug:currentRoom,user_id:session.user.id,author_name:profile.display_name||profile.username,body});
 if(error){setStatus(error.message,true);}else input.value="";
 btn.disabled=false;input.focus();
});
document.querySelectorAll(".game-room-choice").forEach(b=>b.addEventListener("click",()=>enterRoom(b.dataset.room)));
async function loadCreditBalance(){
 const {data,error}=await supabase.rpc("yarnhub_get_bonus_status",{p_user_id:session.user.id});
 if(error){$("#game-credit-balance").textContent="Unavailable";return;}
 $("#game-credit-balance").textContent=fmt(data?.[0]?.balance)+" Credits";
}
async function jackmateAction(fn,args={}){
 const {data,error}=await supabase.rpc(fn,args);if(error)throw error;return data;
}
async function joinJackmate(){
 const current=await jackmateAction("yarnhub_jackmate_state").catch(()=>null);
 if(current?.status==="open"&&(current.players||[]).some(p=>p.username===profile.username)){alert("You are already in this round. Pick your card below.");return;}
 if(current?.status==="open"&&current.bet)$("#jackmate-bet").value=String(current.bet);
 const bet=Number($("#jackmate-bet").value);if(!Number.isInteger(bet)||bet<200||bet>maxJackmateBet){alert("Your bet must be between 200 and "+fmt(maxJackmateBet)+" Credits"+(isVip?" for VIP members.":" for non-VIP members."));return;}
 const btn=$("#jackmate-join");btn.disabled=true;
 try{await jackmateAction("yarnhub_jackmate_join",{p_bet:bet});await loadCreditBalance();await loadJackmateState();}
 catch(e){alert(e.message||"Could not join this round.");}
 finally{btn.disabled=false;}
}
$("#jackmate-join").addEventListener("click",joinJackmate);
$("#jackmate-pick").addEventListener("click",async()=>{
 const btn=$("#jackmate-pick");btn.disabled=true;
 try{const result=await jackmateAction("yarnhub_jackmate_pick");await loadCreditBalance();await loadJackmateState();showCardToast("Your private second card is "+result.card+"! "+fmt(result.card_cost)+" Credits deducted.");}
 catch(e){alert(e.message||"Could not pick a card.");}
 finally{await loadJackmateState();btn.disabled=false;}
});
function showCardToast(text){$("#jackmate-pick-hint").textContent=text;}
function startJackmatePolling(){stopJackmatePolling();roundPoll=setInterval(()=>loadJackmateState().catch(console.warn),2000);}
function stopJackmatePolling(){if(roundPoll)clearInterval(roundPoll);if(roundTimer)clearInterval(roundTimer);roundPoll=null;roundTimer=null;}
async function loadJackmateState(){
 let state;try{state=await jackmateAction("yarnhub_jackmate_state");}catch(e){console.warn(e);return;}
 if(!state?.round_id){$("#jackmate-status").textContent="No active round";$("#jackmate-timer").textContent="—";$("#jackmate-current-bet").textContent="—";$("#jackmate-pot").textContent="0";$("#jackmate-players").innerHTML='<p class="games-empty">No players yet. Start a round to play.</p>';$("#jackmate-pick").disabled=true;return;}
 const remaining=Math.max(0,Math.ceil((new Date(state.ends_at).getTime()-Date.now())/1000));
 $("#jackmate-status").textContent=state.status==="settled"?"Round finished":"Round in progress";
 $("#jackmate-timer").textContent=remaining;$("#jackmate-current-bet").textContent=fmt(state.bet)+" Credits";$("#jackmate-pot").textContent=fmt(state.pot)+" Credits";
 const players=$("#jackmate-players");players.replaceChildren();
 (state.players||[]).forEach(p=>{
  const card=document.createElement("div");card.className="jackmate-player";
  const isOpponent=p.username==="system_1";const name=document.createElement("strong");name.textContent=isOpponent?"Opponent":(p.display_name||p.username);if(isOpponent)card.classList.add("bot-player");
  const count=document.createElement("span");count.textContent=p.card_count+" / 2 cards";
  card.append(name,count);
  if(state.status==="settled"){const score=document.createElement("b");score.textContent="Highest: "+(p.score??"—")+(p.is_winner?" 🏆":"");card.append(score);}
  else if(p.cards?.length){const mine=document.createElement("small");mine.textContent="Your cards: "+p.cards.join(", ");card.append(mine);}
  players.append(card);
 });
 const mine=(state.players||[]).find(p=>p.username===profile.username);
 ownCards=mine?.cards||[];
 $("#jackmate-card-count").textContent=(mine?.card_count||0)+" / 2 cards";
 $("#jackmate-my-cards").textContent=ownCards.length?"Your picks: "+ownCards.join(" · "):"";
 const joined=state.status==="open"&&!!mine;
 if(state.status==="open"&&!joined)$("#jackmate-bet").value=String(state.bet);
 $("#jackmate-join").textContent=joined?"Already Joined":(state.status==="open"?"Join Round":"Start New Round");
 $("#jackmate-join").disabled=joined;
 $("#jackmate-pick").disabled=state.status!=="open"||remaining<=0||!joined||(mine?.card_count||0)>=2;
 $("#jackmate-pick-hint").textContent=!joined?"Join this round to receive your private opening card.":state.status==="settled"?"Round complete. Highest individual card wins.":mine.card_count>=2?"You have used both picks.":"Your opening card is private. You can buy one more card for "+fmt(state.bet)+" Credits before the timer ends.";
 $("#jackmate-pick").textContent=(joined&&state.status==="open"&&(mine?.card_count||0)===1)?"🎴 Buy Second Card · "+fmt(state.bet)+" Credits":"🎴 Pick a Card";
 if(state.status==="settled"&&state.winner_ids?.length){$("#jackmate-pick-hint").textContent="🏆 Round winner: "+(state.players.filter(p=>p.is_winner).map(p=>p.username==="system_1"?"Opponent":(p.display_name||p.username)).join(", ")||"Winner")+" — highest single card "+state.best_card+".";}
 if(state.status==="settled"&&lastSettledRound!==state.round_id){lastSettledRound=state.round_id;await loadCreditBalance();}
}
init().catch(error=>{console.error(error);setStatus("Unable to load",true);});
