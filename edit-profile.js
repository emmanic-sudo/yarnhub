import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const form=$("#edit-profile-form"),status=$("#edit-profile-status");
const detailFields=["real_name","city","mood","motto","signature","likes_text","dislikes_text","good_habits","bad_habits","music","sport","profession","about_me"];
let user,profile;

const avatarStatus=$("#edit-avatar-status");
const avatarGrid=$("#edit-avatar-picker");
const avatarChoices=[
 ["baobab","🌳","#173d2c","#d5aa55"],["lion","🦁","#4a2b18","#e8b85d"],["sunrise","🌅","#512c37","#e8a45b"],["elephant","🐘","#243b4b","#b9c8d1"],
 ["star","⭐","#26334e","#f0cf78"],["butterfly","🦋","#2e3154","#c6a7e8"],["bird","🕊️","#24443e","#d9e5d2"],["diamond","💎","#173f49","#8fd4d4"],
 ["flower","🌺","#4b293a","#f1a6bd"],["turtle","🐢","#244333","#9acb83"],["moon","🌙","#282d50","#d6d2f1"],["fire","🔥","#542c20","#f3a05a"]
];
function avatarData(name,emoji,bg,accent){
 const svg='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 240 240"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop stop-color="'+bg+'"/><stop offset="1" stop-color="'+accent+'"/></linearGradient></defs><rect width="240" height="240" rx="120" fill="url(#g)"/><circle cx="120" cy="120" r="101" fill="none" stroke="#f7df9a" stroke-opacity=".75" stroke-width="4"/><circle cx="120" cy="120" r="87" fill="none" stroke="#fff" stroke-opacity=".18" stroke-width="2"/><text x="120" y="151" text-anchor="middle" font-size="92">'+emoji+'</text></svg>';
 return "data:image/svg+xml;charset=UTF-8,"+encodeURIComponent(svg);
}
function setAvatarPreview(url){
 const img=$("#edit-avatar-preview"),fallback=$("#edit-avatar-fallback");
 if(url){img.src=url;img.hidden=false;fallback.hidden=true;}
 else{img.removeAttribute("src");img.hidden=true;fallback.hidden=false;fallback.textContent=(profile?.username||"Y").slice(0,1).toUpperCase();}
}
function oldAvatarPath(url){
 const marker="/storage/v1/object/public/yarnhub-avatars/";
 if(!url||!url.includes(marker))return null;
 try{const path=decodeURIComponent(url.split(marker)[1].split("?")[0]);return path.startsWith(user.id+"/")?path:null;}catch{return null;}
}
async function cleanupAvatar(url){
 const path=oldAvatarPath(url);if(path)await supabase.storage.from("yarnhub-avatars").remove([path]);
}
async function saveAvatar(url,message){
 const old=profile.avatar_url;
 const {error}=await supabase.from("profiles").update({avatar_url:url}).eq("id",user.id);
 if(error){avatarStatus.textContent="Could not save picture: "+error.message;return false;}
 profile.avatar_url=url;setAvatarPreview(url);await cleanupAvatar(old);avatarStatus.textContent=message;return true;
}
function initAvatarEditor(){
 const grid=avatarGrid;grid.replaceChildren();
 avatarChoices.forEach(([name,emoji,bg,accent])=>{
  const button=document.createElement("button");button.type="button";
  const img=document.createElement("img");img.alt=name+" avatar";img.src=avatarData(name,emoji,bg,accent);
  const label=document.createElement("span");label.textContent=name[0].toUpperCase()+name.slice(1);
  button.append(img,label);button.addEventListener("click",async()=>{
   [...grid.querySelectorAll("button")].forEach(b=>b.disabled=true);
   const ok=await saveAvatar(avatarData(name,emoji,bg,accent),"YarnHub avatar selected successfully.");
   [...grid.querySelectorAll("button")].forEach(b=>b.disabled=false);if(ok)grid.hidden=true;
  });grid.append(button);
 });
 $("#edit-avatar-file").addEventListener("change",async event=>{
  const file=event.target.files?.[0];if(!file)return;
  if(!["image/jpeg","image/png","image/webp"].includes(file.type)){avatarStatus.textContent="Choose a JPG, PNG or WebP image.";return;}
  if(file.size>2*1024*1024){avatarStatus.textContent="That image is larger than 2 MB.";return;}
  const input=event.target;input.disabled=true;avatarStatus.textContent="Uploading your picture…";
  const ext=file.type==="image/jpeg"?"jpg":file.type==="image/png"?"png":"webp";
  const path=user.id+"/"+crypto.randomUUID()+"."+ext;
  const {error:uploadError}=await supabase.storage.from("yarnhub-avatars").upload(path,file,{cacheControl:"3600",contentType:file.type,upsert:false});
  if(uploadError){avatarStatus.textContent="Upload failed: "+uploadError.message;input.disabled=false;return;}
  const {data}=supabase.storage.from("yarnhub-avatars").getPublicUrl(path);
  const ok=await saveAvatar(data.publicUrl,"Profile picture uploaded successfully.");
  if(!ok)await supabase.storage.from("yarnhub-avatars").remove([path]);
  input.value="";input.disabled=false;
 });
 $("#edit-choose-avatar").addEventListener("click",()=>{grid.hidden=!grid.hidden;});
 $("#edit-remove-avatar").addEventListener("click",async()=>{
  if(!profile.avatar_url){avatarStatus.textContent="You do not have a profile picture to remove.";return;}
  const button=$("#edit-remove-avatar");button.disabled=true;avatarStatus.textContent="Removing picture…";
  const old=profile.avatar_url;const {error}=await supabase.from("profiles").update({avatar_url:null}).eq("id",user.id);
  button.disabled=false;if(error){avatarStatus.textContent="Could not remove picture: "+error.message;return;}
  profile.avatar_url=null;setAvatarPreview(null);await cleanupAvatar(old);avatarStatus.textContent="Profile picture removed.";
 });
}

async function boot(){
 const {data:{session}}=await supabase.auth.getSession();
 if(!session){location.replace("index.html");return;}
 user=session.user;
 const {data:member,error}=await supabase.from("profiles").select("id,username,country,avatar_url").eq("id",user.id).maybeSingle();
 if(error||!member){status.textContent=error?.message||"Profile not found.";return;}
 profile=member;
 setAvatarPreview(member.avatar_url);
 initAvatarEditor();
 $("#back-profile").href="profile.html?username="+encodeURIComponent(member.username);
 const {data:payload,error:profileError}=await supabase.rpc("yarnhub_get_member_profile",{p_username:member.username});
 if(profileError||!payload?.is_owner){status.textContent=profileError?.message||"You can only edit your own profile.";return;}
 const values={country:member.country,...(payload.details||{})};
 Object.entries(values).forEach(([key,value])=>{if(form.elements[key])form.elements[key].value=value||"";});
}
form.addEventListener("submit",async event=>{
 event.preventDefault();const button=form.querySelector("button");button.disabled=true;status.textContent="Saving your profile…";
 const data=new FormData(form),profileUpdate={country:String(data.get("country")||"").trim()};
 const details={user_id:user.id};detailFields.forEach(key=>details[key]=String(data.get(key)||"").trim()||null);
 const [p,d]=await Promise.all([
  supabase.from("profiles").update(profileUpdate).eq("id",user.id),
  supabase.from("member_profile_details").upsert(details,{onConflict:"user_id"})
 ]);
 button.disabled=false;
 if(p.error||d.error){status.textContent="Could not save: "+(p.error||d.error).message;return;}
 status.textContent="Profile saved successfully.";
});
await boot();