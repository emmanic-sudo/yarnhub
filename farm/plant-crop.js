import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s);
const crops={
 chili:{name:"Chili",level:1,icon:"🌶️"},beet:{name:"Beet",level:2,icon:"🫜"},
 pumpkin:{name:"Pumpkin",level:15,icon:"🎃"},pineapple:{name:"Pineapple",level:30,icon:"🍍"},
 apple:{name:"Apple",level:60,icon:"🍎"},orange:{name:"Orange",level:100,icon:"🍊"},
 grapes:{name:"Grapes",level:200,icon:"🍇"},strawberry:{name:"Strawberry",level:500,icon:"🍓"},
 watermelon:{name:"Watermelon",level:1000,icon:"🍉"}
};
let selectedCrop=null;
let farm=null;
function showMessage(message,isError=false){$("#plant-message").textContent=message;$("#plant-message").classList.toggle("farm-error",isError);}
async function boot(){
 const key=new URLSearchParams(location.search).get("crop")?.toLowerCase();
 selectedCrop=crops[key]?key:null;
 if(!selectedCrop){showMessage("Choose a crop from the crop catalogue first.",true);$("#plant-options").replaceChildren();return;}
 $("#plant-title").textContent=crops[key].icon+" Plant "+crops[key].name;
 const {data:{session},error:authError}=await supabase.auth.getSession();
 if(authError)throw authError;if(!session){location.replace("../index.html");return;}
 const {data,error}=await supabase.from("yarnhub_farms").select("id,farm_name,level,chili_welcome_claimed").maybeSingle();
 if(error)throw error;if(!data){showMessage("Create your farm before planting.",true);return;}farm=data;
 $("#plant-subtitle").textContent=farm.farm_name+" · Level "+farm.level;
 if(Number(farm.level)<crops[key].level){showMessage("This crop unlocks at Level "+crops[key].level+".",true);return;}
 if(key==="chili"&&farm.chili_welcome_claimed){showMessage("Chili is your one-time welcome crop. It has already been used and cannot be planted again.",true);return;}
 const {data:plot,error:plotError}=await supabase.from("yarnhub_farm_plots")
  .select("id,plot_number,plot_status,crop_key").eq("farm_id",farm.id).eq("plot_number",1).maybeSingle();
 if(plotError)throw plotError;
 const options=$("#plant-options");options.replaceChildren();
 if(!plot){showMessage("Your farm field is not ready yet. Please contact support.",true);return;}
 if(plot.plot_status!=="empty"||plot.crop_key){
  showMessage("Your single field is occupied. Finish harvesting your current crop before planting another.",true);
  return;
 }
 const hidden=document.createElement("input");hidden.type="hidden";hidden.name="plot";hidden.value=plot.id;
 const info=document.createElement("p");info.className="farm-muted";info.textContent="Your single field · Empty · Free to plant";
 options.append(hidden,info);
 $("#plant-submit").disabled=false;
}
$("#plant-form").addEventListener("submit",async event=>{
 event.preventDefault();
 const plotId=new FormData(event.currentTarget).get("plot");
 if(!plotId||!selectedCrop||!farm)return;
 $("#plant-submit").disabled=true;showMessage("Planting your crop…");
 try{
  const {data,error}=await supabase.rpc("yarnhub_plant_crop",{p_plot_id:plotId,p_crop_key:selectedCrop});
  if(error)throw error;
  showMessage(crops[selectedCrop].name+" planted successfully! Cost: 0 FP.");
  $("#plant-options").replaceChildren();
  const link=document.createElement("a");link.className="farm-button";link.href="my-farm.html";link.textContent="View My Farm";$("#plant-options").append(link);
 }catch(error){showMessage(error.message||"Could not plant this crop. Please refresh and try again.",true);$("#plant-submit").disabled=false;}
});
boot().catch(error=>{console.error("Plant crop:",error);showMessage(error.message||"Could not load planting page.",true);});
