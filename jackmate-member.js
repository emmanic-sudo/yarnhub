import {supabase} from "./yarnhub-client.js?v=20261212-shared-client";
const $=s=>document.querySelector(s);
const target=new URLSearchParams(location.search).get("user");
const {data:{session}}=await supabase.auth.getSession();
if(!session){location.replace("index.html");throw new Error("Sign in required");}
if(!target||target===session.user.id){location.replace("chat.html");throw new Error("Choose another member");}
const {data:member,error}=await supabase.from("profiles").select("id,username,display_name").eq("id",target).single();
if(error||!member){$("#member-name").textContent="Member unavailable";$("#member-idle").textContent="Offline";throw new Error("Member not found");}
$("#member-name").textContent=member.display_name||member.username;
$("#member-profile").href="profile.html?username="+encodeURIComponent(member.username);
const channel=supabase.channel("presence-jack-n-mate-member-actions",{config:{presence:{key:session.user.id+"-"+Math.random().toString(36).slice(2)}}});
function renderIdle(){
 const rows=Object.values(channel.presenceState()||{}).flat();
 const online=rows.find(x=>x.user_id===target);
 if(!online){$("#member-idle").textContent="Offline";return;}
 const seconds=Math.max(0,Math.floor((Date.now()-new Date(online.last_activity||online.seen_at||Date.now()).getTime())/1000));
 if(seconds<60)$("#member-idle").textContent=seconds+" Seconds";
 else {const mins=Math.floor(seconds/60),rest=seconds%60;$("#member-idle").textContent=mins+" Minute"+(mins===1?"":"s")+(rest?" "+rest+" Seconds":"");}
}
channel.on("presence",{event:"sync"},renderIdle).subscribe(async status=>{
 if(status==="SUBSCRIBED"){
  const {data:me}=await supabase.from("profiles").select("username,display_name").eq("id",session.user.id).single();
  const {data:roleData}=await supabase.rpc("yarnhub_get_my_chat_role");
  const role=typeof roleData==="string"?roleData:(roleData?.role||"member");
  await channel.track({user_id:session.user.id,username:me?.username||"member",display_name:me?.display_name||me?.username||"Member",role});
  renderIdle();
 }
});
const ticker=setInterval(renderIdle,1000);
window.addEventListener("pagehide",()=>{clearInterval(ticker);supabase.removeChannel(channel);});
