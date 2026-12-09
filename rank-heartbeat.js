import {createClient} from "https://esm.sh/@supabase/supabase-js@2.120.0";
const db=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
let running=false;
async function beat(){
 if(running||document.visibilityState!=="visible")return;
 running=true;
 try{
  const {data:{session}}=await db.auth.getSession();
  if(session?.user){
   const {error}=await db.rpc("yarnhub_rank_heartbeat");
   if(error)console.warn("YarnHub rank heartbeat:",error.message);
  }
 }finally{running=false;}
}
db.auth.onAuthStateChange((_event,session)=>{if(session?.user)beat();});
beat();
setInterval(beat,60000);
document.addEventListener("visibilitychange",()=>{if(document.visibilityState==="visible")beat();});
