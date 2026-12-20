import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";

const $=s=>document.querySelector(s);
let session=null,categories=[],activeCategory="all",topics=[],profiles={};
const safeUrl=value=>{try{const u=new URL(value);return ["http:","https:"].includes(u.protocol)?u.href:null;}catch{return null;}};
function node(tag,cls,text){const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e;}
function actionButton(label,cls,handler){const b=node("button",cls,label);b.type="button";b.addEventListener("click",handler);return b;}
async function loadCategories(){
 const {data,error}=await supabase.from("forum_categories").select("id,slug,name,description,sort_order").order("sort_order");
 if(error)throw error;categories=data||[];
 const wrap=$("#forum-categories"),select=$("#topic-category");wrap.replaceChildren();select.replaceChildren();
 const all=actionButton("All categories",activeCategory==="all"?"active":"",()=>{activeCategory="all";renderCategories();loadTopics();});wrap.append(all);
 categories.forEach(c=>{const b=actionButton(c.name,activeCategory===c.id?"active":"",()=>{activeCategory=c.id;renderCategories();loadTopics();});b.title=c.description;wrap.append(b);const o=node("option","",c.name);o.value=c.id;select.append(o);});
}
function renderCategories(){const wrap=$("#forum-categories");[...wrap.children].forEach((b,i)=>b.classList.toggle("active",i===0?activeCategory==="all":categories[i-1]?.id===activeCategory));}
async function loadStats(){
 const [t,r,m]=await Promise.all([
  supabase.from("forum_topics").select("id",{count:"exact",head:true}),
  supabase.from("forum_replies").select("id",{count:"exact",head:true}),
  supabase.from("profiles").select("id",{count:"exact",head:true})
 ]);
 $("#forum-topic-count").textContent=t.count??"—";$("#forum-reply-count").textContent=r.count??"—";$("#forum-member-count").textContent=m.count??"—";
}
let topicLoadVersion=0,topicSearchTimer=null;
async function loadTopics(){
 const list=$("#forum-topic-list"),version=++topicLoadVersion;
 // Keep the last useful result on screen while a filter/search refresh runs.
 if(!list.children.length)list.append(node("p","empty-feed","Recent discussions will appear here."));

 let q=supabase.from("forum_topics").select("id,category_id,author_id,title,body,image_url,link_url,visibility,is_pinned,is_locked,is_solved,reply_count,created_at,last_activity_at").limit(100);
 if(activeCategory!=="all")q=q.eq("category_id",activeCategory);
 const {data,error}=await q.order("last_activity_at",{ascending:false});
 if(version!==topicLoadVersion)return;
 if(error){if(!list.querySelector(".forum-topic-card"))list.replaceChildren(node("p","empty-feed","Discussions are temporarily unavailable. Please try again."));console.warn("YarnHub forum:",error.message);return;}
 if(version!==topicLoadVersion)return;
 const search=$("#forum-search").value.trim().toLowerCase();
 topics=(data||[]).filter(t=>!search||(t.title+" "+t.body).toLowerCase().includes(search));
 const sort=$("#forum-sort").value;
 topics.sort((a,b)=>sort==="oldest"?new Date(a.created_at)-new Date(b.created_at):sort==="replies"?(b.reply_count||0)-(a.reply_count||0):new Date(b.last_activity_at)-new Date(a.last_activity_at));
 const ids=topics.map(t=>t.author_id).filter((v,i,a)=>a.indexOf(v)===i);
 profiles={};
 if(ids.length){const {data:people}=await supabase.from("profiles").select("id,username,display_name,country").in("id",ids);(people||[]).forEach(p=>profiles[p.id]=p);}
 if(version!==topicLoadVersion)return;
 const topicIds=topics.map(t=>t.id);let likeRows=[],myBookmarks=[],myFollows=[];
 if(topicIds.length){
  const likes=await supabase.from("forum_topic_likes").select("topic_id,user_id").in("topic_id",topicIds);likeRows=likes.data||[];
  if(session){const [bm,fo]=await Promise.all([supabase.from("forum_bookmarks").select("topic_id").eq("user_id",session.user.id).in("topic_id",topicIds),supabase.from("forum_follows").select("topic_id").eq("user_id",session.user.id).in("topic_id",topicIds)]);myBookmarks=(bm.data||[]).map(x=>x.topic_id);myFollows=(fo.data||[]).map(x=>x.topic_id);}
 }
 list.replaceChildren();$("#forum-list-count").textContent=topics.length+" shown";
 if(!topics.length){list.append(node("p","empty-feed","No topics found. Start the first conversation in this category."));return;}
 topics.slice(0,20).forEach(t=>list.append(renderTopic(t,likeRows.filter(x=>x.topic_id===t.id).length,myBookmarks.includes(t.id),myFollows.includes(t.id))));
}
function renderTopic(t,likes,isBookmarked,isFollowing){
 const card=node("article","forum-topic-card");const cat=categories.find(c=>c.id===t.category_id);const author=profiles[t.author_id]||{};
 const top=node("div","forum-topic-meta",(cat?.name||"Forum")+" · "+(author.display_name||author.username||"Member")+" · "+new Date(t.created_at).toLocaleString());
 card.append(top);
 const title=node("h3","forum-topic-title",t.title);card.append(title);
 const body=node("p","forum-topic-body",t.body);card.append(body);
 if(t.image_url){const u=safeUrl(t.image_url);if(u){const img=document.createElement("img");img.src=u;img.alt="Topic attachment";img.loading="lazy";img.className="forum-topic-image";card.append(img);}}
 if(t.link_url){const u=safeUrl(t.link_url);if(u){const a=node("a","forum-topic-link","Open related link");a.href=u;a.target="_blank";a.rel="noopener noreferrer";card.append(a);}}
 const status=node("div","forum-topic-status",(t.visibility==="private"?"Private · ":"")+(t.is_solved?"Solved · ":"")+(t.is_locked?"Closed":"Open"));card.append(status);
 const actions=node("div","forum-topic-actions");
 if(session){
  actions.append(actionButton("♥ "+likes,"",()=>toggleLike(t.id)));
  actions.append(actionButton(isBookmarked?"★ Saved":"☆ Save","",()=>toggleSimple("forum_bookmarks","topic_id",t.id)));
  actions.append(actionButton(isFollowing?"Following":"Follow","",()=>toggleSimple("forum_follows","topic_id",t.id)));
  actions.append(actionButton("Replies ("+(t.reply_count||0)+")","",()=>toggleReplies(t.id,card,t.is_locked)));
  actions.append(actionButton("Report","",()=>reportTopic(t.id)));
  if(t.author_id===session.user.id&&!t.is_locked)actions.append(actionButton("Close discussion","",()=>closeTopic(t.id)));
  if(t.author_id===session.user.id)actions.append(actionButton("Edit","",()=>editTopic(t)));
  if(t.author_id===session.user.id)actions.append(actionButton("Delete","danger",()=>deleteTopic(t.id)));
 }else{
  actions.append(actionButton("Replies ("+(t.reply_count||0)+")","",()=>toggleReplies(t.id,card,t.is_locked)));
 }
 card.append(actions);return card;
}
async function toggleLike(id){
 const existing=await supabase.from("forum_topic_likes").select("topic_id").eq("topic_id",id).eq("user_id",session.user.id).maybeSingle();
 const result=existing.data?await supabase.from("forum_topic_likes").delete().eq("topic_id",id).eq("user_id",session.user.id):await supabase.from("forum_topic_likes").insert({topic_id:id,user_id:session.user.id});
 if(result.error)alert(result.error.message);else loadTopics();
}
async function toggleSimple(table,key,id){
 const existing=await supabase.from(table).select(key).eq(key,id).eq("user_id",session.user.id).maybeSingle();
 const result=existing.data?await supabase.from(table).delete().eq(key,id).eq("user_id",session.user.id):await supabase.from(table).insert({[key]:id,user_id:session.user.id});
 if(result.error)alert(result.error.message);else loadTopics();
}
async function toggleReplies(topicId,card,locked){
 let panel=card.querySelector(".forum-replies");if(panel){panel.remove();return;}
 panel=node("div","forum-replies","Loading replies…");card.append(panel);
 const {data,error}=await supabase.from("forum_replies").select("id,author_id,body,image_url,link_url,quote_reply_id,created_at").eq("topic_id",topicId).order("created_at");
 panel.replaceChildren();if(error){panel.textContent="Could not load replies.";return;}
 for(const reply of data||[]){
  const author=await supabase.from("profiles").select("username,display_name").eq("id",reply.author_id).maybeSingle();
  const box=node("div","forum-reply");box.append(node("strong","",author.data?.display_name||author.data?.username||"Member"),node("p","",reply.body));
  if(reply.image_url&&safeUrl(reply.image_url)){const img=document.createElement("img");img.src=safeUrl(reply.image_url);img.alt="Reply attachment";img.className="forum-topic-image";box.append(img);}
  if(reply.link_url&&safeUrl(reply.link_url)){const a=node("a","","Open link");a.href=safeUrl(reply.link_url);a.target="_blank";a.rel="noopener noreferrer";box.append(a);}
  if(session){box.append(actionButton("Like reply","",async()=>{const {error}=await supabase.from("forum_reply_likes").insert({reply_id:reply.id,user_id:session.user.id});if(error&&error.code!=="23505")alert(error.message);}));
   box.append(actionButton("Quote","",()=>{$("#reply-body-"+topicId).value="> "+(author.data?.display_name||"Member")+": "+reply.body+"\n\n";$("#reply-body-"+topicId).focus();}));}
  panel.append(box);
 }
 if(session&&!locked){
  const form=node("form","forum-reply-form");const ta=node("textarea");ta.id="reply-body-"+topicId;ta.placeholder="Write a reply…";ta.required=true;ta.rows=3;
  const send=node("button","button primary","Post reply");send.type="submit";form.append(ta,send);
  form.addEventListener("submit",async e=>{e.preventDefault();send.disabled=true;const {error}=await supabase.from("forum_replies").insert({topic_id:topicId,author_id:session.user.id,body:ta.value});if(error){alert(error.message);send.disabled=false;}else{loadTopics();loadStats();}});
  panel.append(form);
 }
}
async function reportTopic(id){const reason=prompt("Why are you reporting this topic?");if(!reason)return;const {error}=await supabase.from("forum_reports").insert({topic_id:id,reporter_id:session.user.id,reason});alert(error?error.message:"Report submitted to the moderation team.");}
async function closeTopic(id){const {error}=await supabase.from("forum_topics").update({is_locked:true}).eq("id",id).eq("author_id",session.user.id);if(error)alert(error.message);else loadTopics();}
async function editTopic(t){const title=prompt("Edit topic title",t.title);if(title===null)return;const body=prompt("Edit topic message",t.body);if(body===null)return;const {error}=await supabase.from("forum_topics").update({title,body,updated_at:new Date().toISOString()}).eq("id",t.id).eq("author_id",session.user.id);if(error)alert(error.message);else loadTopics();}
async function deleteTopic(id){if(!confirm("Delete this topic and its replies?"))return;const {error}=await supabase.from("forum_topics").delete().eq("id",id).eq("author_id",session.user.id);if(error)alert(error.message);else{loadTopics();loadStats();}}
const {data:{session:currentSession}}=await supabase.auth.getSession();session=currentSession;
if(session){$("#forum-compose").hidden=false;}else{$("#forum-compose").hidden=true;}
$("#forum-topic-form").addEventListener("submit",async e=>{
 e.preventDefault();if(!session){$("#forum-compose-message").textContent="Please log in to post.";return;}
 const button=e.submitter;button.disabled=true;$("#forum-compose-message").textContent="Publishing…";
 const payload={category_id:$("#topic-category").value,author_id:session.user.id,title:$("#topic-title").value.trim(),body:$("#topic-body").value.trim(),image_url:safeUrl($("#topic-image").value),link_url:safeUrl($("#topic-link").value),visibility:$("#topic-private").checked?"private":"public"};
 const {error}=await supabase.from("forum_topics").insert(payload);
 if(error){$("#forum-compose-message").textContent=error.message;button.disabled=false;return;}
 e.target.reset();$("#forum-compose-message").textContent="Your topic has been published.";button.disabled=false;loadTopics();loadStats();
});
$("#forum-search").addEventListener("input",()=>{clearTimeout(topicSearchTimer);topicSearchTimer=setTimeout(()=>loadTopics(),350);});
$("#forum-sort").addEventListener("change",()=>loadTopics());
try{await Promise.all([loadCategories(),loadStats()]);await loadTopics();}catch(e){console.warn("YarnHub forum startup:",e);if(!$("#forum-topic-list").children.length)$("#forum-topic-list").textContent="Discussions are temporarily unavailable. Please try again.";}
