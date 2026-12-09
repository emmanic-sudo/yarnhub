import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
const SUPABASE_URL="https://ylikssojlqsbgrglcrdr.supabase.co";
const SUPABASE_PUBLISHABLE_KEY="sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA";
const supabase=createClient(SUPABASE_URL,SUPABASE_PUBLISHABLE_KEY);
const loginForm=document.querySelector("#login-form");
const registerForm=document.querySelector("#register-form");
const message=document.querySelector("#auth-message");
const loginTab=document.querySelector("#show-login");
const registerTab=document.querySelector("#show-register");
const COOLDOWN_KEY="yarnhub-registration-cooldown-until";
const COOLDOWN_MS=1800000;
document.querySelector("#year").textContent=new Date().getFullYear();
function showMessage(text,kind=""){message.textContent=text;message.className="auth-message"+(kind?" "+kind:"");}
function setMode(mode){const registering=mode==="register";loginForm.hidden=registering;registerForm.hidden=!registering;loginTab.classList.toggle("active",!registering);registerTab.classList.toggle("active",registering);loginTab.setAttribute("aria-selected",String(!registering));registerTab.setAttribute("aria-selected",String(registering));showMessage("");}
loginTab.addEventListener("click",()=>setMode("login"));
function cooldownLeft(){return Math.max(0,Number(localStorage.getItem(COOLDOWN_KEY)||0)-Date.now());}
function updateRegisterTab(){const left=cooldownLeft();registerTab.disabled=left>0;registerTab.textContent=left>0?"Register again in "+Math.ceil(left/60000)+"m":"Create account";}
registerTab.addEventListener("click",()=>{if(cooldownLeft()>0){showMessage("Please wait for the 30-minute registration period to finish.","error");return;}setMode("register");});
updateRegisterTab();window.setInterval(updateRegisterTab,15000);
loginForm.addEventListener("submit",async event=>{event.preventDefault();const form=new FormData(loginForm);const username=String(form.get("username")).trim().toLowerCase();const password=String(form.get("password"));const button=loginForm.querySelector('button[type="submit"]');button.disabled=true;button.textContent="Signing in…";showMessage("");try{const {data,error}=await supabase.functions.invoke("username-login",{body:{username,password}});if(error)throw new Error(data?.error||"Incorrect UserID or password.");if(!data?.session?.access_token||!data?.session?.refresh_token)throw new Error(data?.error||"We could not start your session. Please try again.");const {error:sessionError}=await supabase.auth.setSession({access_token:data.session.access_token,refresh_token:data.session.refresh_token});if(sessionError)throw sessionError;window.location.href="dashboard.html";}catch(error){showMessage(error.message||"Incorrect UserID or password.","error");}finally{button.disabled=false;button.textContent="Login to YarnHub";}});
registerForm.addEventListener("submit",async event=>{event.preventDefault();const form=new FormData(registerForm);const display_name=String(form.get("display_name")).trim();const username=String(form.get("username")).trim().toLowerCase();const country=String(form.get("country"));const email=String(form.get("email")).trim();const password=String(form.get("password"));const passwordAgain=String(form.get("password_again"));const birthday=String(form.get("birthday"));const sex=String(form.get("sex"));const location=String(form.get("location")).trim();const site_language=String(form.get("site_language"));const referred_by=String(form.get("referred_by")).trim();const button=registerForm.querySelector('button[type="submit"]');
if(!/^[a-z][a-z0-9_-]{3,19}$/.test(username)){showMessage("UserID must start with a letter and contain 4–20 lowercase letters, numbers, - or _.","error");return;}
const vulgarTerms=["fuck","shit","bitch","asshole","dick","pussy","cunt","nigger","nigga"];if(vulgarTerms.some(term=>username.includes(term))){showMessage("Please choose a different UserID. Vulgar words are not allowed.","error");return;}
if(!/^[a-z0-9_-]{4,}$/.test(password)){showMessage("Password must have at least 4 characters and use only a-z, 0-9, - or _.","error");return;}
if(password!==passwordAgain){showMessage("The two passwords do not match.","error");return;}
if(password===username||password===display_name.toLowerCase()||["1234","12345","123456","abcd","qwerty","password","1111","0000"].includes(password)){showMessage("Choose a stronger password. Do not use your nickname, UserID or an easy password.","error");return;}
button.disabled=true;button.textContent="Creating account…";showMessage("");try{const {data,error}=await supabase.auth.signUp({email,password,options:{data:{username,display_name,country,birthday,sex,location,site_language,referred_by}}});if(error)throw error;if(!data.session)throw new Error("Instant registration is not enabled yet. Please contact the YarnHub owner.");localStorage.setItem(COOLDOWN_KEY,String(Date.now()+COOLDOWN_MS));window.location.href="welcome.html";}catch(error){const msg=error.message||"We couldn't create your account. Please try again.";showMessage(msg.toLowerCase().includes("duplicate")?"That UserID is already taken. Please choose another.":msg,"error");}finally{button.disabled=false;button.textContent="Create my account";}});
document.querySelector("#forgot-button").addEventListener("click",async()=>{const email=window.prompt("Enter the email address you used when joining YarnHub. Email is only for password recovery, not login.");if(!email)return;const {error}=await supabase.auth.resetPasswordForEmail(email.trim(),{redirectTo:window.location.origin});showMessage(error?error.message:"If that email is registered, a password reset link is on its way.",error?"error":"success");});
const {data:{session}}=await supabase.auth.getSession();if(session)window.location.replace("dashboard.html");
