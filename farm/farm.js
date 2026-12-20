import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $ = selector => document.querySelector(selector);
const number = value => new Intl.NumberFormat("en-NG").format(Number(value || 0));
const cropNames = {chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const cropIcons = {chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
const message = $("#farm-message");
function showMessage(value,error=false){if(!message)return;message.textContent=value;message.classList.toggle("farm-error",error);}

function showCurrentCrop(plots){
  const card=$("#farm-current-card");
  const target=$("#farm-current-crop");
  card.hidden=false;
  const active=(plots||[]).filter(p=>p.crop_key && ["planted","growing","mature"].includes(p.plot_status));
  target.replaceChildren();
  const icon=document.createElement("div");
  icon.className="farm-current-icon";
  const info=document.createElement("div");
  if(!active.length){
    icon.textContent="🌱";
    const title=document.createElement("strong");title.textContent="Your land is ready";
    const detail=document.createElement("small");detail.textContent="No crop is currently growing. Choose an unlocked crop to plant for free.";
    info.append(title,detail);
  }else{
    const plot=active[0];
    icon.textContent=cropIcons[plot.crop_key]||"🌱";
    const title=document.createElement("strong");title.textContent=(cropNames[plot.crop_key]||plot.crop_key)+" · "+(plot.plot_status==="mature"?"Ready to harvest":plot.plot_status==="growing"?"Growing":"Recently planted");
    const detail=document.createElement("small");detail.textContent=active.length>1?"There are multiple legacy active plot records. Open My Farm to review them.":"Your crop is growing on the farm.";
    info.append(title,detail);
  }
  target.append(icon,info);
}

async function loadFarmPlots(farm){
  const {data:plots,error}=await supabase.from("yarnhub_farm_plots")
    .select("id,plot_number,plot_status,crop_key,planted_at,ready_at,growth_progress")
    .eq("farm_id",farm.id).order("plot_number");
  if(error)throw error;
  showCurrentCrop(plots||[]);
}

function paintFarm(farm){
  $("#farm-title").textContent=farm.farm_name;
  $("#farm-subtitle").textContent="Welcome back. Your next harvest starts here.";
  $("#farm-overview").hidden=false;
  $("#farm-sections").hidden=false;
  $("#farm-dashboard-note").hidden=false;
  $("#farm-level").textContent=number(farm.level);
  $("#farm-fp").textContent=number(farm.available_fp);
  $("#farm-create-card").hidden=true;
}

async function boot(){
  const {data:{session},error:sessionError}=await supabase.auth.getSession();
  if(sessionError)throw sessionError;
  if(!session){location.replace("../index.html");return;}
  $("#farm-subtitle").textContent="Checking your farm…";
  const {data:farm,error}=await supabase.from("yarnhub_farms")
    .select("id,farm_name,level,available_fp").maybeSingle();
  if(error)throw error;
  if(!farm){
    $("#farm-title").textContent="Start your farming journey";
    $("#farm-subtitle").textContent="Create your farm to get started.";
    $("#farm-create-card").hidden=false;
    $("#farm-name").focus({preventScroll:true});
    return;
  }
  paintFarm(farm);
  await loadFarmPlots(farm);
}

$("#farm-create-form").addEventListener("submit",async event=>{
  event.preventDefault();
  const button=event.currentTarget.querySelector('button[type="submit"]');
  const farmName=$("#farm-name").value.trim();
  if(farmName.length<3||farmName.length>24){showMessage("Farm names must be 3–24 characters.",true);return;}
  button.disabled=true;button.textContent="Creating your farm…";showMessage("");
  try{
    const {data:{session}}=await supabase.auth.getSession();
    if(!session)throw new Error("Your session has ended. Please sign in again.");
    const {data:farm,error}=await supabase.from("yarnhub_farms")
      .insert({user_id:session.user.id,farm_name:farmName})
      .select("id,farm_name,level,available_fp").single();
    if(error)throw error;
    const {data:plots,error:plotsError}=await supabase.from("yarnhub_farm_plots")
      .select("id,plot_number,plot_status").eq("farm_id",farm.id).order("plot_number");
    if(plotsError)throw plotsError;
    if(!plots?.length)throw new Error("Your farm was created, but its land setup could not be confirmed. Please refresh this page.");
    paintFarm(farm);
    showCurrentCrop(plots);
    showMessage("Your farm is ready. You can now choose a crop to plant for free.");
  }catch(error){
    const raw=error.message||"We couldn't create your farm.";
    showMessage(raw.toLowerCase().includes("duplicate key")?"That farm name is already taken. Please choose another.":raw,true);
  }finally{button.disabled=false;button.textContent="Create my farm";}
});

boot().catch(error=>{
  console.error("YarnHub Farm Dashboard:",error);
  $("#farm-subtitle").textContent="We couldn't load your farm.";
  showMessage(error.message||"Please refresh and try again.",true);
});
