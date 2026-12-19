import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s),params=new URLSearchParams(location.search),target=(params.get("username")||"").trim().toLowerCase();
let recipient=null,viewer=null,wallet=null;
const fmt=n=>Number(n||0).toLocaleString("en-NG");
function say(s){$("#status").textContent=s;}
function preview(){const amount=Math.max(0,Math.floor(Number($("#amount").value)||0));const fee=Math.ceil(amount*.02);$("#fee-preview").textContent=fmt(fee)+" YC";$("#total-preview").textContent=fmt(amount+fee)+" YC";}
async function load(){
 if(!target){say("No recipient selected. Open this page from a member profile.");$("#send-btn").disabled=true;return;}
 const {data:auth}=await supabase.auth.getUser();if(!auth?.user){say("Please sign in to transfer YC.");$("#send-btn").disabled=true;return;}
 const {data:me,error:meError}=await supabase.from("profiles").select("id,username,display_name,member_number").eq("id",auth.user.id).maybeSingle();
 if(meError||!me){say("Your member profile could not be loaded.");$("#send-btn").disabled=true;return;}viewer=me;
 const {data:to,error:toError}=await supabase.from("profiles").select("id,username,display_name,member_number").ilike("username",target).maybeSingle();
 if(toError||!to){say("YarnHub member not found.");$("#send-btn").disabled=true;return;}recipient=to;
 $("#recipient-name").textContent=(to.display_name||to.username)+" (@"+to.username+")";
 $("#recipient-id").textContent=to.member_number?"Member ID: YH"+String(to.member_number).padStart(6,"0"):"";
 if(to.id===me.id){say("You cannot send YC to your own account.");$("#send-btn").disabled=true;}
 const {data:balance,error}=await supabase.rpc("yarnhub_my_wallet");if(error){say("Your wallet is temporarily unavailable.");$("#send-btn").disabled=true;return;}
 wallet=balance;$("#my-yc").textContent=fmt(wallet.yarnhub_coins)+" YC";
 if(wallet.yc_wallet_frozen){say("Your YC wallet is frozen. Transfers are disabled.");$("#send-btn").disabled=true;}
}
$("#amount").addEventListener("input",preview);
$("#transfer-form").addEventListener("submit",async e=>{
 e.preventDefault();if(!recipient||!wallet)return;
 const amount=Number($("#amount").value);
 if(!Number.isSafeInteger(amount)||amount<100||amount>100000){say("Transfers must be between 100 and 100,000 YC.");return;}
 const fee=Math.ceil(amount*.02),total=amount+fee;
 if(wallet.yarnhub_coins<total){say("You need "+fmt(total)+" YC including the "+fmt(fee)+" YC fee.");return;}
 if(!confirm("Send "+fmt(amount)+" YC to @"+recipient.username+"?\nTransfer fee: "+fmt(fee)+" YC\nTotal deducted: "+fmt(total)+" YC"))return;
 const button=$("#send-btn");button.disabled=true;button.textContent="Sending securely…";say("");
 try{
  const {data,error}=await supabase.rpc("yarnhub_transfer_yc",{p_recipient_username:recipient.username,p_amount:amount});
  if(error)throw error;
  say("Transfer successful. "+fmt(data.amount_yc)+" YC sent to @"+recipient.username+". Fee: "+fmt(data.fee_yc)+" YC.");
  wallet.yarnhub_coins=data.sender_balance_yc;$("#my-yc").textContent=fmt(wallet.yarnhub_coins)+" YC";$("#amount").value="";preview();
 }catch(error){say(error.message||"Transfer could not be completed.");}
 finally{button.disabled=false;button.textContent="Review and Send YC";}
});
preview();load();
