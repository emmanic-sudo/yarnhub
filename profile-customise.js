import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const maxBytes=5*1024*1024;
const defaults=()=>({background_preset:"emerald",background_asset_id:null,cover_asset_id:null,cover_position:"center",accent_color:"#d7b45e",layout:"classic",frame_id:null,effect_ids:[]});
let user,username,premium=false,designs=[],activeId=null,selectedId=null,frames=[],effects=[],frameOwnership=new Map(),effectOwnership=new Map(),compatibility=[],assetCache=new Map(),previewRequest=0,config=defaults(),dirty=false,previewName="YarnHub Member",previewRank="Newbie",earnedBadges=[];
const say=t=>$("#custom-status").textContent=t||"";
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function markDirty(){dirty=true;$("#custom-status").textContent="You have unsaved changes. Save a draft manually before leaving.";syncDesignActions();}
function syncDesignActions(){
 const active=!!selectedId&&selectedId===activeId;
 $("#activate-design").disabled=!premium||!selectedId||active||dirty;
 $("#delete-draft").disabled=!premium||!selectedId||active;
 $("#reset-design").disabled=!premium||!activeId;
 $("#save-draft").disabled=!premium||((!selectedId||active)&&designs.length>=5);
}
function canUseFrame(f){return f.category==="starter"&&f.publication_status==="published"||frameOwnership.get(f.id)==="owned";}
function canUseEffect(e){return e.award_class==="starter"&&e.publication_status==="published"||effectOwnership.get(e.id)==="owned";}
function isCompatible(ids){
 const selected=effects.filter(e=>ids.includes(e.id)),cats=new Set();
 for(const e of selected){if(cats.has(e.category))return "Only one effect per category can be active.";cats.add(e.category);}
 for(let i=0;i<ids.length;i++)for(let j=i+1;j<ids.length;j++){
  if(!compatibility.some(c=>c.is_compatible&&((c.effect_id===ids[i]&&c.compatible_effect_id===ids[j])||(c.effect_id===ids[j]&&c.compatible_effect_id===ids[i]))))return "Those effects cannot be combined.";
 }
 return "";
}
function setControlsEnabled(enabled){
 ["background-preset","background-upload","accent-color","cover-upload","cover-position","profile-layout","frame-select","save-draft","activate-design","delete-draft","reset-design"].forEach(id=>$("#"+id).disabled=!enabled);
 document.querySelectorAll("#effect-options input").forEach(x=>x.disabled=!enabled||x.dataset.locked==="true");
}

