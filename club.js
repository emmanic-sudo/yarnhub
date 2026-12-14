import {supabase,getYarnHubSession} from "./yarnhub-client.js";
const $=id=>document.getElementById(id),params=new URLSearchParams(location.search),clubId=params.get("id");
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const fmt=n=>Number(n||0).toLocaleString("en-NG");let user,club,member,members=[],profiles=new Map(),topicRows=[];
function msg(id,t,bad=false){$(id).textContent=t;$(id).classList.toggle("error",bad)}
async function boot(){
 if(!clubId)throw Error("Club link is missing.");
 const {data:session,error:se}=await getYarnHubSession();if(se)throw se;user=session?.session?.user;
 if(!user){msg("page-status","Please sign in to view this club.",true);return}
 const [c,m,ms]=await Promise.all([
  supabase.from("yarnhub_clubs").select("*").eq("id",clubId).maybeSingle(),
  supabase.from("yarnhub_club_members").select("*").eq("club_id",clubId).eq("user_id",user.id).maybeSingle(),
  supabase.from("yarnhub_club_members").select("user_id,role,status,joined_at").eq("club_id",clubId).eq("status","active").order("joined_at")
 ]);
 if(c.error)throw c.error;if(!c.data)throw Error("Club not found.");if(m.error)throw m.error;if(ms.error)throw ms.error;
 club=c.data;member=m.data;members=ms.data||[];
 $("club-name").textContent=club.name;$("club-description").textContent=club.description||"A YarnHub community.";
 $("club-meta").textContent=club.category+" · "+members.length+" active members";
 const ids=[...new Set([club.owner_id,...members.map(x=>x.user_id)])];
 const pr=await supabase.from("profiles").select("id,username,display_name,avatar_url").in("id",ids);
 if(!pr.error)for(const p of pr.data||[])profiles.set(p.id,p);
 if(!member||member.status!=="active"){
  const a=$("membership-action");a.hidden=false;a.textContent=member?.status==="kicked"?"Membership unavailable":"Join this Club";a.disabled=member?.status==="kicked";
  a.onclick=async()=>{a.disabled=true;const {error}=await supabase.rpc("yarnhub_club_join",{p_club_id:clubId});if(error){msg("page-status",error.message,true);a.disabled=false;return}location.reload()};
  return;
 }
 $("member-content").hidden=false;
 const isOwner=club.owner_id===user.id;
 const leave=$("membership-action");leave.hidden=false;leave.textContent=isOwner?"Club Owner":"Leave Club";leave.className=isOwner?"btn alt":"btn danger";leave.disabled=isOwner;
 if(!isOwner)leave.onclick=async()=>{if(!confirm("Leave this club?"))return;leave.disabled=true;const {error}=await supabase.rpc("yarnhub_club_leave",{p_club_id:clubId});if(error){msg("page-status",error.message,true);leave.disabled=false;return}location.href="yarnhub-clubs.html"};
 await Promise.all([loadTopics(),loadPosts(),loadAnnouncements(),renderMembers(isOwner),loadTopicAllowance()]);
 if(isOwner){$("announcement-form").hidden=false;$("announcement-cost").textContent="200 Credits × "+members.length+" active members = "+fmt(members.length*200)+" Credits";}
}
async function loadTopicAllowance(){const {data,error}=await supabase.rpc("yarnhub_club_topic_allowance");if(error){$("topic-price").textContent="Topic pricing is checked securely when publishing.";return}const left=data.lower_price_topics_remaining;const cost=data.next_topic_cost;$("topic-price").textContent=left>0?left+" lower-price topic"+(left===1?"":"s")+" left this month · "+fmt(cost)+" Credits each":"Monthly allowance used · next topic costs "+fmt(cost)+" Credits";}\nfunction memberName(id){const p=profiles.get(id);return p?.display_name||p?.username||"YarnHub member"}
async function loadTopics(){
 const r=await supabase.from("yarnhub_club_topics").select("*").eq("club_id",clubId).order("created_at",{ascending:false}).limit(50);if(r.error)throw r.error;topicRows=r.data||[];
 const ids=topicRows.map(t=>t.author_id);const more=[...new Set(ids.filter(x=>!profiles.has(x)))];
 if(more.length){const p=await supabase.from("profiles").select("id,username,display_name").in("id",more);if(!p.error)for(const x of p.data||[])profiles.set(x.id,x)}
 const likes=topicRows.length?await supabase.from("yarnhub_club_topic_likes").select("topic_id,user_id,liked_at").in("topic_id",topicRows.map(t=>t.id)).gt("liked_at",new Date(Date.now()-23*3600000).toISOString()):{data:[]};
 const count=new Map();for(const l of likes.data||[])count.set(l.topic_id,(count.get(l.topic_id)||0)+1);
 $("topics").innerHTML=topicRows.length?topicRows.map(t=>'<article class="item"><h3>'+esc(t.title)+'</h3><div class="meta">By '+esc(memberName(t.author_id))+' · '+new Date(t.created_at).toLocaleString()+'</div><p>'+esc(t.body)+'</p><div class="row"><span class="hint">'+(count.get(t.id)||0)+' active likes · Likes last 23 hours</span><button class="btn alt like-btn" data-id="'+t.id+'">Like Topic</button></div></article>').join(""):'<div class="empty">No topics yet. Start the first conversation.</div>';
 document.querySelectorAll(".like-btn").forEach(b=>b.onclick=async()=>{b.disabled=true;const {data,error}=await supabase.rpc("yarnhub_club_like_topic",{p_topic_id:b.dataset.id});if(error){msg("page-status",error.message,true);b.disabled=false;return}await loadTopics();msg("page-status",data?.already_liked?"You have already liked this topic. You can like again after 23 hours.":"Your like is active for 23 hours.")});
}
async function loadPosts(){
 const r=await supabase.from("yarnhub_club_posts").select("*").eq("club_id",clubId).order("created_at",{ascending:false}).limit(50);if(r.error)throw r.error;
 const more=[...new Set((r.data||[]).map(x=>x.author_id).filter(x=>!profiles.has(x)))];if(more.length){const p=await supabase.from("profiles").select("id,username,display_name").in("id",more);if(!p.error)for(const x of p.data||[])profiles.set(x.id,x)}
 $("posts").innerHTML=r.data?.length?r.data.map(p=>'<article class="item"><div class="meta">'+esc(memberName(p.author_id))+' · '+new Date(p.created_at).toLocaleString()+'</div><p>'+esc(p.body)+'</p></article>').join(""):'<div class="empty">No posts yet.</div>';
}
async function loadAnnouncements(){
 const r=await supabase.from("yarnhub_club_announcements").select("*").eq("club_id",clubId).order("created_at",{ascending:false}).limit(15);if(r.error)throw r.error;
 $("announcements").innerHTML=r.data?.length?r.data.map(a=>'<article class="item"><div class="meta">Club announcement · '+new Date(a.created_at).toLocaleString()+'</div><p>'+esc(a.body)+'</p><span class="hint">Sent to '+a.recipient_count+' members</span></article>').join(""):'<div class="empty">No announcements yet.</div>';
}
async function renderMembers(isOwner){
 $("members").innerHTML=members.map(m=>'<div class="member"><span>'+esc(memberName(m.user_id))+' <span class="hint">· '+(m.role==="owner"?"Owner":"Member")+'</span></span>'+(isOwner&&m.user_id!==user.id?'<button class="btn danger kick-btn" data-id="'+m.user_id+'">Remove</button>':'')+'</div>').join("")||'<div class="empty">No members found.</div>';
 document.querySelectorAll(".kick-btn").forEach(b=>b.onclick=async()=>{const reason=prompt("Optional reason for removing this member:")??null;if(reason===null)return;if(!confirm("Remove this member from the club?"))return;b.disabled=true;const {error}=await supabase.rpc("yarnhub_club_kick_member",{p_club_id:clubId,p_member_id:b.dataset.id,p_reason:reason});if(error){msg("page-status",error.message,true);b.disabled=false;return}msg("page-status","Member removed.");location.reload()});
}
$("post-form").addEventListener("submit",async e=>{e.preventDefault();const b=e.submitter;b.disabled=true;const {error}=await supabase.rpc("yarnhub_club_create_post",{p_club_id:clubId,p_body:$("post-body").value});if(error){msg("page-status",error.message,true);b.disabled=false;return}$("post-body").value="";await loadPosts();msg("page-status","Your post has been published.")});
$("topic-form").addEventListener("submit",async e=>{e.preventDefault();const b=e.submitter;b.disabled=true;const {data,error}=await supabase.rpc("yarnhub_club_create_topic",{p_club_id:clubId,p_title:$("topic-title").value,p_body:$("topic-body").value});if(error){msg("page-status",error.message,true);b.disabled=false;return}$("topic-title").value="";$("topic-body").value="";await loadTopics();msg("page-status","Topic published. "+fmt(data.credits_charged)+" Credits charged.");});
$("announcement-form").addEventListener("submit",async e=>{e.preventDefault();const total=members.length*200;if(!confirm("Send this message to all "+members.length+" active members for "+fmt(total)+" Credits?"))return;const b=e.submitter;b.disabled=true;const {data,error}=await supabase.rpc("yarnhub_club_announce",{p_club_id:clubId,p_body:$("announcement-body").value});if(error){msg("announcement-status",error.message,true);b.disabled=false;return}$("announcement-body").value="";msg("announcement-status","Sent to "+data.recipients+" members. "+fmt(data.credits_charged)+" Credits charged.");await loadAnnouncements()});
boot().catch(e=>{console.error(e);msg("page-status",e.message||"Could not load club.",true)});
