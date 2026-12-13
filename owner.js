import { supabase } from "./yarnhub-client.js?v=20261212-shared-client";

const $=s=>document.querySelector(s);
const {data:{session}}=await supabase.auth.getSession();
if(!session){window.location.replace("index.html");throw new Error("Sign in required");}
const {data:profile}=await supabase.from("profiles").select("username,display_name").eq("id",session.user.id).single();
const {data:isOwner,error:ownerError}=await supabase.rpc("yarnhub_is_platform_owner");
if(ownerError||isOwner!==true){
  document.querySelector(".owner-shell").innerHTML='<section class="owner-card owner-denied"><h1>Owner access required</h1><p>This control panel is restricted to YarnHub’s permanent Owner account.</p><a class="owner-primary owner-button-link" href="dashboard.html">Return to dashboard</a></section>';
  throw new Error("Owner access required");
}
$("#owner-display-name").textContent=profile?.display_name||profile?.username||"YarnHub Owner";
$("#owner-userid").textContent="@"+(profile?.username||"");
$("#staff-management").hidden=false;
$("#staff-list-card").hidden=false;
$("#owner-autopost-card").hidden=false;
function message(text,isError=false){const el=$("#staff-status");el.textContent=text;el.classList.toggle("error",isError);}
function make(tag,cls,txt){const e=document.createElement(tag);if(cls)e.className=cls;if(txt!==undefined)e.textContent=txt;return e;}
async function loadStaff(){
  const box=$("#staff-list");box.replaceChildren(make("p","owner-muted","Loading staff…"));
  const {data,error}=await supabase.rpc("yarnhub_owner_list_staff");
  box.replaceChildren();
  if(error){box.append(make("p","owner-muted","Could not load staff: "+error.message));return;}
  $("#staff-total").textContent=(data?.length||0)+" staff";
  if(!data?.length){box.append(make("p","owner-muted","No Admins or Moderators have been appointed yet."));return;}
  data.forEach(person=>{
    const card=make("article","owner-staff-row");
    const details=make("div","owner-staff-details");
    const name=make("strong","",person.display_name||person.username);
    const userid=make("small","","@"+person.username);
    const role=make("span","owner-role "+person.role,person.role==="admin"?"ADMIN":"MODERATOR");
    details.append(name,userid);
    const actions=make("div","owner-staff-actions");actions.append(role);
    const remove=make("button","owner-remove","Remove");
    remove.type="button";remove.addEventListener("click",async()=>{
      if(!window.confirm("Remove "+person.username+" from the "+person.role+" role?"))return;
      remove.disabled=true;
      const {error:removeError}=await supabase.rpc("yarnhub_owner_remove_staff",{p_username:person.username});
      if(removeError){remove.disabled=false;window.alert("Could not remove staff: "+removeError.message);return;}
      await loadStaff();

function autopostMessage(text,isError=false){
  const el=$("#autopost-status");el.textContent=text;el.classList.toggle("error",isError);
}
function renderAutopostHistory(rows){
  const box=$("#autopost-history");box.replaceChildren();
  if(!rows?.length){box.append(make("p","owner-muted","No automated posts recorded yet."));return;}
  rows.forEach(item=>{
    const row=make("article","owner-autopost-history-row");
    row.append(make("strong","",item.title),make("small","",item.category+" · "+item.post_type+" · "+new Date(item.created_at).toLocaleString()));
    box.append(row);
  });
}
async function loadAutopost(){
  const {data,error}=await supabase.rpc("yarnhub_owner_forum_autopost_status");
  if(error){autopostMessage("Could not load automation status: "+error.message,true);return;}
  $("#autopost-state").textContent=data.enabled?"ACTIVE":"PAUSED";
  $("#autopost-state").classList.toggle("owner-role",true);
  $("#autopost-toggle").textContent=data.enabled?"Pause automation":"Resume automation";
  $("#autopost-forums").textContent=String(data.forum_count??0);
  $("#autopost-today").textContent=String(data.today_count??0);
  $("#autopost-last-run").textContent=data.last_run_at?new Date(data.last_run_at).toLocaleString():"Not yet run";
  renderAutopostHistory(data.recent_posts||[]);
}
$("#autopost-toggle").addEventListener("click",async()=>{
  const button=$("#autopost-toggle");button.disabled=true;
  const next=$("#autopost-state").textContent!=="ACTIVE";
  const {error}=await supabase.rpc("yarnhub_owner_set_forum_autopost_enabled",{p_enabled:next});
  button.disabled=false;
  if(error){autopostMessage(error.message,true);return;}
  autopostMessage(next?"Daily forum posting has been enabled.":"Daily forum posting is paused.");
  await loadAutopost();
});
$("#autopost-run").addEventListener("click",async()=>{
  const button=$("#autopost-run");button.disabled=true;autopostMessage("Checking today's forum posts…");
  const {data,error}=await supabase.rpc("yarnhub_owner_run_forum_autopost");
  button.disabled=false;
  if(error){autopostMessage(error.message,true);return;}
  autopostMessage(data.status==="paused"?"Automation is paused. Resume it before running.":data.created+" new posts published; "+data.skipped+" already completed or skipped.");
  await loadAutopost();
});
await loadAutopost();
    });
    actions.append(remove);card.append(details,actions);box.append(card);
  });
}
$("#staff-form").addEventListener("submit",async event=>{
  event.preventDefault();
  const username=$("#staff-userid").value.trim().toLowerCase();
  const role=$("#staff-role").value;
  const button=$("#appoint-staff");button.disabled=true;message("Checking member and saving staff role…");
  const {data,error}=await supabase.rpc("yarnhub_owner_assign_staff",{p_username:username,p_role:role});
  button.disabled=false;
  if(error){message(error.message,true);return;}
  message("@"+data.username+" has been appointed as "+data.role+".");
  $("#staff-userid").value="";
  await loadStaff();
});
$("#owner-logout").addEventListener("click",async()=>{const button=$("#owner-logout");button.disabled=true;try{const {error}=await supabase.functions.invoke("bonus-credit",{body:{action:"logout"}});if(error)throw error;const {error:signOutError}=await supabase.auth.signOut();if(signOutError)throw signOutError;window.location.replace("index.html");}catch(error){console.error("YarnHub logout:",error);button.disabled=false;window.alert("We could not reset your claim timers. Please check your connection and try again.");}});
await loadStaff();
