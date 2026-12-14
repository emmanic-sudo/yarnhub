import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $ = (selector) => document.querySelector(selector);
const number = (value) => new Intl.NumberFormat("en-NG").format(Number(value || 0));
const message = $("#farm-message");
function showMessage(value, error=false){message.textContent=value;message.classList.toggle("farm-error",error);}
async function boot(){
  const {data:{session},error:sessionError}=await supabase.auth.getSession();
  if(sessionError)throw sessionError;
  if(!session){location.replace("../index.html");return;}
  $("#farm-subtitle").textContent="Checking your farm…";
  const {data:farm,error}=await supabase.from("yarnhub_farms").select("id,farm_name,level,available_fp,lifetime_fp").maybeSingle();
  if(error)throw error;
  if(!farm){
    $("#farm-subtitle").textContent="Your own farm is ready to be created.";
    $("#farm-create-card").hidden=false;
    $("#farm-name").focus({preventScroll:true});
    return;
  }
  paintFarm(farm);
}
function paintFarm(farm){
  $("#farm-title").textContent=farm.farm_name;
  $("#farm-subtitle").textContent="Welcome back to your farm.";
  $("#farm-overview").hidden=false;
  $("#farm-level").textContent=number(farm.level);
  $("#farm-fp").textContent=number(farm.available_fp);
  $("#farm-lifetime").textContent=number(farm.lifetime_fp);
  $("#farm-name-display").textContent="Farm name: "+farm.farm_name;
  $("#farm-create-card").hidden=true;
}
$("#farm-create-form").addEventListener("submit",async event=>{
  event.preventDefault();
  const button=event.currentTarget.querySelector("button[type=submit]");
  const farmName=$("#farm-name").value.trim();
  if(farmName.length<3||farmName.length>24){showMessage("Farm names must be 3–24 characters.",true);return;}
  button.disabled=true;button.textContent="Creating your farm…";showMessage("");
  try{
    const {data:{session}}=await supabase.auth.getSession();
    if(!session)throw new Error("Your session has ended. Please sign in again.");
    const {data:farm,error}=await supabase.from("yarnhub_farms").insert({user_id:session.user.id,farm_name:farmName}).select("id,farm_name,level,available_fp,lifetime_fp").single();
    if(error)throw error;
    const {data:plots,error:plotsError}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,plot_status").eq("farm_id",farm.id).order("plot_number");
    if(plotsError)throw plotsError;
    if(plots?.length!==3)throw new Error("Your farm was created, but its starter plots could not be confirmed. Please refresh this page.");
    paintFarm(farm);showMessage("Your farm and 3 starter plots have been created!");
  }catch(error){
    const raw=error.message||"We couldn't create your farm.";
    showMessage(raw.toLowerCase().includes("yarnhub_farms_name_lower_uidx")||raw.toLowerCase().includes("duplicate key")?"That farm name is already taken. Please choose another.":raw,true);
  }finally{button.disabled=false;button.textContent="Create my farm";}
});
boot().catch(error=>{console.error("YarnHub Farm:",error);$("#farm-subtitle").textContent="We couldn't load your farm.";showMessage(error.message||"Please refresh and try again.",true);});
