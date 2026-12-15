import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
let user,target;
async function boot(){
 const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");return;}user=session.user;
 const username=(new URLSearchParams(location.search).get("username")||"").trim();if(!username){$("#report-status").textContent="No member was selected.";return;}
 const {data,error}=await supabase.rpc("yarnhub_get_member_profile",{p_username:username});
 if(error||!data?.profile){$("#report-status").textContent=error?.message||"Member not found.";return;}
 target=data.profile;
 if(target.id===user.id){$("#report-status").textContent="You cannot report your own profile.";$("#report-form").hidden=true;return;}
 $("#report-target").textContent="You are reporting @"+target.username+".";
 $("#back-profile").href="profile.html?username="+encodeURIComponent(target.username);
}
$("#report-form").addEventListener("submit",async event=>{
 event.preventDefault();if(!target)return;
 const form=event.currentTarget,button=form.querySelector("button"),data=new FormData(form);
 button.disabled=true;$("#report-status").textContent="Submitting report…";
 const {error}=await supabase.from("member_profile_reports").insert({
  reporter_id:user.id,reported_user_id:target.id,reason:String(data.get("reason")||""),details:String(data.get("details")||"").trim()
 });
 button.disabled=false;
 if(error){$("#report-status").textContent=error.message;return;}
 form.reset();$("#report-status").textContent="Your report has been submitted for moderator review.";
});
await boot();