function renderCosmeticNotifications(rows){
 const box=$("#cosmetic-notifications");box.replaceChildren();
 if(!rows.length){box.innerHTML='<p class="muted">No cosmetic notifications yet.</p>';return;}
 rows.forEach(row=>{
  const catalog=row.cosmetic_type==="frame"?frames:effects;
  const item=catalog.find(x=>x.id===row.cosmetic_id);
  const name=item?(row.cosmetic_type==="frame"?item.frame_name:item.effect_name):(row.cosmetic_type==="frame"?"Profile frame":"Profile effect");
  const action=row.action==="grant"?"granted to your account":"revoked from your account";
  const card=document.createElement("div");card.className="custom-recovery-row";
  const detail=document.createElement("div");
  const strong=document.createElement("strong");strong.textContent=name+" "+action;
  const small=document.createElement("small");small.textContent=(row.reason||"")+ " · "+new Date(row.created_at).toLocaleString()+(row.read_at?" · Read":" · New");
  detail.append(strong,small);card.append(detail);
  if(!row.read_at){
   const btn=document.createElement("button");btn.type="button";btn.textContent="Mark read";
   btn.addEventListener("click",async()=>{
    btn.disabled=true;
    const {error}=await supabase.from("profile_cosmetic_notifications").update({read_at:new Date().toISOString()}).eq("id",row.id).eq("recipient_user_id",user.id).is("read_at",null);
    if(error){btn.disabled=false;say(error.message);return;}
    row.read_at=new Date().toISOString();renderCosmeticNotifications(rows);
   });
   card.append(btn);
  }
  box.append(card);
 });
}
function renderFrames(){
 const select=$("#frame-select");select.replaceChildren(new Option("Default frame",""));
 frames.forEach(f=>{const owned=canUseFrame(f),o=new Option(f.frame_name+(owned?"":" · Locked"),f.id);o.disabled=!owned;select.append(o);});
 select.value=config.frame_id||"";
}
function renderEffects(){
 const box=$("#effect-options");box.replaceChildren();
 effects.forEach(e=>{
  const row=document.createElement("label");row.className="custom-effect"+(canUseEffect(e)?"":" custom-locked");
  const input=document.createElement("input");input.type="checkbox";input.value=e.id;input.checked=(config.effect_ids||[]).includes(e.id);input.disabled=!premium||!canUseEffect(e);input.dataset.locked=String(!canUseEffect(e));
  input.addEventListener("change",()=>{const next=[...box.querySelectorAll("input:checked")].map(x=>x.value);if(next.length>5){input.checked=false;$("#effect-validation").textContent="You can select up to five profile effects.";return;}const error=isCompatible(next);if(error){input.checked=false;$("#effect-validation").textContent=error;return;}config.effect_ids=next;$("#effect-validation").textContent="";markDirty();updatePreview();});
  const text=document.createElement("span");text.innerHTML="<strong>"+esc(e.effect_name)+"</strong><small>"+esc(e.category.replaceAll("_"," "))+(canUseEffect(e)?"":" · Locked")+"</small>";
  row.append(input,text);box.append(row);
 });
}
async function signedAsset(assetId){
 if(!assetId)return null;if(assetCache.has(assetId))return assetCache.get(assetId);
 const {data:asset}=await supabase.from("profile_customization_assets").select("storage_bucket,storage_path").eq("id",assetId).eq("user_id",user.id).maybeSingle();
 if(!asset)return null;
 const {data}=await supabase.storage.from(asset.storage_bucket).createSignedUrl(asset.storage_path,900);
 const url=data?.signedUrl||null;assetCache.set(assetId,url);return url;
}
async function signedCatalog(bucketName,path){
 if(!bucketName||!path)return null;
 const {data}=await supabase.storage.from(bucketName).createSignedUrl(path,900);
 return data?.signedUrl||null;
}
async function updatePreview(){
 const request=++previewRequest;
 const stage=$("#preview-stage"),cover=$("#preview-cover");
 $("#preview-name").textContent=previewName;
 $("#preview-rank").textContent="✦ "+previewRank+" ✦";
 stage.style.setProperty("--preview-accent",config.accent_color||"#d7b45e");
 const presets={emerald:"linear-gradient(135deg,#153e2c,#28563d)",royal_gold:"linear-gradient(135deg,#253c2c,#7a5a28)",forest:"linear-gradient(135deg,#0d2a20,#27513a)",midnight:"linear-gradient(135deg,#091b17,#172f29)"};
 stage.style.background=presets[config.background_preset]||presets.emerald;
 const backgroundUrl=await signedAsset(config.background_asset_id);
 if(request!==previewRequest)return;
 if(backgroundUrl)stage.style.backgroundImage="linear-gradient(#10251d55,#10251d55),url('"+backgroundUrl+"')";
 const coverUrl=await signedAsset(config.cover_asset_id);
 if(request!==previewRequest)return;
 cover.style.backgroundImage=coverUrl?"linear-gradient(#10251d22,#10251d22),url('"+coverUrl+"')":presets[config.background_preset]||presets.emerald;
 cover.style.backgroundSize="cover";cover.style.backgroundPosition=config.cover_position||"center";
 const frame=frames.find(x=>x.id===config.frame_id),frameImg=$("#preview-frame");
 const frameUrl=frame?await signedCatalog(frame.storage_bucket,frame.storage_path):null;
 if(request!==previewRequest)return;
 if(frameUrl){frameImg.src=frameUrl;frameImg.hidden=false;}else{frameImg.hidden=true;frameImg.removeAttribute("src");}
 $("#preview-avatar").dataset.frameStyle=frame?.metadata?.visual_style||"";
 const selectedEffects=effects.filter(e=>(config.effect_ids||[]).includes(e.id));
 $("#preview-avatar").dataset.effects=selectedEffects.map(e=>e.category).join(" ");
 $("#preview-name").dataset.nameEffect=String(selectedEffects.some(e=>e.category==="name_effect"));
 $("#preview-effects").innerHTML=selectedEffects.map(e=>'<span>'+esc(e.effect_name)+'</span>').join("");
 stage.dataset.layout=config.layout||"classic";
}
async function uploadAsset(type,file){
 if(!premium){say("An active CL Premium membership is required.");return;}
 if(!file)return;
 if(!["image/jpeg","image/png","image/webp","image/gif"].includes(file.type)){say("Choose a JPG, PNG, WebP or GIF image.");return;}
 if(file.size<=0||file.size>maxBytes){say("Each upload must be 5 MB or smaller.");return;}
 const input=type==="background"?$("#background-upload"):$("#cover-upload");
 input.disabled=true;say("Checking and uploading "+type+"…");
 try{
  const form=new FormData();form.append("asset_type",type);form.append("file",file,file.name||("profile-artwork."+file.type.split("/")[1]));
  const {data,error}=await supabase.functions.invoke("yarnhub-profile-asset-upload",{body:form});
  if(error)throw error;
  if(!data?.success||!data.asset?.id)throw new Error(data?.error||"The upload could not be verified.");
  const asset=data.asset;assetCache.delete(asset.id);
  if(type==="background"){config.background_asset_id=asset.id;config.background_preset=null;}
  else config.cover_asset_id=asset.id;
  markDirty();await updatePreview();say("Artwork validated and uploaded. Save a draft to keep this change.");
 }catch(error){say(error?.message||"Upload failed. Please try again.");}
 finally{input.disabled=!premium;input.value="";}
}
function renderDesigns(){
 const select=$("#saved-design-select");select.replaceChildren(new Option("New design",""));
 designs.forEach(d=>select.append(new Option(d.design_name+(d.id===activeId?" · Active":""),d.id)));
 select.value=selectedId||"";
 $("#design-count").textContent="("+designs.length+"/5)";
}
function renderRecovery(rows){
 const box=$("#recovery-list");box.replaceChildren();
 if(!rows.length){box.innerHTML='<p class="muted">No recovery backups yet. One is created every time you activate or reset a design.</p>';return;}
 rows.forEach(r=>{
  const row=document.createElement("div");row.className="custom-recovery-row";
  const info=document.createElement("div");info.innerHTML="<strong>"+esc(r.recovery_note||"Design activation")+"</strong><small>"+new Date(r.activated_at).toLocaleString()+" · Previous design "+(r.previous_design_id?"saved":"Default")+"</small>";
  const button=document.createElement("button");button.type="button";button.textContent="Restore";button.disabled=!premium;
  button.addEventListener("click",async()=>{if(!confirm("Restore this previous appearance? Any unsaved editor changes will be discarded, and your current public appearance will first be backed up."))return;button.disabled=true;const {error}=await supabase.rpc("yarnhub_restore_profile_design",{p_recovery_id:r.id});if(error){say(error.message);button.disabled=false;return;}location.reload();});
  row.append(info,button);box.append(row);
 });
}
async function loadDesign(id){
 selectedId=id||null;const d=designs.find(x=>x.id===selectedId);
 config=d?structuredClone(d.design_config):defaults();
 $("#design-name").value=d?.design_name||"";
 $("#background-preset").value=config.background_preset||"emerald";
 $("#accent-color").value=config.accent_color||"#d7b45e";
 $("#profile-layout").value=config.layout||"classic";$("#cover-position").value=config.cover_position||"center";
 renderFrames();renderEffects();dirty=false;say("");syncDesignActions();
 await updatePreview();
}
async function loadData(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}
 user=session.user;
 const {data:profile,error}=await supabase.from("profiles").select("username").eq("id",user.id).maybeSingle();
 if(error||!profile){say(error?.message||"Profile not found.");return;}
 username=profile.username;$("#back-profile").href="profile.html?username="+encodeURIComponent(username);
 const {data:member,error:memberError}=await supabase.rpc("yarnhub_get_member_profile",{p_username:username});
 if(memberError||!member?.is_owner){say(memberError?.message||"This page belongs to the profile owner.");return;}
 premium=member.is_vip===true;
 $("#premium-note").textContent=premium?"CL Premium is active. You can edit, save and activate profile designs.":"CL Premium is inactive. Your saved designs and uploads are preserved, but editing and activation are paused until renewal.";
 $("#preview-name").textContent=member.profile?.display_name||username;
 previewName=member.profile?.display_name||username;
 const avatarUrl=member.profile?.avatar_url||null,avatarImage=$("#preview-avatar-image");
 if(avatarUrl){avatarImage.src=avatarUrl;avatarImage.hidden=false;$("#preview-avatar-letter").hidden=true;}else{avatarImage.hidden=true;avatarImage.removeAttribute("src");$("#preview-avatar-letter").hidden=false;}
 const [status,presence]=await Promise.all([
  supabase.rpc("yarnhub_get_member_status",{p_username:username}),
  supabase.rpc("yarnhub_get_member_presence",{p_user_ids:[user.id]})
 ]);
 if(status.data){previewRank=status.data.is_immortal?"Immortal":status.data.rank_name||"Newbie";}
 const p=presence.data?.[0];$("#preview-presence").textContent=p?.is_online?"● Online now":p?.last_seen_at?"Last seen "+new Date(p.last_seen_at).toLocaleString():"Presence unavailable";
 const [d,s,r,fc,fo,ec,eo,co,ach,cn]=await Promise.all([
  supabase.from("profile_customization_designs").select("id,design_name,design_config,created_at,updated_at").eq("user_id",user.id).order("updated_at",{ascending:false}),
  supabase.from("profile_customization_state").select("active_design_id,activated_at").eq("user_id",user.id).maybeSingle(),
  supabase.from("profile_customization_recovery").select("id,previous_design_id,activated_design_id,activated_at,recovery_note").eq("user_id",user.id).order("activated_at",{ascending:false}).limit(20),
  supabase.from("profile_frame_catalog").select("id,frame_name,category,storage_bucket,storage_path,publication_status,metadata").in("publication_status",["published","archived"]),
  supabase.from("member_profile_frame_ownership").select("frame_id,ownership_status").eq("user_id",user.id),
  supabase.from("profile_effect_catalog").select("id,effect_name,category,award_class,storage_bucket,storage_path,publication_status,metadata").in("publication_status",["published","archived"]),
  supabase.from("member_profile_effect_ownership").select("effect_id,ownership_status").eq("user_id",user.id),
  supabase.from("profile_effect_compatibility").select("effect_id,compatible_effect_id,is_compatible"),
  supabase.rpc("yarnhub_get_farm_achievements",{p_username:username}),
  supabase.from("profile_cosmetic_notifications").select("id,cosmetic_type,cosmetic_id,action,reason,created_at,read_at").eq("recipient_user_id",user.id).order("created_at",{ascending:false}).limit(20)
 ]);
 const failed=[d,s,r,fc,fo,ec,eo,co,cn].find(x=>x.error);if(failed){say(failed.error.message);return;}
 designs=d.data||[];activeId=s.data?.active_design_id||null;frames=fc.data||[];effects=ec.data||[];compatibility=co.data||[];
 (fo.data||[]).forEach(x=>frameOwnership.set(x.frame_id,x.ownership_status));
 (eo.data||[]).forEach(x=>effectOwnership.set(x.effect_id,x.ownership_status));
 renderCosmeticNotifications(cn.data||[]);
 earnedBadges=(ach.data||[]).filter(x=>x.earned);
 $("#badge-showcase").innerHTML=earnedBadges.length?earnedBadges.map(x=>'<span>'+esc(x.badge_icon||"✦")+' '+esc(x.title)+'</span>').join(""):'<span>No earned badges yet.</span>';
 renderDesigns();renderRecovery(r.data||[]);
 selectedId=activeId||null;
 await loadDesign(selectedId);
 setControlsEnabled(premium);
 syncDesignActions();
}
$("#saved-design-select").addEventListener("change",async e=>{if(dirty&&!confirm("Discard your unsaved changes and open another design?")){e.target.value=selectedId||"";return;}await loadDesign(e.target.value);syncDesignActions();});
$("#background-preset").addEventListener("change",e=>{config.background_preset=e.target.value;config.background_asset_id=null;markDirty();updatePreview();});
$("#accent-color").addEventListener("input",e=>{config.accent_color=e.target.value;markDirty();updatePreview();});
$("#profile-layout").addEventListener("change",e=>{config.layout=e.target.value;markDirty();updatePreview();});
$("#cover-position").addEventListener("change",e=>{config.cover_position=e.target.value;markDirty();updatePreview();});
$("#frame-select").addEventListener("change",e=>{config.frame_id=e.target.value||null;markDirty();updatePreview();});
$("#background-upload").addEventListener("change",e=>uploadAsset("background",e.target.files?.[0]));
$("#cover-upload").addEventListener("change",e=>uploadAsset("cover",e.target.files?.[0]));
$("#preview-mobile").addEventListener("click",()=>{$("#preview-stage").classList.add("mobile");$("#preview-mobile").classList.add("primary");$("#preview-desktop").classList.remove("primary");});
$("#preview-desktop").addEventListener("click",()=>{$("#preview-stage").classList.remove("mobile");$("#preview-desktop").classList.add("primary");$("#preview-mobile").classList.remove("primary");});
$("#save-draft").addEventListener("click",async()=>{
 if(!premium){say("An active CL Premium membership is required.");return;}
 const name=$("#design-name").value.trim();if(!name){say("Give this saved design a name first.");return;}
 if((!selectedId||selectedId===activeId)&&designs.length>=5){say("You have reached the five-design limit. Delete an unused draft before saving another.");return;}
 const next={...config,effect_ids:[...(config.effect_ids||[])]};
 const isActive=selectedId&&selectedId===activeId;
 const payload={user_id:user.id,design_name:name,design_config:next};
 const result=selectedId&&!isActive
  ?await supabase.from("profile_customization_designs").update({design_name:name,design_config:next,updated_at:new Date().toISOString()}).eq("id",selectedId).eq("user_id",user.id).select("id,design_name,design_config,created_at,updated_at").single()
  :await supabase.from("profile_customization_designs").insert(payload).select("id,design_name,design_config,created_at,updated_at").single();
 if(result.error){say(result.error.message);return;}
 const idx=designs.findIndex(x=>x.id===result.data.id);if(idx>=0)designs[idx]=result.data;else designs.unshift(result.data);
 selectedId=result.data.id;dirty=false;renderDesigns();$("#saved-design-select").value=selectedId;say("Draft saved privately. Your public profile has not changed.");
 syncDesignActions();
});
$("#activate-design").addEventListener("click",async()=>{
 if(!premium||!selectedId)return;
 if(dirty){say("Save your changes as a draft before activating.");return;}
 const d=designs.find(x=>x.id===selectedId);if(!d)return;
 if(!confirm("Activate '"+d.design_name+"'? This will replace your public profile appearance. Your previous working design will be backed up."))return;
 const {data,error}=await supabase.rpc("yarnhub_activate_profile_design",{p_design_id:selectedId});
 if(error){say(error.message);return;}
 say("Design activated. Recovery backup saved.");location.reload();
});
$("#delete-draft").addEventListener("click",async()=>{
 if(!premium||!selectedId||selectedId===activeId)return;
 const design=designs.find(x=>x.id===selectedId);
 if(!confirm("Delete the saved draft '"+(design?.design_name||"")+" '? This does not delete uploaded artwork or recovery backups."))return;
 const {error}=await supabase.from("profile_customization_designs").delete().eq("id",selectedId).eq("user_id",user.id);
 if(error){say(error.message);return;}
 designs=designs.filter(x=>x.id!==selectedId);selectedId=null;config=defaults();renderDesigns();await loadDesign(null);syncDesignActions();say("Draft deleted. Uploaded artwork and recovery backups were preserved.");
});
$("#reset-design").addEventListener("click",async()=>{
 if(!premium||!activeId)return;
 if(!confirm("Reset your public profile to the default appearance? Your current design will be saved as a recovery backup."))return;
 const {error}=await supabase.rpc("yarnhub_reset_profile_design");
 if(error){say(error.message);return;}location.reload();
});
window.addEventListener("beforeunload",event=>{if(dirty){event.preventDefault();event.returnValue="";}});
await loadData();