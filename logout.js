import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";
const question=document.querySelector("#logout-question");
const cancel=document.querySelector("#cancel-logout");
const confirm=document.querySelector("#confirm-logout");
const errorBox=document.querySelector("#logout-error");
let username="DON_EMMANIC";
let busy=false;
function setError(message){errorBox.textContent=message;}
function goBack(){
 if(document.referrer){
  try{const previous=new URL(document.referrer);if(previous.origin===location.origin&&previous.pathname!==location.pathname){location.replace(previous.href);return;}}catch(e){}
 }
 location.replace("dashboard.html");
}
async function start(){
 try{
  const {data,error}=await supabase.auth.getSession();
  if(error)throw error;
  if(!data?.session){location.replace("index.html");return;}
  const {data:profile}=await supabase.from("profiles").select("username").eq("id",data.session.user.id).maybeSingle();
  if(profile?.username)username=String(profile.username).toUpperCase();
  question.textContent=username+" are you sure you want to log out?";
 }catch(e){setError("We couldn't verify your sign-in. Please reload and try again.");confirm.disabled=true;console.warn("YH logout confirmation:",e);}
}
cancel.addEventListener("click",()=>{if(!busy)goBack();});
confirm.addEventListener("click",async()=>{
 if(busy)return;
 busy=true;confirm.disabled=true;cancel.disabled=true;confirm.textContent="Please wait…";setError("");
 try{
  const {error}=await supabase.auth.signOut({scope:"local"});
  const check=await supabase.auth.getSession();
  if(check.error)throw check.error;
  if(check.data?.session)throw error||new Error("The local session is still active.");
  try{sessionStorage.setItem("yh_logout_name",username);}catch(e){}
  location.replace("goodbye.html");
 }catch(e){
  busy=false;confirm.disabled=false;cancel.disabled=false;confirm.textContent="YesYes";
  setError("We couldn't safely end your session. Please check your connection and try again.");
  console.error("YH sign out failed:",e);
 }
});
start();