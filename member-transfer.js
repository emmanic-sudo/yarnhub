import { supabase } from "./yarnhub-client.js?v=20261212-shared-client";
const $=s=>document.querySelector(s);
const params=new URLSearchParams(location.search);
const target=(params.get("username")||"").trim().toLowerCase();
let recipient=null,viewer=null;
const fmt=n=>Number(n||0).toLocaleString("en-NG");
function say(message){$("#status").textContent=message;}
function limits(){const gold=$("#currency").value==="gold_coins";$("#per-limit").textContent=gold?"5 Gold Coins":"25,000 Credits";$("#daily-limit").textContent=gold?"10 Gold Coins":"50,000 Credits";$("#amount").max=gold?"5":"25000";}
async function load(){
 if(!target){say("No recipient selected. Open this page from a member profile.");$("#review-btn").disabled=true;return;}
 const {data:auth,error:authError}=await supabase.auth.getUser();
 if(authError||!auth.user){say("Please sign in to use wallet transfers.");$("#review-btn").disabled=true;return;}
 const {data:me,error:meError}=await supabase.from("profiles").select("id,username,display_name,member_number").eq("id",auth.user.id).maybeSingle();
 if(meError||!me){say("Your member profile could not be loaded.");$("#review-btn").disabled=true;return;} viewer=me;
 const {data:to,error:toError}=await supabase.from("profiles").select("id,username,display_name,member_number").ilike("username",target).maybeSingle();
 if(toError||!to){say("YarnHub member not found.");$("#review-btn").disabled=true;return;}recipient=to;
 $("#recipient-name").textContent=(to.display_name||to.username)+" (@"+to.username+")";
 $("#recipient-id").textContent=to.member_number?"Member ID: YH"+String(to.member_number).padStart(6,"0"):"";
 $("#back-profile").href="profile.html?username="+encodeURIComponent(to.username);
 if(to.id===me.id){say("You cannot send a transfer to your own account.");$("#review-btn").disabled=true;}
 const {data:wallet,error:walletError}=await supabase.rpc("yarnhub_get_profile_wallet_presence",{p_username:me.username});
 if(walletError||!wallet){say("Your wallet balances are temporarily unavailable.");$("#review-btn").disabled=true;return;}
 $("#my-credits").textContent=fmt(wallet.credits);$("#my-gold").textContent=fmt(wallet.gold_coins);
}
$("#currency").addEventListener("change",limits);
$("#transfer-form").addEventListener("submit",async event=>{
 event.preventDefault();if(!recipient||!viewer)return;
 const currency=$("#currency").value,amount=Number($("#amount").value);
 const cap=currency==="credits"?25000:5;
 if(!Number.isSafeInteger(amount)||amount<1||amount>cap){say("Enter a valid amount within the per-transfer limit.");return;}
 const label=currency==="credits"?"Credits":"Gold Coins";
 const confirmText="Send "+fmt(amount)+" "+label+" to @"+recipient.username+"? This transfer cannot be automatically reversed.";
 if(!window.confirm(confirmText))return;
 const button=$("#review-btn");button.disabled=true;button.textContent="Sending securely…";say("");
 try{
  const {data,error}=await supabase.rpc("yarnhub_send_member_currency",{p_recipient_username:recipient.username,p_currency:currency,p_amount:amount});
  if(error)throw error;
  say("Transfer successful. "+fmt(data.amount)+" "+label+" sent to @"+recipient.username+".");
  $("#amount").value="";
  const {data:wallet}=await supabase.rpc("yarnhub_get_profile_wallet_presence",{p_username:viewer.username});
  if(wallet){$("#my-credits").textContent=fmt(wallet.credits);$("#my-gold").textContent=fmt(wallet.gold_coins);}
 }catch(error){say(error.message||"Transfer could not be completed. Please try again.");}
 finally{button.disabled=false;button.textContent="Review transfer";}
});
limits();load();
