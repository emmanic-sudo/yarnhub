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
