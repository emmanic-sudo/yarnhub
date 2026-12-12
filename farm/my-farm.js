import { supabase } from "../yarnhub-client.js?v=20261212-farm";
const $=s=>document.querySelector(s),fmt=v=>new Intl.NumberFormat("en-NG").format(Number(v||0));
const names={chili:"Chili",beet:"Beet",pumpkin:"Pumpkin",pineapple:"Pineapple",apple:"Apple",orange:"Orange",grapes:"Grapes",strawberry:"Strawberry",watermelon:"Watermelon"};
const icons={chili:"🌶️",beet:"🫜",pumpkin:"🎃",pineapple:"🍍",apple:"🍎",orange:"🍊",grapes:"🍇",strawberry:"🍓",watermelon:"🍉"};
async function boot(){
 const {data:{session},error:se}=await supabase.auth.getSession();if(se)throw se;if(!session){location.replace("../index.html");return;}
 const {data:farm,error}=await supabase.from("yarnhub_farms").select("id,farm_name,level,available_fp,lifetime_fp").maybeSingle();if(error)throw error;
 if(!farm){$("#farm-status").textContent="You haven't created your farm yet."=$("#farm-status").textContent;$("#farm-plots").innerHTML='<p class="farm-muted">Create your farm first.</p><a class="farm-button" href="index.html">Create my farm</a>';return;}
 $("#my-farm-name").textContent=farm.farm_name;$("#my-farm-subtitle").textContent="Level "+fmt(farm.level)+" · "+fmt(farm.available_fp)+" Farm Points";
 const {data:plots,error:pe}=await supabase.from("yarnhub_farm_plots").select("id,plot_number,plot_status,crop_key,planted_at,growth_progress,growth_completed_at").eq("farm_id",farm.id).order("plot_number");if(pe)throw pe;
 const grid=$("#farm-plots");grid.replaceChildren();
 for(const p of plots||[]){const c=document.createElement("article");c.className="farm-plot";const i=document.createElement("div");i.className="farm-plot-icon";i.textContent=p.crop_key?(icons[p.crop_key]||"🌱"):"🌱";const t=document.createElement("strong");t.textContent="Plot "+p.plot_number;const st=document.createElement("span");st.textContent=p.crop_key?(names[p.crop_key]||p.crop_key):"Empty land";c.append(i,t,st);
 if(p.plot_status==="empty"){const a=document.createElement("a");a.className="farm-plot-action";a.href="crop-selection.html";a.textContent="Choose a free crop";c.append(a);}
 else if(p.crop_key){const progress=document.createElement("small");progress.className="farm-plot-time";progress.textContent=Number(p.growth_progress||0)+"% growth";c.append(progress);const a=document.createElement("a");a.className="farm-plot-action";a.href="plot-details.html?plot="+encodeURIComponent(p.id);a.textContent="Open plantation";c.append(a);if(p.growth_completed_at){const dt=document.createElement("small");dt.className="farm-plot-time";dt.textContent="Growth completed "+new Date(p.growth_completed_at).toLocaleString();c.append(dt);}}
 grid.append(c);}
 $("#farm-status").textContent="Farm Level "+fmt(farm.level)+" · Available FP "+fmt(farm.available_fp)+" · Lifetime FP "+fmt(farm.lifetime_fp);
 $("#my-farm-message").textContent="Planting is free. Water, fertilizer and boost actions grow your crops while you are offline.";
}
boot().catch(e=>{$("#farm-status").textContent=e.message||"Could not load your farm. Please refresh.";console.error("My Farm:",e);});
