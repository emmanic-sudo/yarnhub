import { supabase } from "./yarnhub-client.js?v=20261214-nickname-colors";
const $=s=>document.querySelector(s),conversationId=new URLSearchParams(location.search).get("id");
let user,peer,conversation,channel,typingTimer=null,remoteTypingTimer=null,presencePollTimer=null,typingActive=false,remoteTyping=false,loading=false,nicknameColors=new Map(),canSendMessages=false,isFarmSystemConversation=false,loadedMessageCount=100;
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const initials=s=>String(s||"Y").trim().slice(0,1).toUpperCase();
const time=d=>new Intl.DateTimeFormat(undefined,{hour:"2-digit",minute:"2-digit"}).format(new Date(d));

function telegramCard(t){
 const fp=n=>new Intl.NumberFormat().format(Number(n||0));
 const state=t.status==="accepted"?"Accepted · "+fp(t.crop_reward_fp)+" FP credited":t.status==="rejected"?"Declined · sender fee refunded":t.status==="expired"?"Expired · sender fee refunded":t.status==="cancelled"?"Cancelled by sender · fee refunded":"Awaiting response";
 if(t.status==="pending"&&t.recipient_user_id===user.id)return '<section class="yh-telegram-action" style="margin-top:10px;padding:12px;border:1px solid #d9c9ed;border-radius:12px;background:#f7f1ff"><strong>Farm Telegram</strong><p>Accept to receive '+fp(t.crop_reward_fp)+' FP immediately. The sender keeps the crop in their farm.</p><small>Expires '+new Date(t.expires_at).toLocaleString()+'</small><div><button type="button" data-telegram-respond="'+t.id+'" data-accept="true">Accept</button> <button type="button" data-telegram-respond="'+t.id+'" data-accept="false">Decline</button></div></section>';
 return '<section class="yh-telegram-action"><strong>Farm Telegram</strong><p>'+state+'</p></section>';
}
function bindTelegramActions(box,refresh){
 box.querySelectorAll("[data-telegram-respond]").forEach(button=>button.addEventListener("click",async()=>{
  const id=button.dataset.telegramRespond,accept=button.dataset.accept==="true",card=button.closest(".yh-telegram-action");
  card?.querySelectorAll("button").forEach(b=>b.disabled=true);
  try{const {data,error}=await supabase.rpc("yarnhub_respond_farm_telegram",{p_telegram_id:id,p_accept:accept});if(error)throw error;const result=Array.isArray(data)?data[0]:data;
   if(result?.result_status==="accepted")alert("Accepted! "+new Intl.NumberFormat().format(Number(result.fp_transferred||0))+" FP has been added to your Farm balance.");
   else if(result?.result_status==="rejected")alert("Telegram declined. The sender's 30% fee has been refunded.");
   else alert("This Telegram has expired. The sender's fee has been refunded.");
   await refresh();
  }catch(error){alert(error.message||"Could not respond.");card?.querySelectorAll("button").forEach(b=>b.disabled=false);}
 }));
}

