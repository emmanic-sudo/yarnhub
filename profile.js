import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
const supabase=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
const $=s=>document.querySelector(s);
const username=new URLSearchParams(location.search).get("username");
const loading=$("#profile-loading"),content=$("#profile-content"),errorBox=$("#profile-error");
function showError(message){loading.hidden=true;errorBox.hidden=false;errorBox.textContent=message;}
if(!username){showError("No member was selected.");}
else{
 const {data,error}=await supabase.from("profiles").select("id,username,display_name,country,avatar_url").eq("username",username).maybeSingle();
 if(error||!data){showError("This member profile could not be found.");}
 else{
  loading.hidden=true;content.hidden=false;
  $("#profile-name").textContent=data.display_name||data.username;
  $("#profile-userid").textContent="@"+data.username;
  $("#profile-country").textContent=data.country||"";
  const avatar=$("#profile-avatar");
  if(data.avatar_url){const img=document.createElement("img");img.src=data.avatar_url;img.alt="";img.loading="lazy";img.className="profile-avatar-image";avatar.append(img);avatar.hidden=false;}
  document.title=(data.display_name||data.username)+" | YarnHub";
 }
}