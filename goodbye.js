import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";
const title=document.querySelector("#goodbye-title");
async function verifySignedOut(){
 try{
  const {data,error}=await supabase.auth.getSession();
  if(error)throw error;
  if(data?.session){location.replace("dashboard.html");return;}
  let name="DON_EMMANIC";
  try{name=sessionStorage.getItem("yh_logout_name")||name;sessionStorage.removeItem("yh_logout_name");}catch(e){}
  title.textContent="Good bye "+name;
 }catch(error){
  console.warn("YH goodbye session verification:",error);
  location.replace("index.html");
 }
}
verifySignedOut();