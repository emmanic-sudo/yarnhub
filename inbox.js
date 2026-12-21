import { supabase, withYarnHubTimeout } from "./yarnhub-client.js?v=20261214-nickname-colors";

const $=s=>document.querySelector(s),list=$("#conversation-list"),search=$("#conversation-search"),chatEmpty=$("#chat-empty"),chatActive=$("#chat-active"),chatMessages=$("#chat-messages"),dialog=$("#new-chat-dialog"),uid=$("#new-chat-user"),newError=$("#new-chat-error"),form=$("#message-form"),textBox=$("#message-text");
let user,profiles=new Map(),conversations=[],active=null,filter="all",channel=null,presenceByUser=new Map(),presenceTimer=null,nicknameColors=new Map(),visibleConversationCount=30;
async function loadNicknameColors(ids){if(!ids?.length)return;const {data,error}=await supabase.rpc("yarnhub_get_nickname_colors",{p_user_ids:ids});if(!error){nicknameColors.clear();(data||[]).forEach(x=>nicknameColors.set(x.user_id,x.nickname_color));}}
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const initials=s=>String(s||"?").slice(0,1).toUpperCase();
const fmt=d=>new Intl.DateTimeFormat(undefined,{hour:"2-digit",minute:"2-digit",day:"numeric",month:"short"}).format(new Date(d));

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

