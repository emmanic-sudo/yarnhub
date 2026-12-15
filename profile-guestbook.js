import { supabase } from "./yarnhub-client.js?v=20261214-nickname-colors";
const $=s=>document.querySelector(s),params=new URLSearchParams(location.search),requested=(params.get("username")||"").trim().toLowerCase();
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const ago=value=>{const n=Math.max(0,Math.floor((Date.now()-new Date(value).getTime())/1000));if(n<60)return "Just now";if(n<3600)return Math.floor(n/60)+"m ago";if(n<86400)return Math.floor(n/3600)+"h ago";return new Date(value).toLocaleDateString(undefined,{day:"numeric",month:"short",year:"numeric"});};
let session,member,isOwner=false,page=0,locked=false;
const PAGE_SIZE=10;
function pager(hasMore){
 const box=$("#guestbook-page-pagination");box.replaceChildren();
 if(page===0&&!hasMore)return;
 const prev=document.createElement("button");prev.type="button";prev.textContent="Previous";prev.disabled=page===0;prev.onclick=()=>{page--;loadEntries();};
 const label=document.createElement("span");label.textContent="Page "+(page+1);
 const next=document.createElement("button");next.type="button";next.textContent="Next";next.disabled=!hasMore;next.onclick=()=>{page++;loadEntries();};
 box.append(prev,label,next);
}
async function loadEntries(){
 const host=$("#guestbook-page-entries");host.innerHTML='<p class="guestbook-empty">Loading entries…</p>';
 const {data:rows,error}=await supabase.from("profile_guestbook").select("id,author_id,message,created_at").eq("profile_user_id",member.id).order("created_at",{ascending:false}).range(page*PAGE_SIZE,page*PAGE_SIZE+PAGE_SIZE);
 if(error){host.textContent="Guestbook entries could not be loaded.";return;}
 const items=rows||[],hasMore=items.length>PAGE_SIZE,visible=items.slice(0,PAGE_SIZE);host.replaceChildren();
 if(!visible.length){host.innerHTML='<p class="guestbook-empty">'+(page?"No older guestbook messages.":"No guestbook messages yet.")+'</p>';pager(false);return;}
 const ids=[...new Set(visible.map(x=>x.author_id))];
 const [{data:authors},{data:replies}]=await Promise.all([
  supabase.from("profiles").select("id,username,display_name").in("id",ids),
  supabase.from("profile_guestbook_replies").select("guestbook_entry_id,message,created_at").in("guestbook_entry_id",visible.map(x=>x.id))
 ]);
 const authorMap=new Map((authors||[]).map(x=>[x.id,x])),replyMap=new Map((replies||[]).map(x=>[x.guestbook_entry_id,x]));
 for(const row of visible){
  const author=authorMap.get(row.author_id),name=author?.display_name||author?.username||"YarnHub member";
  const article=document.createElement("article");article.className="guestbook-entry";
  const head=document.createElement("div");head.className="guestbook-entry-head";
  const link=document.createElement("a");link.className="guestbook-author";link.textContent=name;
  if(author?.username)link.href="profile.html?username="+encodeURIComponent(author.username);
  const date=document.createElement("time");date.className="guestbook-date";date.dateTime=row.created_at;date.textContent=ago(row.created_at);
  head.append(link,date);
  const msg=document.createElement("p");msg.className="guestbook-message";msg.textContent=row.message;
  article.append(head,msg);
  const reply=replyMap.get(row.id);
  if(reply){const wrap=document.createElement("div");wrap.className="guestbook-reply";const title=document.createElement("strong");title.textContent="Reply from "+(member.display_name||member.username);const body=document.createElement("p");body.textContent=reply.message;const time=document.createElement("small");time.className="guestbook-date";time.textContent=ago(reply.created_at);wrap.append(title,body,time);article.append(wrap);}
  else if(isOwner){const form=document.createElement("form");form.className="guestbook-reply-form";const area=document.createElement("textarea");area.maxLength=1000;area.placeholder="Write your reply to this guest…";area.required=true;const btn=document.createElement("button");btn.type="submit";btn.textContent="Reply as profile owner";const status=document.createElement("p");status.className="guestbook-status";form.append(area,btn,status);form.addEventListener("submit",async e=>{e.preventDefault();const value=area.value.trim();if(!value)return;btn.disabled=true;const {data,error}=await supabase.rpc("yarnhub_reply_guestbook",{p_entry_id:row.id,p_message:value});btn.disabled=false;if(error){status.textContent=error.message;return;}if(!data?.success){status.textContent="You have already replied to this entry.";return;}status.textContent="Your reply has been posted.";await loadEntries();});article.append(form);}
  host.append(article);
 }
 pager(hasMore);
}
async function boot(){
 const {data:{session:current}}=await supabase.auth.getSession();session=current;
 if(!session){location.replace("index.html");return;}
 const {data:profile,error}=await supabase.from("profiles").select("id,username,display_name").ilike("username",requested).maybeSingle();
 if(error||!profile){$("#guestbook-page-entries").innerHTML='<p class="guestbook-empty">Member not found.</p>';return;}
 member=profile;isOwner=!!session&&session.user.id===member.id;
 const [{data:access,error:accessError},{data:locks,error:lockError}]=await Promise.all([
  supabase.rpc("yarnhub_get_member_profile",{p_username:member.username}),
  supabase.rpc("yarnhub_get_premium_profile_locks",{p_username:member.username})
 ]);
 if(accessError||!access?.profile){
  $("#guestbook-page-entries").textContent="Profile access could not be verified. Please try again later.";
  $("#guestbook-compose").hidden=true;return;
 }
 if(access.is_blocking||access.is_blocked_by){
  $("#guestbook-page-entries").textContent="This guestbook is unavailable because of a block.";
  $("#guestbook-compose").hidden=true;return;
 }
 if(lockError||!locks){
  $("#guestbook-page-entries").textContent="Guestbook visibility could not be verified. Please try again later.";
  $("#guestbook-compose").hidden=true;return;
 }
 locked=!isOwner&&locks.lock_guestbook===true;
 document.title=(member.display_name||member.username)+"'s Guestbook | YarnHub";
 $("#guestbook-page-title").textContent=(member.display_name||member.username)+"'s Guestbook";
 $("#guestbook-page-subtitle").textContent="The latest messages from the YarnHub community.";
 $("#guestbook-profile-link").href="profile.html?username="+encodeURIComponent(member.username);
 $("#guestbook-locked").hidden=!locked;
 if(locked){
  $("#guestbook-page-entries").textContent="This member has made their guestbook private.";
  $("#guestbook-compose").hidden=true;return;
 }
 const form=$("#guestbook-compose");
 form.hidden=!session||isOwner||locked;
 form.addEventListener("submit",async e=>{e.preventDefault();const area=$("#guestbook-compose-message"),btn=form.querySelector("button"),message=area.value.trim();if(!message)return;btn.disabled=true;$("#guestbook-compose-status").textContent="Posting…";const {data,error}=await supabase.rpc("yarnhub_sign_guestbook",{p_profile_user_id:member.id,p_message:message});btn.disabled=false;if(error){$("#guestbook-compose-status").textContent=error.message;return;}if(!data?.success){$("#guestbook-compose-status").textContent=data?.message||"You have already signed this guestbook today.";return;}area.value="";$("#guestbook-compose-status").textContent="Message posted. You can sign again tomorrow.";page=0;await loadEntries();});
 await loadEntries();
}
boot();
