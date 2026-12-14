import { supabase } from "./yarnhub-client.js?v=20261214-dedicated-register";
const registerForm=document.querySelector("#register-form");
const message=document.querySelector("#auth-message");
document.querySelector("#year").textContent=new Date().getFullYear();
function showMessage(text,kind=""){message.textContent=text;message.className="auth-message"+(kind?" "+kind:"");}
registerForm.addEventListener("submit",async event=>{
 event.preventDefault();
 const form=new FormData(registerForm);
 const username=String(form.get("username")).trim().toLowerCase();
 const country=String(form.get("country"));
 const email=String(form.get("email")).trim();
 const password=String(form.get("password"));
 const passwordAgain=String(form.get("password_again"));
 const birthday=String(form.get("birthday"));
 const sex=String(form.get("sex"));
 const location=String(form.get("location")).trim();
 const site_language=String(form.get("site_language"));
 const referred_by=String(form.get("referred_by")).trim();
 const termsAccepted=form.get("terms_accepted")==="yes";
 const button=registerForm.querySelector('button[type="submit"]');
 if(!/^[a-z][a-z0-9_-]{3,19}$/.test(username)){showMessage("UserID must start with a letter and contain 4–20 lowercase letters, numbers, - or _.","error");return;}
 const vulgarTerms=["fuck","shit","bitch","asshole","dick","pussy","cunt","nigger","nigga"];
 if(vulgarTerms.some(term=>username.includes(term))){showMessage("Please choose a different UserID. Vulgar words are not allowed.","error");return;}
 if(!/^[a-z0-9_-]{6,}$/.test(password)){showMessage("Password must have at least 6 characters and use only a-z, 0-9, - or _.","error");return;}
 if(password!==passwordAgain){showMessage("The two passwords do not match.","error");return;}
 if(!termsAccepted){showMessage("Please tick the box to agree to the Terms of Service and Privacy Policy.","error");return;}
 if(password===username||["1234","12345","123456","abcd","qwerty","password","1111","0000"].includes(password)){showMessage("Choose a stronger password. Do not use your nickname, UserID or an easy password.","error");return;}
 button.disabled=true;button.textContent="Creating account…";showMessage("");
 try{
  const {data,error}=await supabase.auth.signUp({email,password,options:{data:{username,country,birthday,sex,location,site_language,referred_by,terms_accepted_at:new Date().toISOString()}}});
  if(error)throw error;
  if(!data.user)throw new Error("YarnHub could not create your account. Please try again.");
  if(!data.session){showMessage("Your account request was received. Please check your email and confirm your address, then return to YarnHub to log in. If you do not see the email, check Spam or Promotions.","success");registerForm.reset();return;}
  window.location.href="welcome.html";
 }catch(error){
  const msg=error.message||"We couldn't create your account. Please try again.";
  showMessage(msg.toLowerCase().includes("duplicate")?"That UserID is already taken. Please choose another.":msg,"error");
 }finally{button.disabled=false;button.textContent="Create my account";}
});
const {data:{session}}=await supabase.auth.getSession();
if(session)window.location.replace("dashboard.html");
