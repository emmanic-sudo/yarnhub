import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const $=s=>document.querySelector(s);
const form=$("#edit-profile-form"),status=$("#edit-profile-status");
const detailFields=["real_name","city","mood","motto","signature","likes_text","dislikes_text","good_habits","bad_habits","music","sport","profession","about_me"];
let user,profile;
async function boot(){
 const {data:{session}}=await supabase.auth.getSession();
 if(!session){location.replace("index.html");return;}
 user=session.user;
 const {data:member,error}=await supabase.from("profiles").select("id,username,country").eq("id",user.id).maybeSingle();
 if(error||!member){status.textContent=error?.message||"Profile not found.";return;}
 profile=member;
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