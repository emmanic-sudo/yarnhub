import { supabase } from "./yarnhub-client.js?v=20261212-shared-client";
const $=s=>document.querySelector(s);
function node(tag,cls,text){const n=document.createElement(tag);if(cls)n.className=cls;if(text!==undefined)n.textContent=text;return n;}
function when(v){return new Intl.DateTimeFormat("en-NG",{day:"2-digit",month:"short",year:"numeric",hour:"2-digit",minute:"2-digit",timeZone:"Africa/Lagos"}).format(new Date(v));}
async function load(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}
 const list=$("#mod-list");const {data,error}=await supabase.rpc("yarnhub_shout_moderation_list",{p_limit:100});list.replaceChildren();
 if(error){list.append(node("p","mod-empty",error.message.includes("access")?"This page is restricted to YarnHub Admins and Moderators.": "Could not load reports: "+error.message));return;}
 if(!data?.length){list.append(node("p","mod-empty","No ShoutBox reports need attention. Nice work!"));return;}
 for(const report of data){
  const card=node("article","mod-card");const meta=node("div","mod-meta");meta.append(node("span","", "Reported by @"+report.reporter_username),node("time","",when(report.reported_at)));card.append(meta);
  card.append(node("h3","","Report: "+report.reason));
  card.append(node("p","","Shout by @"+report.author_username+": "+report.shout_content));
  card.append(node("small","","Published: "+when(report.shout_created_at)));
  const actions=node("div","mod-actions");const remove=node("button","","Remove Shout");const dismiss=node("button","secondary","Dismiss All Reports");
  remove.addEventListener("click",()=>moderate(report.shout_id,"remove",remove,card));dismiss.addEventListener("click",()=>moderate(report.shout_id,"dismiss",dismiss,card));
  actions.append(remove,dismiss);card.append(actions);list.append(card);
 }
}
async function moderate(shoutId,action,button,card){
 const prompt=action==="remove"?"Remove this Shout and its reports?":"Dismiss all reports for this Shout?";
 if(!confirm(prompt))return;button.disabled=true;$("#mod-status").textContent="Saving moderation action…";
 const {data,error}=await supabase.rpc("yarnhub_shout_moderate",{p_shout_id:shoutId,p_action:action});
 if(error||data!==true){button.disabled=false;$("#mod-status").textContent=error?.message||"The action could not be completed.";return;}
 card.remove();$("#mod-status").textContent=action==="remove"?"Shout removed.":"Report dismissed.";
 if(!$("#mod-list").children.length)$("#mod-list").append(node("p","mod-empty","No ShoutBox reports need attention."));
}
load().catch(e=>{$("#mod-list").replaceChildren(node("p","mod-empty","Unable to open moderation desk."));console.error(e);});
