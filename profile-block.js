import { supabase } from "./yarnhub-client.js?v=20261215-profile-actions-pages";
const $=s=>document.querySelector(s);
let viewer,target;
const username=(new URLSearchParams(location.search).get("username")||"").trim();
const profileUrl=()=> "profile.html?username="+encodeURIComponent(target?.username||username);
async function boot(){
 const {data:{session}}=await supabase.auth.getSession();
 if(!session){location.replace("index.html");return;}
 viewer=session.user;
 if(!username){$("#block-status").textContent="No member was selected.";return;}
 const {data,error}=await supabase.rpc("yarnhub_get_member_profile",{p_username:username});
 if(error||!data?.profile){$("#block-status").textContent=error?.message||"Member not found.";return;}
 target=data.profile;$("#back-profile").href=profileUrl();$("#cancel-block").href=profileUrl();
 $("#block-target").textContent="You are about to block @"+target.username+".";
 if(target.id===viewer.id){$("#block-status").textContent="You cannot block your own account.";return;}
 const {data:existing,error:checkError}=await supabase.from("user_blocks").select("blocked_id").eq("blocker_id",viewer.id).eq("blocked_id",target.id).maybeSingle();
 if(checkError){$("#block-status").textContent="Unable to check your block status. Please try again.";return;}
 if(existing){showSuccess("This member was already on your block list.");return;}
 $("#confirm-block").disabled=false;
}
function showSuccess(message){$("#confirm-panel").hidden=true;$("#success-panel").hidden=false;$("#success-copy").textContent=message;$("#block-status").textContent="";}
$("#confirm-block").addEventListener("click",async()=>{
 if(!viewer||!target)return;const button=$("#confirm-block");button.disabled=true;button.textContent="Blocking…";
 const {error}=await supabase.from("user_blocks").insert({blocker_id:viewer.id,blocked_id:target.id});
 if(error){button.disabled=false;button.textContent="Block this member";$("#block-status").textContent=error.message;return;}
 showSuccess("You have blocked @"+target.username+". Friend requests and private messages between you are now restricted.");
});
await boot();