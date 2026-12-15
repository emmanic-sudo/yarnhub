import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const state={user:null,members:[],selected:null,frames:[],effects:[],ownership:[],profiles:new Map(),history:[]};
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const say=t=>$("#admin-status").textContent=t||"";
function labelFor(type,id){const a=(type==="frame"?state.frames:state.effects).find(x=>x.id===id);return a?(type==="frame"?a.frame_name:a.effect_name):"Unknown cosmetic";}
function setTab(tab){document.querySelectorAll("[data-tab]").forEach(b=>b.setAttribute("aria-selected",String(b.dataset.tab===tab)));document.querySelectorAll("[data-section]").forEach(s=>s.hidden=s.dataset.section!==tab);if(tab==="catalogue")renderCatalogue();}
async function boot(){
 const {data:{session},error:sessionError}=await supabase.auth.getSession();if(sessionError||!session?.user){location.replace("index.html");return;}
 state.user=session.user;
 const {data:admin,error}=await supabase.rpc("yarnhub_is_profile_cosmetics_admin");
 if(error||admin!==true){say("Access denied. This page is restricted to authorised YarnHub administrators.");return;}
 const [f,e]=await Promise.all([
  supabase.from("profile_frame_catalog").select("id,frame_name,category,description,storage_bucket,storage_path,is_animated,premium_only,publication_status,metadata").order("frame_name"),
  supabase.from("profile_effect_catalog").select("id,effect_name,category,description,storage_bucket,storage_path,is_animated,premium_only,publication_status,metadata,award_class").order("effect_name")
 ]);
 if(f.error||e.error){say("Could not load cosmetic catalogue: "+(f.error||e.error).message);return;}
 state.frames=f.data||[];state.effects=e.data||[];
 $("#admin-app").hidden=false;say("Administrator access verified. All award and revoke actions are checked again by the database.");
 renderAwardOptions();renderCatalogue();
}
async function searchMembers(){
 const term=$("#member-search").value.trim();if(term.length<2){say("Enter at least two characters to search.");return;}
 $("#search-members").disabled=true;
 try{
  const {data,error}=await supabase.from("profiles").select("id,username,display_name,member_number").or("username.ilike.%"+term.replace(/[%_,]/g,"")+"%,display_name.ilike.%"+term.replace(/[%_,]/g,"")+"%").order("username").limit(30);
  if(error)throw error;state.members=data||[];renderMembers();say(state.members.length+" member(s) found. Search results are limited to 30.");
 }catch(e){say("Member search failed: "+e.message);}finally{$("#search-members").disabled=false;}
}
function renderMembers(){
 const box=$("#member-results");box.replaceChildren();
 if(!state.members.length){box.innerHTML='<p class="admin-muted">No matching members found.</p>';return;}
 state.members.forEach(m=>{
  const row=document.createElement("div");row.className="admin-member";
  const info=document.createElement("div");info.innerHTML="<strong>"+esc(m.display_name||m.username||"Member")+"</strong><small>@"+esc(m.username||"unknown")+" · ID "+esc(m.member_number??"—")+"</small>";
  const btn=document.createElement("button");btn.type="button";btn.textContent=state.selected?.id===m.id?"Selected":"Manage";btn.addEventListener("click",()=>selectMember(m));
  row.append(info,btn);box.append(row);
 });
 renderBulkTargets();
}
async function selectMember(m){
 state.selected=m;$("#selected-member-title").textContent=m.display_name||("@"+m.username);$("#selected-member-meta").textContent="@"+m.username+" · Member ID "+(m.member_number??"—");
 $("#ownership-list").innerHTML='<p class="admin-muted">Loading ownership…</p>';
 const [f,e]=await Promise.all([
  supabase.from("member_profile_frame_ownership").select("id,frame_id,ownership_status,awarded_at,revoked_at,award_reason").eq("user_id",m.id).order("awarded_at",{ascending:false}),
  supabase.from("member_profile_effect_ownership").select("id,effect_id,ownership_status,awarded_at,revoked_at,award_reason").eq("user_id",m.id).order("awarded_at",{ascending:false})
 ]);
 if(f.error||e.error){say("Could not load ownership: "+(f.error||e.error).message);return;}
 state.ownership=[...(f.data||[]).map(x=>({...x,type:"frame",cosmetic_id:x.frame_id})),...(e.data||[]).map(x=>({...x,type:"effect",cosmetic_id:x.effect_id}))].sort((a,b)=>new Date(b.awarded_at)-new Date(a.awarded_at));
 renderOwnership();renderMembers();renderAwardOptions();
}
function renderOwnership(){
 const box=$("#ownership-list");box.replaceChildren();
 if(!state.ownership.length){box.innerHTML='<p class="admin-muted">This member has no cosmetic ownership records.</p>';return;}
 state.ownership.forEach(o=>{
  const row=document.createElement("div");row.className="admin-row";
  const info=document.createElement("div");info.innerHTML="<strong>"+esc(labelFor(o.type,o.cosmetic_id))+"</strong><small>"+esc(o.type)+" · "+esc(o.ownership_status)+" · awarded "+new Date(o.awarded_at).toLocaleString()+"</small><small>"+esc(o.award_reason||"No reason recorded")+"</small>";
  row.append(info);
  if(o.ownership_status==="owned"){
   const btn=document.createElement("button");btn.type="button";btn.className="admin-actions danger";btn.textContent="Revoke";btn.addEventListener("click",()=>revoke(o));row.append(btn);
  }
  box.append(row);
 });
}
function renderAwardOptions(){
 const type=$("#award-type").value,select=$("#award-cosmetic");select.replaceChildren(new Option("Choose a published collectible or exclusive cosmetic",""));
 const rows=(type==="frame"?state.frames:state.effects).filter(x=>x.publication_status==="published"&&(type==="frame"?x.category:x.award_class)!=="starter");
 rows.forEach(x=>select.add(new Option(type==="frame"?x.frame_name:x.effect_name,x.id)));
 const hasTargets=$("#bulk-mode").checked?[...$("#bulk-members").querySelectorAll("input:checked")].length>0:!!state.selected;
 $("#grant-cosmetic").disabled=!hasTargets||!rows.length||!$("#award-cosmetic").value;
}
function renderBulkTargets(){
 const wrap=$("#bulk-members");wrap.hidden=!$("#bulk-mode").checked;wrap.replaceChildren();
 if(!wrap.hidden)state.members.forEach(m=>{
  const label=document.createElement("label");label.className="admin-check";
  const input=document.createElement("input");input.type="checkbox";input.value=m.id;input.checked=state.selected?.id===m.id;input.addEventListener("change",renderAwardOptions);
  const span=document.createElement("span");span.textContent=(m.display_name||m.username)+" (@"+m.username+")";
  label.append(input,span);wrap.append(label);
 });
}
async function grant(){
 const type=$("#award-type").value,id=$("#award-cosmetic").value,reason=$("#award-reason").value.trim();
 if(!id||!reason){say("Choose a cosmetic and enter a reason.");return;}
 const bulk=$("#bulk-mode").checked,recipients=bulk?[...$("#bulk-members").querySelectorAll("input:checked")].map(x=>x.value):[state.selected?.id].filter(Boolean);
 if(!recipients.length){say("Select at least one member.");return;}
 const names=recipients.map(id=>state.members.find(m=>m.id===id)?.username||"member");
 if(!confirm("Grant "+labelFor(type,id)+" to "+recipients.length+" member(s)"+(bulk?" ("+names.slice(0,5).join(", ")+(names.length>5?", …":"")+")":"")+". This will be permanently recorded in the award history."))return;
 const button=$("#grant-cosmetic");button.disabled=true;
 try{
  const {data,error}=await supabase.rpc(bulk?"yarnhub_admin_bulk_award_profile_cosmetic":"yarnhub_admin_award_profile_cosmetic",bulk?{p_recipient_ids:recipients,p_cosmetic_type:type,p_cosmetic_id:id,p_reason:reason}:{p_recipient:recipients[0],p_cosmetic_type:type,p_cosmetic_id:id,p_reason:reason});
  if(error)throw error;
  if(bulk){const results=data?.results||[];const ok=results.filter(x=>x.status==="success").length;const bad=results.length-ok;say("Bulk grant finished: "+ok+" successful, "+bad+" failed. Open Award History to review.");}
  else{say("Granted "+labelFor(type,id)+" to @"+state.selected.username+".");await selectMember(state.selected);}
  $("#award-reason").value="";
 }catch(e){say("Grant failed: "+e.message);}finally{button.disabled=false;renderAwardOptions();}
}
async function revoke(o){
 const reason=prompt("Required revocation reason for "+labelFor(o.type,o.cosmetic_id)+":");if(reason===null)return;
 if(!reason.trim()){say("A revocation reason is required.");return;}
 if(!confirm("Revoke "+labelFor(o.type,o.cosmetic_id)+" from @"+state.selected.username+"? This action will be recorded."))return;
 try{
  const {error}=await supabase.rpc("yarnhub_admin_revoke_profile_cosmetic",{p_recipient:state.selected.id,p_cosmetic_type:o.type,p_cosmetic_id:o.cosmetic_id,p_reason:reason.trim()});
  if(error)throw error;say("Cosmetic revoked and audit history recorded.");await selectMember(state.selected);
 }catch(e){say("Revocation failed: "+e.message);}
}
async function loadHistory(){
 const action=$("#history-action").value,username=$("#history-search").value.trim();
 $("#load-history").disabled=true;
 try{
  let q=supabase.from("profile_cosmetic_award_history").select("id,recipient_user_id,cosmetic_type,cosmetic_id,action,actor_user_id,reason,created_at").order("created_at",{ascending:false}).limit(200);
  if(action)q=q.eq("action",action);
  const {data,error}=await q;if(error)throw error;
  let rows=data||[];
  const ids=[...new Set(rows.flatMap(x=>[x.recipient_user_id,x.actor_user_id]).filter(Boolean))];
  const [profilesResult]=await Promise.all([ids.length?supabase.from("profiles").select("id,username,display_name").in("id",ids):Promise.resolve({data:[],error:null})]);
  if(profilesResult.error)throw profilesResult.error;
  const map=new Map((profilesResult.data||[]).map(p=>[p.id,p]));
  if(username)rows=rows.filter(x=>(map.get(x.recipient_user_id)?.username||"").toLowerCase().includes(username.toLowerCase()));
  const body=$("#history-rows");body.replaceChildren();
  if(!rows.length){body.innerHTML='<tr><td colspan="6" class="admin-muted">No matching audit records.</td></tr>';return;}
  rows.forEach(x=>{
   const tr=document.createElement("tr"),recipient=map.get(x.recipient_user_id),actor=map.get(x.actor_user_id);
   [recipient?"@"+recipient.username:"Unknown member",labelFor(x.cosmetic_type,x.cosmetic_id),x.action,x.reason,actor?"@"+actor.username:"System",new Date(x.created_at).toLocaleString()].forEach(v=>{const td=document.createElement("td");td.textContent=v||"—";tr.append(td);});body.append(tr);
  });
  say("Showing "+rows.length+" audit record(s), newest first (maximum 200 per load).");
 }catch(e){say("History could not be loaded: "+e.message);}finally{$("#load-history").disabled=false;}
}
function renderCatalogue(){
 const box=$("#catalogue-list");box.replaceChildren();
 [...state.frames.map(x=>({...x,type:"frame",name:x.frame_name})),...state.effects.map(x=>({...x,type:"effect",name:x.effect_name}))].forEach(item=>{
  const card=document.createElement("article");card.className="admin-catalog-card";
  const h=document.createElement("h3");h.textContent=item.name+" · "+item.type;
  const p=document.createElement("p");p.textContent=item.category+" · "+(item.award_class||item.category)+" · "+item.publication_status;
  const d=document.createElement("p");d.textContent=item.description||"No description";
  const controls=document.createElement("div");controls.className="admin-fields";
  const status=document.createElement("select");["draft","published","archived"].forEach(s=>status.add(new Option(s,s)));status.value=item.publication_status;
  const desc=document.createElement("input");desc.maxLength=500;desc.value=item.description||"";desc.placeholder="Description";
  const save=document.createElement("button");save.type="button";save.textContent="Save catalogue changes";
  save.addEventListener("click",async()=>{
   save.disabled=true;try{
    const table=item.type==="frame"?"profile_frame_catalog":"profile_effect_catalog",payload={publication_status:status.value,description:desc.value.trim(),updated_at:new Date().toISOString()};
    const {error}=await supabase.from(table).update(payload).eq("id",item.id);if(error)throw error;
    item.publication_status=status.value;item.description=desc.value.trim();say("Updated "+item.name+".");renderAwardOptions();renderCatalogue();
   }catch(e){say("Catalogue update failed: "+e.message);}finally{save.disabled=false;}
  });
  controls.append(status,desc,save);card.append(h,p,d,controls);box.append(card);
 });
}
function updateNewCategories(){
 const type=$("#new-type").value,select=$("#new-category");select.replaceChildren();
 (type==="frame"?["starter","collectible","exclusive"]:["avatar_glow","animated_border","golden_particles","name_effect","premium_crown"]).forEach(v=>select.add(new Option(v.replaceAll("_"," "),v)));
 $("#new-class").hidden=type==="frame";
}
async function createCosmetic(){
 const type=$("#new-type").value,name=$("#new-name").value.trim(),category=$("#new-category").value,description=$("#new-description").value.trim(),awardClass=$("#new-class").value,status=$("#new-status").value,style=$("#new-style").value.trim(),animated=$("#new-animated").checked;
 if(!name){say("Enter a catalogue name.");return;}
 const table=type==="frame"?"profile_frame_catalog":"profile_effect_catalog";
 const payload=type==="frame"?{frame_name:name,category,description,publication_status:status,premium_only:true,is_animated:animated,metadata:style?{visual_style:style}:{}}:{effect_name:name,category,description,publication_status:status,award_class:awardClass,premium_only:true,is_animated:animated,metadata:style?{visual_style:style}:{},};
 $("#create-cosmetic").disabled=true;
 try{
  const {error}=await supabase.from(table).insert(payload);if(error)throw error;
  say("Added "+name+" to the catalogue.");$("#new-name").value="";$("#new-description").value="";$("#new-style").value="";
  const [f,e]=await Promise.all([supabase.from("profile_frame_catalog").select("id,frame_name,category,description,storage_bucket,storage_path,is_animated,premium_only,publication_status,metadata").order("frame_name"),supabase.from("profile_effect_catalog").select("id,effect_name,category,description,storage_bucket,storage_path,is_animated,premium_only,publication_status,metadata,award_class").order("effect_name")]);
  if(f.error||e.error)throw(f.error||e.error);state.frames=f.data||[];state.effects=e.data||[];renderCatalogue();renderAwardOptions();
 }catch(e){say("Could not add catalogue item: "+e.message);}finally{$("#create-cosmetic").disabled=false;}
}
document.querySelectorAll("[data-tab]").forEach(b=>b.addEventListener("click",()=>setTab(b.dataset.tab)));
$("#search-members").addEventListener("click",searchMembers);
$("#member-search").addEventListener("keydown",e=>{if(e.key==="Enter")searchMembers();});
$("#award-type").addEventListener("change",renderAwardOptions);\n$("#award-cosmetic").addEventListener("change",renderAwardOptions);
$("#bulk-mode").addEventListener("change",()=>{renderBulkTargets();renderAwardOptions();});
$("#grant-cosmetic").addEventListener("click",grant);
$("#load-history").addEventListener("click",loadHistory);
$("#new-type").addEventListener("change",updateNewCategories);
$("#create-cosmetic").addEventListener("click",createCosmetic);
updateNewCategories();await boot();