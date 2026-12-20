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
 const {data:plots,error:plotError}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,plot_status").eq("farm_id",farm.id).order("plot_number");
 if(plotError)throw plotError;
 const available=(plots||[]).filter(p=>p.plot_status==="empty");
 const options=$("#plant-options");options.replaceChildren();
 if(!available.length){showMessage("All three plots are occupied. Harvest a crop before planting another.",true);return;}
 for(const plot of available){
  const label=document.createElement("label");label.className="farm-plant-option";
  const radio=document.createElement("input");radio.type="radio";radio.name="plot";radio.value=plot.id;radio.required=true;
  const info=document.createElement("span");const strong=document.createElement("strong");strong.textContent="Plot "+plot.plot_number;
  const small=document.createElement("small");small.textContent="Empty · Free to plant";
  info.append(strong,small);label.append(radio,info);options.append(label);
 }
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
