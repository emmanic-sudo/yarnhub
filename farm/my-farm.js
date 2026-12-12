import { supabase } from "../yarnhub-client.js?v=20261212-farm";
const $ = (selector) => document.querySelector(selector);
const fmt = (value) => new Intl.NumberFormat("en-NG").format(Number(value||0));
const cropNames={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
async function boot(){
  const {data:{session},error:sessionError}=await supabase.auth.getSession();
  if(sessionError)throw sessionError;
  if(!session){location.replace("../index.html");return;}
  const {data:farm,error}=await supabase.from("yarnhub_farms").select("id,farm_name,level,available_fp,lifetime_fp").maybeSingle();
  if(error)throw error;
  if(!farm){$("#farm-status").textContent="You haven't created your farm yet.";$("#farm-plots").innerHTML='<p class="farm-muted">Create your farm first.</p><a class="farm-button" href="index.html">Create my farm</a>';return;}
  $("#my-farm-name").textContent=farm.farm_name;
  $("#my-farm-subtitle").textContent="Level "+fmt(farm.level)+" · "+fmt(farm.available_fp)+" Farm Points";
  const {data:plots,error:plotsError}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,plot_status,crop_key,planted_at").eq("farm_id",farm.id).order("plot_number");
  if(plotsError)throw plotsError;
  const grid=$("#farm-plots");grid.replaceChildren();
  for(const plot of plots||[]){
    const card=document.createElement("article");card.className="farm-plot";
    const icon=document.createElement("div");icon.className="farm-plot-icon";icon.textContent=plot.crop_key?({chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"}[plot.crop_key]||"🌱"):"🌱";
    const title=document.createElement("strong");title.textContent="Plot "+plot.plot_number;
    const status=document.createElement("span");status.textContent=plot.crop_key?(cropNames[plot.crop_key]||plot.crop_key)+" · Planted": "Empty land";
    card.append(icon,title,status);
    if(plot.plot_status==="empty"){
      const link=document.createElement("a");link.className="farm-plot-action";link.href="crop-selection.html";link.textContent="Choose a free crop";card.append(link);
    }else if(plot.planted_at){
      const time=document.createElement("small");time.className="farm-plot-time";time.textContent="Planted "+new Date(plot.planted_at).toLocaleString();card.append(time);
    }
    grid.append(card);
  }
  $("#farm-status").textContent="Farm Level "+fmt(farm.level)+" · Available FP "+fmt(farm.available_fp)+" · Lifetime FP "+fmt(farm.lifetime_fp);
  $("#my-farm-message").textContent="Planting is free. No Farm Points were deducted.";
}
boot().catch(error=>{console.error("My Farm:",error);$("#farm-status").textContent=error.message||"Could not load your farm. Please refresh.";});
