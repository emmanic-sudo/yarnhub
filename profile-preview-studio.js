import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const presets={
 emerald:"linear-gradient(135deg,#153e2c,#28563d)",
 royal_gold:"linear-gradient(135deg,#253c2c,#7a5a28)",
 forest:"linear-gradient(135deg,#0d2a20,#27513a)",
 midnight:"linear-gradient(135deg,#091b17,#172f29)"
};
let previewRequest=0,user,username,premium=false,designs=[],activeId=null,frames=[],effects=[],frameOwnership=new Map(),effectOwnership=new Map(),profile={},rank="Newbie",badges=[];
const say=t=>$("#studio-status").textContent=t||"";
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function canUseFrame(f){return f.category==="starter"&&f.publication_status==="published"||frameOwnership.get(f.id)==="owned";}
function canUseEffect(e){return e.award_class==="starter"&&e.publication_status==="published"||effectOwnership.get(e.id)==="owned";}
async function signAsset(id){
 if(!id)return null;
 const {data:asset,error}=await supabase.from("profile_customization_assets").select("storage_bucket,storage_path").eq("id",id).eq("user_id",user.id).maybeSingle();
 if(error||!asset)return null;
 const {data}=await supabase.storage.from(asset.storage_bucket).createSignedUrl(asset.storage_path,900);
 return data?.signedUrl||null;
}
async function signCatalog(item){
 if(!item?.storage_bucket||!item?.storage_path)return null;
 const {data}=await supabase.storage.from(item.storage_bucket).createSignedUrl(item.storage_path,900);
 return data?.signedUrl||null;
}
function renderList(){
 const select=$("#studio-design-select");select.replaceChildren(new Option("Choose a saved design",""));
 designs.forEach(d=>select.append(new Option(d.design_name+(d.id===activeId?" · Currently active":""),d.id)));
 select.value=activeId||"";
}
async function previewDesign(id){
 const request=++previewRequest;
 const design=designs.find(d=>d.id===id);
 say("");$("#studio-apply").disabled=true;
 if(!design){$("#studio-design-meta").textContent="Select a saved design to preview it.";return;}
 const c=design.design_config||{};
 const stage=$("#studio-stage"),cover=$("#studio-cover");
 stage.style.setProperty("--studio-accent",/^#[0-9a-f]{6}$/i.test(c.accent_color||"")?c.accent_color:"#d7b45e");
 stage.style.background=presets[c.background_preset]||presets.emerald;
 stage.dataset.layout=["classic","compact","expanded"].includes(c.layout)?c.layout:"classic";
 cover.style.backgroundImage=presets[c.background_preset]||presets.emerald;
 cover.style.backgroundSize="cover";cover.style.backgroundPosition=["center","top","bottom"].includes(c.cover_position)?c.cover_position:"center";
 const background=await signAsset(c.background_asset_id);
 if(request!==previewRequest)return;
 if(background)stage.style.backgroundImage="linear-gradient(#10251d44,#10251d44),url('"+background+"')";
 const coverUrl=await signAsset(c.cover_asset_id);
 if(request!==previewRequest)return;
 if(coverUrl)cover.style.backgroundImage="linear-gradient(#10251d22,#10251d22),url('"+coverUrl+"')";
 $("#studio-name").textContent=profile.display_name||username;
 $("#studio-rank").textContent="✦ "+rank+" ✦";
 const avatarUrl=profile.avatar_url;
 $("#studio-avatar-image").hidden=!avatarUrl;
 if(avatarUrl)$("#studio-avatar-image").src=avatarUrl;else $("#studio-avatar-image").removeAttribute("src");
 $("#studio-avatar-letter").hidden=!!avatarUrl;
 $("#studio-avatar-letter").textContent=(profile.display_name||username||"Y").slice(0,1).toUpperCase();
 const frame=frames.find(f=>f.id===c.frame_id&&canUseFrame(f));
 const frameUrl=frame?await signCatalog(frame):null;
 if(request!==previewRequest)return;
 $("#studio-frame").hidden=!frameUrl;
 if(frameUrl)$("#studio-frame").src=frameUrl;else $("#studio-frame").removeAttribute("src");
 $("#studio-avatar").dataset.frameStyle=frame?.metadata?.visual_style||"";
 const effectBox=$("#studio-effects");effectBox.replaceChildren();
 const selected=effects.filter(e=>(Array.isArray(c.effect_ids)?c.effect_ids:[]).includes(e.id)&&canUseEffect(e));
 $("#studio-avatar").dataset.effects=selected.map(e=>e.category).join(" ");
 $("#studio-name").dataset.nameEffect=String(selected.some(e=>e.category==="name_effect"));
 $("#studio-name").style.textShadow="";
 for(const effect of selected){
  const url=await signCatalog(effect);
  if(request!==previewRequest)return;
  if(url){const img=document.createElement("img");img.className="effect "+String(effect.category||"").replace(/[^a-z0-9_-]/gi,"");img.src=url;img.alt="";img.setAttribute("aria-hidden","true");effectBox.append(img);}
  if(effect.category==="name_effect")$("#studio-name").style.textShadow="0 0 10px "+(c.accent_color||"#d7b45e")+",0 0 18px "+(c.accent_color||"#d7b45e");
 }
 $("#studio-badges").innerHTML=badges.length?badges.map(b=>"<span>"+esc(b.badge_icon||"✦")+" "+esc(b.title)+"</span>").join(""):"";
 $("#studio-design-meta").textContent=design.design_name+" · "+(id===activeId?"Currently active":"Private saved design")+" · Last saved "+new Date(design.updated_at).toLocaleString();
 $("#studio-apply").disabled=!premium||id===activeId;
}
async function load(){
 const {data:{session}}=await supabase.auth.getSession();
 if(!session){location.replace("index.html");return;}
 user=session.user;
 const {data:account,error:accountError}=await supabase.from("profiles").select("username").eq("id",user.id).maybeSingle();
 if(accountError||!account){$("#studio-note").textContent=accountError?.message||"Could not load your account.";return;}
 username=account.username;
 $("#studio-back").href="profile-customise.html";
 $("#studio-edit").href="profile-customise.html";
 $("#studio-profile").href="profile.html?username="+encodeURIComponent(username);
 const {data:member,error:memberError}=await supabase.rpc("yarnhub_get_member_profile",{p_username:username});
 if(memberError||!member?.is_owner){$("#studio-note").textContent=memberError?.message||"This private studio is available only to the profile owner.";return;}
 profile=member.profile||{};premium=member.is_vip===true;
 $("#studio-name").textContent=profile.display_name||username;
 $("#studio-note").textContent=premium?"CL Premium is active. Your private saved designs are available to preview.":"CL Premium is inactive. Your saved designs are preserved; applying a design is paused until renewal.";
 const [status,presence]=await Promise.all([
  supabase.rpc("yarnhub_get_member_status",{p_username:username}),
  supabase.rpc("yarnhub_get_member_presence",{p_user_ids:[user.id]})
 ]);
 if(status.data)rank=status.data.is_immortal?"Immortal":status.data.rank_name||"Newbie";
 const p=presence.data?.[0];$(".studio-presence").textContent=p?.is_online?"● Online now":p?.last_seen_at?"Last seen "+new Date(p.last_seen_at).toLocaleString():"Presence unavailable";
 const [d,s,fc,fo,ec,eo,ach]=await Promise.all([
  supabase.from("profile_customization_designs").select("id,design_name,design_config,updated_at").eq("user_id",user.id).order("updated_at",{ascending:false}),
  supabase.from("profile_customization_state").select("active_design_id").eq("user_id",user.id).maybeSingle(),
  supabase.from("profile_frame_catalog").select("id,frame_name,category,storage_bucket,storage_path,publication_status,metadata").in("publication_status",["published","archived"]),
  supabase.from("member_profile_frame_ownership").select("frame_id,ownership_status").eq("user_id",user.id),
  supabase.from("profile_effect_catalog").select("id,effect_name,category,award_class,storage_bucket,storage_path,publication_status,metadata").in("publication_status",["published","archived"]),
  supabase.from("member_profile_effect_ownership").select("effect_id,ownership_status").eq("user_id",user.id),
  supabase.rpc("yarnhub_get_farm_achievements",{p_username:username})
 ]);
 const failed=[d,s,fc,fo,ec,eo].find(x=>x.error);
 if(failed){$("#studio-note").textContent=failed.error.message;return;}
 designs=d.data||[];activeId=s.data?.active_design_id||null;frames=fc.data||[];effects=ec.data||[];
 (fo.data||[]).forEach(x=>frameOwnership.set(x.frame_id,x.ownership_status));
 (eo.data||[]).forEach(x=>effectOwnership.set(x.effect_id,x.ownership_status));
 badges=(ach.data||[]).filter(x=>x.earned);
 if(!designs.length){$("#studio-design-select").replaceChildren(new Option("No saved designs yet",""));$("#studio-design-meta").textContent="Create and save a private draft in Customise Profile first.";$("#studio-note").textContent+=" Use Edit / Save Draft to create your first design.";return;}
 renderList();
 const initial=designs.some(d=>d.id===activeId)?activeId:designs[0].id;
 $("#studio-design-select").value=initial;
 await previewDesign(initial);
}
$("#studio-design-select").addEventListener("change",e=>previewDesign(e.target.value));
$("#studio-mobile").addEventListener("click",()=>{$("#studio-stage").classList.add("mobile");$("#studio-mobile").classList.add("primary");$("#studio-desktop").classList.remove("primary");});
$("#studio-desktop").addEventListener("click",()=>{$("#studio-stage").classList.remove("mobile");$("#studio-desktop").classList.add("primary");$("#studio-mobile").classList.remove("primary");});
$("#studio-apply").addEventListener("click",async()=>{
 const id=$("#studio-design-select").value;
 const design=designs.find(d=>d.id===id);
 if(!premium||!design||id===activeId)return;
 if(!confirm("Apply '"+design.design_name+"' to your public YarnHub profile? Your previous working appearance will be backed up."))return;
 const button=$("#studio-apply");button.disabled=true;say("Applying your saved design…");
 const {data,error}=await supabase.rpc("yarnhub_activate_profile_design",{p_design_id:id});
 if(error){say(error.message);button.disabled=false;return;}
 if(data?.success===false){say(data.message||"This design could not be activated.");button.disabled=false;return;}
 say("Design applied successfully. Your previous appearance was backed up.");
 activeId=id;renderList();await previewDesign(id);
});
await load();