function setStatus(value,online=false){$("#peer-presence").textContent=value;$("#peer-presence").classList.toggle("is-online",online);}
function bottom(){const b=$("#chat-messages");b.scrollTop=b.scrollHeight;}
function render(m,telegram){
 const mine=m.sender_id===user.id,deleted=!!m.deleted_for_everyone_at;
 const body=esc((m.body||"").replace(/\s*\[YH_FARM_TELEGRAM:[0-9a-f-]+\]/i,"")).replace(/\n/g,"<br>");
 const photo=m.signedUrl?'<a href="'+esc(m.signedUrl)+'" target="_blank" rel="noopener"><img class="yh-message-photo" src="'+esc(m.signedUrl)+'" alt="Shared photo"></a>':"";
 const content=deleted?'<em class="yh-deleted">This message was deleted.</em>':photo+(body?'<div>'+body+'</div>':"")+(telegram?telegramCard(telegram):"");
 const receipt=mine?(m.read_at?'<span class="yh-ticks is-seen" aria-label="Read">✓✓</span>':m.delivered_at?'<span class="yh-ticks is-delivered" aria-label="Delivered">✓✓</span>':'<span class="yh-ticks is-sent" aria-label="Sent">✓</span>'):"";
 return '<article class="yh-message '+(mine?"is-mine":"is-peer")+'"><div class="yh-bubble">'+content+'</div><div class="yh-message-meta"><time>'+time(m.created_at)+'</time>'+receipt+'<button type="button" class="yh-message-options" data-options="'+m.id+'" aria-label="Message options">•••</button></div></article>';
}
async function loadMessages(){
 if(loading||!conversation)return;loading=true;
 const box=$("#chat-messages"),wasBottom=box.scrollHeight-box.scrollTop-box.clientHeight<110,previousHeight=box.scrollHeight,previousTop=box.scrollTop;
 const {data,error}=await supabase.from("messages").select("id,sender_id,body,image_path,created_at,read_at,delivered_at,deleted_for_everyone_at").eq("conversation_id",conversation.id).order("created_at",{ascending:false}).range(0,loadedMessageCount-1);
 if(error){box.innerHTML='<p class="yh-chat-error">Could not load messages. '+esc(error.message)+'</p>';loading=false;return;}
 const rows=(data||[]).reverse().filter(m=>!/\[YH_FARM_TELEGRAM:[0-9a-f-]+\]/i.test(m.body||""));
 const telegramIds=rows.map(m=>(m.body||"").match(/\[YH_FARM_TELEGRAM:([0-9a-f-]+)\]/i)?.[1]).filter(Boolean);
 const telegramMap=new Map();
 let telegramVillage="";
 if(telegramIds.length){const {data:ts,error:te}=await supabase.from("yarnhub_farm_telegrams").select("id,sender_user_id,recipient_user_id,crop_key,crop_reward_fp,status,expires_at").in("id",telegramIds);if(!te){(ts||[]).forEach(t=>telegramMap.set(t.id,t));const senderIds=[...new Set((ts||[]).map(t=>t.sender_user_id))];if(senderIds.length){const {data:farms}=await supabase.from("yarnhub_farms").select("user_id,farm_name").in("user_id",senderIds);telegramVillage=(farms||[]).map(x=>x.farm_name).filter(Boolean)[0]||"Farm Village";}}}
 const incoming=rows.filter(m=>m.sender_id!==user.id);
 const notDelivered=incoming.filter(m=>!m.delivered_at);
 if(notDelivered.length){
  const deliveredAt=new Date().toISOString();
  const {error:deliveryError}=await supabase.from("messages").update({delivered_at:deliveredAt}).in("id",notDelivered.map(m=>m.id)).is("delivered_at",null);
  if(deliveryError)console.warn("Message delivery receipt:",deliveryError.message);
  else notDelivered.forEach(m=>{m.delivered_at=deliveredAt;});
 }
 if(document.visibilityState==="visible"){
  const notRead=incoming.filter(m=>!m.read_at);
  if(notRead.length){
   const readAt=new Date().toISOString();
   const {error:readError}=await supabase.from("messages").update({read_at:readAt}).in("id",notRead.map(m=>m.id)).is("read_at",null);
   if(readError)console.warn("Message read receipt:",readError.message);
   else notRead.forEach(m=>{m.read_at=readAt;m.delivered_at=m.delivered_at||readAt;});
  }
 }
 const output=[];
 for(const m of rows){if(m.image_path){const {data:signed}=await supabase.storage.from("inbox-media").createSignedUrl(m.image_path,3600);m.signedUrl=signed?.signedUrl||"";}const tid=(m.body||"").match(/\[YH_FARM_TELEGRAM:([0-9a-f-]+)\]/i)?.[1];output.push(render(m,telegramMap.get(tid)));}
 box.innerHTML=(data||[]).length>=loadedMessageCount?'<button type="button" class="yh-load-older" id="load-older-messages">See older messages</button>':"";
 box.innerHTML+=output.join("")||'<div class="yh-first-message"><span>✦</span><strong>Say hello!</strong><p>This is the beginning of your private conversation.</p></div>';
 if(telegramIds.length){isFarmSystemConversation=true;$("#chat-menu").hidden=true;$("#peer-name").textContent="YH Farm System";$("#peer-name").style.color="";$("#peer-avatar").textContent="Y";$("#peer-avatar").style.backgroundImage="";$("#peer-avatar").classList.remove("has-photo");$("#peer-presence").textContent="From "+(telegramVillage||"Farm Village");$("#chat-start-label").textContent="FARM SYSTEM NOTICE";document.title="YH Farm System · YarnHub";}
 box.querySelectorAll("[data-options]").forEach(b=>b.addEventListener("click",()=>messageOptions(b.dataset.options)));
 bindTelegramActions(box,loadMessages);
 if(wasBottom||!rows.length)bottom();else box.scrollTop=previousTop+(box.scrollHeight-previousHeight);
 $("#load-older-messages")?.addEventListener("click",()=>{loadedMessageCount+=100;void loadMessages();});
 loading=false;
}
async function messageOptions(id){
 const {data:m}=await supabase.from("messages").select("id,sender_id,body,image_path").eq("id",id).maybeSingle();if(!m)return;
 const choice=prompt(m.sender_id===user.id?"Message options:\n1. Delete for everyone\n2. Report message":"Message options:\n1. Report message");
 if(!choice)return;
 if(choice==="1"&&m.sender_id===user.id){
  if(!confirm("Delete this message for both people?"))return;
  if(m.image_path)await supabase.storage.from("inbox-media").remove([m.image_path]);
  const {error}=await supabase.from("messages").update({body:"",image_path:null,deleted_for_everyone_at:new Date().toISOString()}).eq("id",id);
  if(error)alert(error.message);
 }else{
  const reason=prompt("Why are you reporting this message?");if(!reason)return;
  const {error}=await supabase.from("message_reports").insert({message_id:id,reporter_id:user.id,reason:reason.slice(0,120)});
  alert(error?"Report failed: "+error.message:"Report sent to YarnHub moderators.");
 }
 await loadMessages();
}
function typing(active){
 if(channel&&user)channel.send({type:"broadcast",event:"typing",payload:{user_id:user.id,typing:active}});
}
function startTyping(){
 if(!typingActive){typingActive=true;typing(true);}
 clearTimeout(typingTimer);
 typingTimer=setTimeout(()=>{typingActive=false;typing(false);},1800);
}
async function refreshPeerPresence(){
 if(isFarmSystemConversation||!peer?.username)return;
 const {data,error}=await supabase.rpc("yarnhub_get_profile_wallet_presence",{p_username:peer.username});
 if(error||!data){
  if(!remoteTyping)setStatus("Status unavailable");
  if(error)console.warn("Private chat presence:",error.message);
  return;
 }
 if(remoteTyping)return;
 const online=data.is_online===true;
 const activity=online&&data.activity_label?data.activity_label:null;
 setStatus(online?(activity||"Online now"):"Offline",online);
}
function connectLive(){
 channel=supabase.channel("yh-private-chat-"+conversation.id,{config:{presence:{key:user.id}}})
 .on("presence",{event:"sync"},()=>{void refreshPeerPresence();})
 .on("broadcast",{event:"typing"},({payload})=>{
  if(payload?.user_id!==peer.id)return;
  remoteTyping=payload.typing===true;
  $("#typing-row").hidden=!remoteTyping;
  clearTimeout(remoteTypingTimer);
  if(remoteTyping){
   setStatus("Typing…",true);bottom();
   remoteTypingTimer=setTimeout(()=>{remoteTyping=false;$("#typing-row").hidden=true;void refreshPeerPresence();},4500);
  }else{void refreshPeerPresence();}
 })
 .on("postgres_changes",{event:"*",schema:"public",table:"messages",filter:"conversation_id=eq."+conversation.id},()=>loadMessages())
 .subscribe(async state=>{
  if(state==="SUBSCRIBED"){
   await channel.track({user_id:user.id,online_at:new Date().toISOString()});
   await refreshPeerPresence();
   if(presencePollTimer)clearInterval(presencePollTimer);
   presencePollTimer=setInterval(()=>{if(document.visibilityState==="visible")void refreshPeerPresence();},15000);
  }else if(state==="CHANNEL_ERROR"||state==="TIMED_OUT"){
   if(!remoteTyping)setStatus("Reconnecting…");
  }
 });
}
async function sendMessage(event){
 event?.preventDefault();
 const body=$("#chat-input").value.trim(),file=$("#chat-photo").files[0];if(!body&&!file)return;
 const button=$("#chat-form").querySelector('button[type="submit"]');button.disabled=true;button.textContent="…";
 try{
  let image_path=null;
  if(file){
   if(!file.type.startsWith("image/")||file.size>5242880)throw new Error("Choose an image under 5 MB.");
   const ext=(file.name.split(".").pop()||"jpg").toLowerCase().replace(/[^a-z0-9]/g,"")||"jpg";
   image_path=conversation.id+"/"+crypto.randomUUID()+"."+ext;
   const {error:uploadError}=await supabase.storage.from("inbox-media").upload(image_path,file,{contentType:file.type,upsert:false});
   if(uploadError)throw uploadError;
  }
  const {error}=await supabase.from("messages").insert({conversation_id:conversation.id,sender_id:user.id,body,image_path});
  if(error)throw error;
  await supabase.from("conversations").update({last_message_at:new Date().toISOString()}).eq("id",conversation.id);
  $("#chat-input").value="";$("#chat-photo").value="";$("#chat-input").style.height="auto";
  typingActive=false;clearTimeout(typingTimer);typing(false);await loadMessages();bottom();
 }catch(error){alert("Message not sent: "+error.message);}
 finally{button.disabled=false;button.textContent="➤";$("#chat-input").focus();}
}
async function boot(){
 if(!conversationId){location.replace("inbox.html");return;}
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}user=session.user;
 const {data:c,error}=await supabase.from("conversations").select("id,user_one,user_two").eq("id",conversationId).maybeSingle();
 if(error||!c){$("#chat-messages").innerHTML='<p class="yh-chat-error">This conversation could not be found.</p>';setStatus("Unavailable");return;}
 if(c.user_one!==user.id&&c.user_two!==user.id){location.replace("inbox.html");return;}conversation=c;
 const peerId=c.user_one===user.id?c.user_two:c.user_one;
 const {data:p,error:profileError}=await supabase.from("profiles").select("id,username,display_name,avatar_url").eq("id",peerId).maybeSingle();
 if(profileError||!p){$("#chat-messages").innerHTML='<p class="yh-chat-error">Member details are unavailable.</p>';return;}peer=p;
 const permission=await supabase.rpc("yarnhub_can_message_member",{p_username:p.username});
 canSendMessages=!permission.error&&permission.data===true;
 if(!canSendMessages){
  $("#chat-permission-note").hidden=false;
  $("#chat-permission-note").textContent=permission.error?"Messaging permission could not be verified. Reload and try again.":"You can read this conversation, but new messages require an accepted friendship or following this member. The recipient's friends-only setting may also restrict messaging.";
  $("#chat-input").disabled=true;$("#chat-photo").disabled=true;$("#chat-form").querySelector('button[type="submit"]').disabled=true;
 }
 const {data:colors}=await supabase.rpc("yarnhub_get_nickname_colors",{p_user_ids:[p.id]});(colors||[]).forEach(x=>nicknameColors.set(x.user_id,x.nickname_color));
 window.yarnhubActivityContext={page:"private_chat",conversationId:conversation.id};
 const {error:activityError}=await supabase.rpc("yarnhub_set_member_activity",{p_page:"private_chat",p_conversation_id:conversation.id});
 if(activityError)console.warn("YarnHub chat activity:",activityError.message);
 const name=p.display_name||p.username||"YarnHub member";
 $("#peer-name").textContent=name;$("#peer-name").style.color=nicknameColors.get(p.id)||"";$("#peer-avatar").textContent=initials(name);document.title=name+" · YarnHub Chat";
 if(p.avatar_url){$("#peer-avatar").style.backgroundImage="url('"+p.avatar_url.replace(/'/g,"%27")+"')";$("#peer-avatar").classList.add("has-photo");}
 $("#chat-start-label").textContent="PRIVATE CHAT WITH @"+(p.username||"MEMBER").toUpperCase();
 await loadMessages();connectLive();
 $("#chat-form").addEventListener("submit",sendMessage);
 $("#chat-input").addEventListener("input",()=>{$("#chat-input").style.height="auto";$("#chat-input").style.height=Math.min($("#chat-input").scrollHeight,130)+"px";startTyping();});
 $("#chat-input").addEventListener("keydown",e=>{if(e.key==="Enter"&&!e.shiftKey&&!e.isComposing){e.preventDefault();sendMessage();}});
 $("#chat-menu").addEventListener("click",async()=>{
  const choice=prompt("Conversation options:\n1. View member profile\n2. Block member");
  if(choice==="1"&&peer.username)location.href="profile.html?username="+encodeURIComponent(peer.username);
  if(choice==="2"&&confirm("Block @"+(peer.username||"this member")+"?")){
   const {error}=await supabase.from("user_blocks").insert({blocker_id:user.id,blocked_id:peer.id});
   alert(error?error.message:"Member blocked.");if(!error)location.href="inbox.html";
  }
 });
 window.addEventListener("pagehide",()=>{clearTimeout(typingTimer);clearTimeout(remoteTypingTimer);if(presencePollTimer)clearInterval(presencePollTimer);if(channel){typing(false);supabase.removeChannel(channel);}});
}
boot();
