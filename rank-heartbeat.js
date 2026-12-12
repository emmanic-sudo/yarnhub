import { supabase } from "./yarnhub-client.js?v=20261212-shared-client";

let running=false;
async function beat(){
 if(running||document.visibilityState!=="visible")return;
 running=true;
 try{
  const {data:{session}}=await supabase.auth.getSession();
  if(session?.user){
   const {error}=await supabase.rpc("yarnhub_rank_heartbeat");
   if(error)console.warn("YarnHub rank heartbeat:",error.message);
  }
 }finally{running=false;}
}
supabase.auth.onAuthStateChange((_event,session)=>{if(session?.user)beat();});
beat();
setInterval(beat,60000);
document.addEventListener("visibilitychange",()=>{if(document.visibilityState==="visible")beat();});
