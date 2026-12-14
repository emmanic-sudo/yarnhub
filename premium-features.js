import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s);
const {data:{session},error:sessionError}=await supabase.auth.getSession();
if(sessionError||!session){location.replace("index.html");throw new Error("Sign in required");}
const {data:profile,error}=await supabase.from("profiles").select("username,display_name").eq("id",session.user.id).maybeSingle();
if(error||!profile?.username){$("#premium-error").textContent="We could not load your member profile. Please refresh and try again.";throw error||new Error("Profile unavailable");}
$("#privacy-link").href="profile.html?username="+encodeURIComponent(profile.username)+"#panel-site";
const {data:membership,error:membershipError}=await supabase.rpc("yarnhub_get_member_profile",{p_username:profile.username});
if(membershipError||!membership){$("#premium-status").textContent="Membership unavailable";$("#premium-error").textContent="Premium status could not be verified. Please try again later.";throw membershipError||new Error("Membership unavailable");}
const active=membership.is_vip===true;
$("#premium-status").textContent=active?"◆ ACTIVE CL PREMIUM":"CL PREMIUM · NOT ACTIVE";
$("#premium-content").hidden=!active;
$("#premium-gate").hidden=active;

const colorInput=$("#nickname-color");
const colorButton=$("#save-nickname-color");
const colorPreview=$("#nickname-preview");
const colorStatus=$("#nickname-color-status");
function paintNicknamePreview(){if(colorPreview&&colorInput)colorPreview.style.color=colorInput.value;}
if(colorInput){
 colorInput.addEventListener("input",paintNicknamePreview);
 const {data:currentColor,error:colorLoadError}=await supabase.rpc("yarnhub_get_nickname_color",{p_username:profile.username});
 if(!colorLoadError&&/^#[0-9A-Fa-f]{6}$/.test(currentColor||""))colorInput.value=currentColor;
 paintNicknamePreview();
 colorButton?.addEventListener("click",async()=>{
  colorButton.disabled=true;colorButton.textContent="Saving…";colorStatus.textContent="";
  const {data:savedColor,error:saveError}=await supabase.rpc("yarnhub_save_nickname_color",{p_color:colorInput.value});
  colorButton.disabled=false;colorButton.textContent="Save colour";
  if(saveError){colorStatus.textContent=saveError.message||"Could not save your username colour.";return;}
  colorInput.value=savedColor||colorInput.value;paintNicknamePreview();
  colorStatus.textContent="Your username colour has been saved.";
 });
}

const latestLock=$("#lock-latest-actions");
const guestbookLock=$("#lock-guestbook");
const locksButton=$("#save-profile-locks");
const locksStatus=$("#profile-locks-status");
const {data:currentLocks,error:locksLoadError}=await supabase.rpc("yarnhub_get_premium_profile_locks",{p_username:profile.username});
if(!locksLoadError&&currentLocks){
 if(latestLock)latestLock.checked=currentLocks.lock_latest_actions===true;
 if(guestbookLock)guestbookLock.checked=currentLocks.lock_guestbook===true;
}
locksButton?.addEventListener("click",async()=>{
 locksButton.disabled=true;locksButton.textContent="Saving…";locksStatus.textContent="";
 const {data,error:saveError}=await supabase.rpc("yarnhub_save_premium_profile_locks",{
  p_lock_latest_actions:latestLock?.checked===true,
  p_lock_guestbook:guestbookLock?.checked===true
 });
 locksButton.disabled=false;locksButton.textContent="Save profile locks";
 if(saveError){locksStatus.textContent=saveError.message||"Could not save profile locks.";return;}
 locksStatus.textContent="Your profile lock settings have been saved.";
});