function lastSeen(value){if(!value)return "Offline";const seconds=Math.max(0,Math.floor((Date.now()-new Date(value).getTime())/1000));if(seconds<60)return "Last seen just now";if(seconds<3600)return "Last seen "+Math.floor(seconds/60)+"m ago";if(seconds<86400)return "Last seen "+Math.floor(seconds/3600)+"h ago";return "Last seen "+Math.floor(seconds/86400)+"d ago";}
async function refreshPresence(ids){if(!ids?.length)return;const {data,error}=await supabase.rpc("yarnhub_get_member_presence",{p_user_ids:ids});if(error){console.warn("Inbox presence:",error.message);return;}presenceByUser=new Map((data||[]).map(row=>[row.user_id,row]));renderList();}
let conversationLoadVersion=0;
async function loadConversations(){
 const version=++conversationLoadVersion;
 const {data,error}=await supabase.from("conversations").select("id,user_one,user_two,last_message_at,created_at").order("last_message_at",{ascending:false});
 if(version!==conversationLoadVersion)return;
 if(error){
  if(!conversations.length)list.innerHTML='<p class="inbox-empty">Could not load inbox: '+esc(error.message)+'</p>';
  console.error("Inbox conversation query:",error);return;
 }
 const previous=new Map(conversations.map(c=>[c.id,c]));
 conversations=(data||[]).map(c=>{const old=previous.get(c.id);return {...c,otherId:c.user_one===user.id?c.user_two:c.user_one,last:old?.last||null,unread:old?.unread||0};});
 renderList();
 const ids=[...new Set(conversations.map(c=>c.otherId))],cids=conversations.map(c=>c.id);
 if(!ids.length){document.title="Inbox — YarnHub";return;}
 const tasks=await Promise.allSettled([
  supabase.from("profiles").select("id,username,display_name,avatar_url,country").in("id",ids),
  supabase.rpc("yarnhub_get_member_presence",{p_user_ids:ids}),
  supabase.rpc("yarnhub_get_nickname_colors",{p_user_ids:ids}),
  supabase.from("messages").select("id,conversation_id,sender_id,body,created_at,read_at,delivered_at,deleted_for_everyone_at").in("conversation_id",cids).order("created_at",{ascending:false}).limit(300)
 ]);
 if(version!==conversationLoadVersion)return;
 const [profileTask,presenceTask,colorTask,messageTask]=tasks;
 const issues=[];
 const taskError=(name,task)=>task.status==="rejected"?name+": "+(task.reason?.message||"request failed"):task.value?.error?name+": "+task.value.error.message:null;
 for(const [name,task] of [["Member profiles",profileTask],["Presence",presenceTask],["Nickname colours",colorTask],["Messages",messageTask]]){const issue=taskError(name,task);if(issue)issues.push(issue);}
 if(profileTask.status==="fulfilled"&&!profileTask.value.error)(profileTask.value.data||[]).forEach(p=>profiles.set(p.id,p));
 if(presenceTask.status==="fulfilled"&&!presenceTask.value.error)presenceByUser=new Map((presenceTask.value.data||[]).map(row=>[row.user_id,row]));
 if(colorTask.status==="fulfilled"&&!colorTask.value.error){nicknameColors.clear();(colorTask.value.data||[]).forEach(row=>nicknameColors.set(row.user_id,row.nickname_color));}
 let ms=[];
 if(messageTask.status==="fulfilled"&&!messageTask.value.error){
  ms=messageTask.value.data||[];
  const lastBy={},unreadBy={};
  ms.forEach(m=>{if(/\[YH_FARM_TELEGRAM:[0-9a-f-]+\]/i.test(m.body||""))return;if(!lastBy[m.conversation_id])lastBy[m.conversation_id]=m;if(m.sender_id!==user.id&&!m.read_at)unreadBy[m.conversation_id]=(unreadBy[m.conversation_id]||0)+1;});
  conversations=conversations.map(c=>({...c,last:lastBy[c.id]||null,unread:unreadBy[c.id]||0}));
  const total=Object.values(unreadBy).reduce((a,b)=>a+b,0);
  document.title=total?"("+total+") Inbox — YarnHub":"Inbox — YarnHub";
  const notDelivered=ms.filter(m=>m.sender_id!==user.id&&!m.delivered_at);
  if(notDelivered.length)supabase.from("messages").update({delivered_at:new Date().toISOString()}).in("id",notDelivered.map(m=>m.id)).then(({error})=>{if(error)console.warn("Inbox delivery receipts:",error.message);});
 }
 renderList();
 const statusId="inbox-data-status";
 document.getElementById(statusId)?.remove();
 if(issues.length){
  const status=document.createElement("p");status.id=statusId;status.className="inbox-empty";status.setAttribute("role","status");
  status.textContent="Some inbox details could not refresh. Your previous conversation data is being kept. "+issues.join(" · ");
  list.append(status);
  console.warn("Inbox partial data refresh:",issues);
 }
}
function renderList(){
 const q=search.value.trim().toLowerCase();
 const rows=conversations.filter(c=>{if(!c.last)return false;const p=profiles.get(c.otherId)||{},name=(p.display_name||p.username||"Member").toLowerCase();return (!q||name.includes(q)||String(p.username||"").includes(q))&&(filter==="all"||(filter==="unread"&&c.unread>0)||(filter==="sent"&&c.last?.sender_id===user.id));});
 if(!rows.length){list.innerHTML='<p class="inbox-empty">No conversations here yet. Start a new message to say hello.</p>';return;}
 const shown=rows.slice(0,visibleConversationCount);
 list.innerHTML=shown.map(c=>{const p=profiles.get(c.otherId)||{},name=p.display_name||p.username||"YarnHub member",preview=c.last?.deleted_for_everyone_at?"This message was deleted":(c.last?.body||"Photo");const presence=presenceByUser.get(c.otherId),online=presence?.is_online===true;const presenceText=online?"Online":lastSeen(presence?.last_seen_at);return '<button class="conversation-row '+(active?.id===c.id?"selected":"")+'" data-id="'+c.id+'"><span class="avatar-circle">'+esc(initials(name))+'</span><span class="conversation-meta"><strong'+(nicknameColors.has(c.otherId)?' style="color:'+esc(nicknameColors.get(c.otherId))+'"':'')+'>'+esc(name)+'</strong><small>'+esc(preview)+'</small><small class="inbox-presence '+(online?"is-online":"")+'"><i></i>'+esc(presenceText)+'</small></span><span class="conversation-side">'+(c.unread?'<b class="unread-pill">'+c.unread+'</b>':"")+'<small>'+(c.last?fmt(c.last.created_at):"")+'</small></span></button>';}).join("");
 list.querySelectorAll("[data-id]").forEach(b=>b.addEventListener("click",()=>{location.href="private-chat.html?id="+encodeURIComponent(b.dataset.id);}));
 if(rows.length>visibleConversationCount){const more=document.createElement("button");more.type="button";more.className="inbox-see-more";more.textContent="See more conversations ("+(rows.length-visibleConversationCount)+" remaining)";more.addEventListener("click",()=>{visibleConversationCount+=30;renderList();});list.append(more);}
}
async function openConversation(id){
 active=conversations.find(c=>c.id===id);if(!active)return;const p=profiles.get(active.otherId)||{};document.body.classList.add("conversation-open");$("#chat-avatar").textContent=initials(p.display_name||p.username||"Member");$("#chat-name").textContent=p.display_name||p.username||"YarnHub member";$("#chat-name").style.color=nicknameColors.get(active.otherId)||"";$("#chat-status").textContent=p.username?"@"+p.username+(p.country?" · "+p.country:""):"YarnHub member";chatEmpty.hidden=true;chatActive.hidden=false;renderList();await loadMessages();
 if(channel)await supabase.removeChannel(channel);
 channel=supabase.channel("inbox-"+id).on("postgres_changes",{event:"*",schema:"public",table:"messages",filter:"conversation_id=eq."+id},()=>loadMessages()).subscribe();
}
async function loadMessages(){
 if(!active)return;const {data,error}=await supabase.from("messages").select("id,sender_id,body,image_path,created_at,read_at,delivered_at,deleted_for_everyone_at").eq("conversation_id",active.id).order("created_at",{ascending:true}).limit(150);
 if(error){chatMessages.innerHTML='<p class="inbox-empty">Could not load messages.</p>';return;}
 const rows=(data||[]).filter(m=>!/\[YH_FARM_TELEGRAM:[0-9a-f-]+\]/i.test(m.body||""));
 const telegramIds=[];
 const telegramMap=new Map();
 if(telegramIds.length){const {data:ts,error:te}=await supabase.from("yarnhub_farm_telegrams").select("id,sender_user_id,recipient_user_id,crop_key,crop_reward_fp,status,expires_at").in("id",telegramIds);if(!te)(ts||[]).forEach(t=>telegramMap.set(t.id,t));}
 const incoming=rows.filter(m=>m.sender_id!==user.id&&!m.read_at);
 if(incoming.length)await supabase.from("messages").update({read_at:new Date().toISOString(),delivered_at:new Date().toISOString()}).in("id",incoming.map(m=>m.id));
 const html=[];
 for(const m of rows){const mine=m.sender_id===user.id;const tid=(m.body||"").match(/\[YH_FARM_TELEGRAM:([0-9a-f-]+)\]/i)?.[1];let body=esc((m.body||"").replace(/\s*\[YH_FARM_TELEGRAM:[0-9a-f-]+\]/i,"")).replace(/\n/g,"<br>"),photo="";
 if(m.image_path){const {data:signed}=await supabase.storage.from("inbox-media").createSignedUrl(m.image_path,3600);if(signed?.signedUrl)photo='<img class="message-photo" src="'+esc(signed.signedUrl)+'" alt="Shared image">';}
 const content=m.deleted_for_everyone_at?'<em>This message was deleted.</em>':photo+'<div>'+body+'</div>'+(telegramMap.has(tid)?telegramCard(telegramMap.get(tid)):"");
 html.push('<article class="message '+(mine?"mine":"theirs")+'"><div class="message-bubble">'+content+'</div><div class="message-meta">'+fmt(m.created_at)+' '+(mine&&!m.deleted_for_everyone_at?"· "+(m.read_at?"Seen":m.delivered_at?"Delivered":"Sent"):"")+' <button class="message-menu" data-message="'+m.id+'" aria-label="Message options">•••</button></div></article>');
 }
 chatMessages.innerHTML=html.join("")||'<p class="inbox-empty">No messages yet. Send the first hello!</p>';chatMessages.scrollTop=chatMessages.scrollHeight;chatMessages.querySelectorAll("[data-message]").forEach(b=>b.addEventListener("click",()=>messageOptions(b.dataset.message)));bindTelegramActions(chatMessages,loadMessages);await loadConversations();
}
async function messageOptions(id){
 const {data:msg}=await supabase.from("messages").select("id,conversation_id,sender_id,body,image_path,deleted_for_everyone_at").eq("id",id).maybeSingle();if(!msg)return;
 const choice=prompt("Message options:\\n1. Reply\\n2. Forward\\n3. Delete for me\\n4. Delete for everyone\\n5. Report message");if(!choice)return;
 if(choice==="1"){const reply=prompt("Write your reply:");if(!reply)return;const quote=(msg.body||"Photo").slice(0,300);const {error}=await supabase.from("messages").insert({conversation_id:active.id,sender_id:user.id,body:"↪ Reply to: "+quote+"\\n\\n"+reply});if(error)alert(error.message);else await supabase.from("conversations").update({last_message_at:new Date().toISOString()}).eq("id",active.id);}
 else if(choice==="2"){const name=prompt("Enter recipient UserID:");if(!name)return;const {data:target}=await supabase.from("profiles").select("id,username").ilike("username",name.trim()).maybeSingle();if(!target){alert("Member not found.");return;}if(target.id===user.id){alert("You cannot forward a message to yourself.");return;}const {data:allowed,error:permissionError}=await supabase.rpc("yarnhub_can_message_member",{p_username:target.username});if(permissionError||allowed!==true){alert(permissionError?.message||"You can forward messages only to accepted friends or members you follow.");return;}const {data:existing}=await supabase.from("conversations").select("id").or("and(user_one.eq."+user.id+",user_two.eq."+target.id+"),and(user_one.eq."+target.id+",user_two.eq."+user.id+")").maybeSingle();let cid=existing?.id;if(!cid){const {data:created,error}=await supabase.from("conversations").insert({user_one:user.id,user_two:target.id,created_by:user.id}).select("id").single();if(error){alert(error.message);return;}cid=created.id;}const {error}=await supabase.from("messages").insert({conversation_id:cid,sender_id:user.id,body:"↗ Forwarded message:\\n"+(msg.body||"Photo attachment")});if(error)alert(error.message);else{await supabase.from("conversations").update({last_message_at:new Date().toISOString()}).eq("id",cid);alert("Message forwarded.");}}
 else if(choice==="3"){const {error}=await supabase.from("message_hidden").insert({message_id:id,user_id:user.id});if(error)alert(error.message);}
 else if(choice==="4"){if(!confirm("Delete this message for everyone? Both people will see a deletion notice."))return;if(msg.image_path)await supabase.storage.from("inbox-media").remove([msg.image_path]);const {error}=await supabase.from("messages").update({deleted_for_everyone_at:new Date().toISOString(),body:"",image_path:null}).eq("id",id);if(error)alert(error.message);}
 else if(choice==="5"){const reason=prompt("Why are you reporting this message?");if(!reason)return;const {error}=await supabase.from("message_reports").insert({message_id:id,reporter_id:user.id,reason:reason.slice(0,120)});alert(error?"Could not send report: "+error.message:"Report sent to YarnHub moderators.");}
 await loadMessages();
}
form.addEventListener("submit",async e=>{e.preventDefault();if(!active)return;const body=textBox.value.trim(),file=$("#message-image").files[0];if(!body&&!file)return;const button=form.querySelector('button[type=submit]');button.disabled=true;try{let image_path=null;if(file){if(!file.type.startsWith("image/")||file.size>5242880)throw new Error("Choose an image under 5 MB.");const ext=(file.name.split(".").pop()||"jpg").toLowerCase().replace(/[^a-z0-9]/g,"");image_path=active.id+"/"+crypto.randomUUID()+"."+(ext||"jpg");const {error:uploadError}=await supabase.storage.from("inbox-media").upload(image_path,file,{contentType:file.type,upsert:false});if(uploadError)throw uploadError;}const {error}=await supabase.from("messages").insert({conversation_id:active.id,sender_id:user.id,body,image_path});if(error)throw error;await supabase.from("conversations").update({last_message_at:new Date().toISOString()}).eq("id",active.id);textBox.value="";$("#message-image").value="";await loadMessages();}catch(err){alert("Message not sent: "+err.message);}finally{button.disabled=false;textBox.focus();}});
$("#new-message").addEventListener("click",()=>{uid.value="";newError.textContent="";dialog.showModal();});
$("#new-chat-form").addEventListener("submit",async e=>{e.preventDefault();const username=uid.value.trim().toLowerCase();if(!/^[a-z][a-z0-9_-]{2,19}$/i.test(username)){newError.textContent="Enter a valid YarnHub UserID.";return;}const btn=$("#start-chat");btn.disabled=true;newError.textContent="Finding member…";try{const {data:target,error}=await supabase.from("profiles").select("id,username,display_name,avatar_url,country").ilike("username",username).maybeSingle();if(error)throw error;if(!target)throw new Error("We couldn't find that UserID.");if(target.id===user.id)throw new Error("You cannot message yourself.");profiles.set(target.id,target);
 const {data:allowed,error:permissionError}=await supabase.rpc("yarnhub_can_message_member",{p_username:target.username});
 if(permissionError)throw permissionError;
 if(allowed!==true)throw new Error("You can message accepted friends or members you follow. Follow this member or become friends first.");
 const {data:existing,error:findError}=await supabase.from("conversations").select("id").or("and(user_one.eq."+user.id+",user_two.eq."+target.id+"),and(user_one.eq."+target.id+",user_two.eq."+user.id+")").maybeSingle();if(findError)throw findError;let cid=existing?.id;
 if(!cid){const {data:created,error:createError}=await supabase.from("conversations").insert({user_one:user.id,user_two:target.id,created_by:user.id}).select("id").single();if(createError)throw createError;cid=created.id;}
 dialog.close();location.href="private-chat.html?id="+encodeURIComponent(cid);
 }catch(err){newError.textContent=err.message||"Could not start conversation.";}finally{btn.disabled=false;}});
