import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const fields=[["real_name","Real name"],["city","City"],["mood","Mood"],["motto","Profile motto"],["signature","Profile signature"],["likes_text","Likes"],["dislikes_text","Dislikes"],["good_habits","Good habits"],["bad_habits","Bad habits"],["music","Music"],["sport","Sport"],["profession","Profession"],["about_me","About me"]];
const defaults={real_name:"private",city:"private",mood:"public",motto:"public",signature:"public",likes_text:"public",dislikes_text:"public",good_habits:"private",bad_habits:"private",music:"public",sport:"public",profession:"members",about_me:"public"};
let user,username,settings={},access={};
function render(){
 const box=$("#privacy-fields");box.replaceChildren();
 fields.forEach(([key,label])=>{
  const row=document.createElement("label");row.className="privacy-row";
  const span=document.createElement("span");span.textContent=label;
  const select=document.createElement("select");select.name=key;
  [["public","Everyone"],["members","Registered members"],["friends","Friends only · VIP"],["private","Only me"]].forEach(([value,text])=>{
   const option=document.createElement("option");option.value=value;option.textContent=text;
   if(value==="friends"&&!access.can_manage_vip_privacy)option.disabled=true;
   select.append(option);
  });
  select.value=settings[key]||defaults[key]||"private";row.append(span,select);box.append(row);
 });
 $("#privacy-access-note").textContent=access.is_vip?"CL Premium is active. Friends-only privacy is unlocked.":access.trial_active?"Your temporary privacy trial is active. Friends-only settings are available until it ends.":"Basic privacy controls remain available. Friends-only visibility requires active CL Premium.";
}
async function boot(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}user=session.user;
 const {data:profile,error}=await supabase.from("profiles").select("username").eq("id",user.id).maybeSingle();
 if(error||!profile){$("#privacy-status").textContent=error?.message||"Profile not found.";return;}
 username=profile.username;$("#back-profile").href="profile.html?username="+encodeURIComponent(username);
 const {data,error:loadError}=await supabase.rpc("yarnhub_get_member_profile",{p_username:username});
 if(loadError||!data?.is_owner){$("#privacy-status").textContent=loadError?.message||"You can only manage your own privacy settings.";return;}
 $("#appearance-section").hidden=false;$("#privacy-form").hidden=false;
 settings={...defaults,...(data.privacy_settings||{})};access=data;render();$("#appearance-access-note").textContent=access.is_vip?"CL Premium is active. You can customise, save and apply profile designs.": "Your saved designs remain preserved. Customisation and applying designs require active CL Premium; Preview Studio remains available.";
}
$("#privacy-form").addEventListener("submit",async event=>{
 event.preventDefault();const form=event.currentTarget,button=form.querySelector("button");button.disabled=true;$("#privacy-status").textContent="Saving privacy settings…";
 const next={};fields.forEach(([key])=>next[key]=form.elements[key].value);
 const {data,error}=await supabase.rpc("yarnhub_save_profile_privacy",{p_field_visibility:next});
 button.disabled=false;if(error){$("#privacy-status").textContent=error.message;return;}
 settings=next;access={...access,is_vip:!!data?.is_vip,trial_active:!!data?.trial_active,can_manage_vip_privacy:!!data?.is_vip||!!data?.trial_active};
 $("#privacy-status").textContent="Privacy settings saved.";render();
});
await boot();