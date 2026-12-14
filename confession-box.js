import { supabase, getYarnHubSession } from "./yarnhub-client.js?v=20261213-online-grace";
const $ = (selector) => document.querySelector(selector);
const form=$("#cb-form"), body=$("#cb-body"), category=$("#cb-category"), status=$("#cb-form-status");
const feed=$("#cb-feed"), submit=$("#cb-submit"), staffPanel=$("#cb-staff-panel");
const safeText=(value)=>String(value??"");
const escapeTime=(value)=>{const d=new Date(value);return Number.isNaN(d.getTime())?"":d.toLocaleString([], {dateStyle:"medium",timeStyle:"short"});};
function setStatus(message,error=false){status.textContent=message;status.classList.toggle("error",error);}
function node(tag,className,text){const el=document.createElement(tag);if(className)el.className=className;if(text!==undefined)el.textContent=text;return el;}
function renderEmpty(target,message){target.replaceChildren(node("div","cb-empty",message));}
body.addEventListener("input",()=>$("#cb-count").textContent=body.value.length+" / 1,200 · Up to 3 submissions per 24 hours");
async function loadFeed(){
 renderEmpty(feed,"Loading confessions…");
 const {data,error}=await supabase.from("yarnhub_confessions").select("id,body,category,created_at").eq("status","approved").order("created_at",{ascending:false}).limit(50);
 if(error){renderEmpty(feed,"We couldn’t load confessions. Please refresh.");console.error(error);return;}
 if(!data?.length){renderEmpty(feed,"No confessions have been published yet. Be the first to share something.");return;}
 const ids=data.map(x=>x.id);
 const summary=await supabase.rpc("yarnhub_confession_reaction_summary",{p_confession_ids:ids});
 const summaries=new Map((summary.data||[]).map(x=>[x.confession_id,x]));
 feed.replaceChildren();
 for(const confession of data){
  const counts=summaries.get(confession.id)||{};
  const card=node("article","cb-card");
  const top=node("div","cb-card-top");
  top.append(node("span","cb-category",confession.category||"General"),node("time","cb-time",escapeTime(confession.created_at)));
  const text=node("p","cb-body",confession.body);
  const actions=node("div","cb-actions");
  const options=[["heart","❤️","heart_count"],["hug","🤗","hug_count"],["relatable","💚","relatable_count"]];
  for(const [kind,emoji,countKey] of options){
   const b=node("button",counts.my_reaction===kind?"active":"",emoji+" "+(counts[countKey]||0));
   b.type="button";b.setAttribute("aria-label",kind+" reaction");b.addEventListener("click",async()=>{
    b.disabled=true;const {error}=await supabase.rpc("yarnhub_toggle_confession_reaction",{p_confession_id:confession.id,p_reaction:kind});
    if(error)alert(error.message||"Could not save your reaction.");else await loadFeed();
    b.disabled=false;
   });actions.append(b);
  }
  const report=node("button","report","Report");report.type="button";report.addEventListener("click",async()=>{
   const reason=prompt("Why are you reporting this confession? Enter one: Harassment, Personal information, Hate or abuse, Spam, Other");
   if(!reason)return;
   const allowed=["Harassment","Personal information","Hate or abuse","Spam","Other"];
   const chosen=allowed.find(x=>x.toLowerCase()===reason.trim().toLowerCase());
   if(!chosen){alert("Please enter one of the listed report reasons.");return;}
   const {data:sessionData}=await supabase.auth.getSession();const user=sessionData?.session?.user;
   if(!user){alert("Please sign in to report.");return;}
   const {error}=await supabase.from("yarnhub_confession_reports").insert({confession_id:confession.id,reporter_user_id:user.id,reason:chosen});
   if(error)alert(error.code==="23505"?"You have already reported this confession.":error.message||"Report failed.");else alert("Thank you. Your report has been sent to the YarnHub team.");
  });
  actions.append(report);card.append(top,text,actions);feed.append(card);
 }
}
async function submitConfession(event){
 event.preventDefault();submit.disabled=true;submit.textContent="Sending…";setStatus("");
 try{
  const {data,error}=await supabase.rpc("yarnhub_submit_confession",{p_body:body.value,p_category:category.value});
  if(error)throw error;
  form.reset();$("#cb-count").textContent="0 / 1,200 · Up to 3 submissions per 24 hours";
  setStatus("Your confession has been submitted anonymously and is awaiting review.");
 }catch(error){setStatus(error.message||"We couldn’t submit your confession. Please try again.",true);}
 finally{submit.disabled=false;submit.textContent="Send anonymously";}
}
form.addEventListener("submit",submitConfession);
$("#cb-refresh").addEventListener("click",loadFeed);
async function loadStaff(){
 const pending=$("#cb-pending"),reports=$("#cb-reports");
 const {data:queue,error}=await supabase.from("yarnhub_confessions").select("id,body,category,author_user_id,created_at").eq("status","pending").order("created_at",{ascending:true}).limit(50);
 if(error){renderEmpty(pending,"Could not load the moderation queue.");console.error(error);}else if(!queue?.length)renderEmpty(pending,"No pending confessions.");else{
  const userIds=[...new Set(queue.map(x=>x.author_user_id))];
  const profiles=await supabase.from("profiles").select("id,username,display_name").in("id",userIds);
  const profileMap=new Map((profiles.data||[]).map(x=>[x.id,x]));
  pending.replaceChildren();
  for(const item of queue){
   const box=node("article","cb-admin-item");
   const p=profileMap.get(item.author_user_id);
   box.append(node("div","cb-admin-meta",(p?.display_name||p?.username||"Member")+" · "+item.category+" · "+escapeTime(item.created_at)),node("p","",item.body));
   const actions=node("div","cb-actions");
   for(const [label,next] of [["Approve","approved"],["Reject","rejected"]]){
    const button=node("button","",label);button.type="button";button.addEventListener("click",async()=>{
     button.disabled=true;
     const {data:sessionData}=await supabase.auth.getSession();
     const {error}=await supabase.from("yarnhub_confessions").update({status:next,moderated_at:new Date().toISOString(),moderated_by:sessionData?.session?.user?.id}).eq("id",item.id);
     if(error){alert(error.message);button.disabled=false;}else await loadStaff();
    });actions.append(button);
   }
   box.append(actions);pending.append(box);
  }
 }
 const {data:reportsData,error:reportsError}=await supabase.from("yarnhub_confession_reports").select("id,reason,details,created_at,confession:yarnhub_confessions(body,category)").order("created_at",{ascending:false}).limit(30);
 if(reportsError){renderEmpty(reports,"Could not load member reports.");console.error(reportsError);}else if(!reportsData?.length)renderEmpty(reports,"No reports have been submitted.");else{
  reports.replaceChildren();
  for(const item of reportsData){
   const box=node("article","cb-admin-item");
   box.append(node("div","cb-admin-meta",item.reason+" · "+escapeTime(item.created_at)),node("p","",item.confession?.body||"Confession unavailable"));
   if(item.details)box.append(node("small","",item.details));
   const done=node("button","cb-btn cb-secondary","Dismiss report");done.type="button";done.addEventListener("click",async()=>{done.disabled=true;const {error}=await supabase.from("yarnhub_confession_reports").delete().eq("id",item.id);if(error){alert(error.message);done.disabled=false;}else await loadStaff();});box.append(done);reports.append(box);
  }
 }
}
$("#cb-staff-refresh").addEventListener("click",loadStaff);
async function init(){
 try{
  const {data,error}=await getYarnHubSession();if(error)throw error;
  if(!data?.session?.user){setStatus("Please sign in to submit a confession.");form.querySelectorAll("textarea,select,button").forEach(x=>x.disabled=true);return;}
  const {data:isStaff,error:staffError}=await supabase.rpc("yarnhub_is_support_staff");
  if(!staffError&&isStaff){staffPanel.hidden=false;await loadStaff();}
 }catch(error){console.warn("Confession Box session check:",error);}
 await loadFeed();
}
init();