$("#block-user").addEventListener("click",async()=>{if(!active)return;const p=profiles.get(active.otherId)||{};if(!confirm("Block "+(p.username||"this member")+"? They will not be able to send you messages."))return;const {error}=await supabase.from("user_blocks").insert({blocker_id:user.id,blocked_id:active.otherId});if(error)alert(error.message);else alert("Member blocked.");});
search.addEventListener("input",()=>{visibleConversationCount=30;renderList();});$("#back-to-inbox").addEventListener("click",()=>{document.body.classList.remove("conversation-open");active=null;chatActive.hidden=true;chatEmpty.hidden=false;renderList();});$("#chat-more").addEventListener("click",()=>$("#block-user").click());document.querySelectorAll(".inbox-tabs button").forEach(b=>b.addEventListener("click",()=>{filter=b.dataset.filter;document.querySelectorAll(".inbox-tabs button").forEach(x=>x.classList.toggle("active",x===b));renderList();}));
async function bootInbox(){
 const sessionResult=await withYarnHubTimeout(supabase.auth.getSession(),"Inbox sign-in check",15000);
 const session=sessionResult?.data?.session;
 if(!session){location.replace("index.html");return;}
 user=session.user;
 await withYarnHubTimeout(loadConversations(),"Inbox conversations",20000);
 presenceTimer=window.setInterval(()=>{if(document.visibilityState==="visible")refreshPresence([...new Set(conversations.map(c=>c.otherId))]);},15000);
 window.addEventListener("pagehide",()=>window.clearInterval(presenceTimer));
 const prefillUser=new URLSearchParams(location.search).get("to");
 if(prefillUser&&/^[a-z][a-z0-9_-]{2,19}$/i.test(prefillUser)){uid.value=prefillUser;$("#new-chat-form").requestSubmit();}
}
bootInbox().catch(error=>{
 console.error("YarnHub inbox failed to start:",error);
 list.innerHTML='<div class="inbox-empty"><p>Inbox could not connect: '+esc(error?.message||"Please try again.")+'</p><button type="button" class="button secondary" id="inbox-retry">Try again</button></div>';
 $("#inbox-retry")?.addEventListener("click",()=>{list.innerHTML='<p class="muted inbox-empty">Checking your inbox…</p>';bootInbox().catch(err=>{list.innerHTML='<p class="inbox-empty">Still unable to load: '+esc(err?.message||"Please try again.")+'</p>';});});
});
$("#enable-notifications").addEventListener("click",async()=>{if(!("Notification" in window)){alert("This browser does not support notifications. You can still see unread counts inside YarnHub.");return;}const permission=await Notification.requestPermission();alert(permission==="granted"?"Browser notifications enabled while YarnHub is open.":"Notifications were not enabled. You can still see unread messages inside YarnHub.");});
const liveChannel=supabase.channel("yarnhub-inbox-alerts").on("postgres_changes",{event:"INSERT",schema:"public",table:"messages"},payload=>{const m=payload.new;if(m.sender_id!==user.id){loadConversations();if(active?.id!==m.conversation_id&&"Notification" in window&&Notification.permission==="granted")new Notification("New YarnHub message",{body:"You have a new private message."});}}).subscribe();
