import { supabase } from "./yarnhub-client.js?v=20261212-shared-client";

let running=false;
async function beat(sessionOverride=null){
 if(running||document.visibilityState!=="visible")return;
 running=true;
 try{
  const session=sessionOverride??(await supabase.auth.getSession()).data?.session;
  if(session?.user){
   const {error}=await supabase.rpc("yarnhub_rank_heartbeat");
   if(error)console.warn("YarnHub rank heartbeat:",error.message);
  }
 }finally{running=false;}
}
supabase.auth.onAuthStateChange((_event,session)=>{if(session?.user)beat(session);});
beat();
setInterval(beat,60000);
document.addEventListener("visibilitychange",()=>{if(document.visibilityState==="visible")beat();});
