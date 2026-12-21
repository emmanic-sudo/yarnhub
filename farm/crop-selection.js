import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $ = (selector) => document.querySelector(selector);
const fmt = (value) => new Intl.NumberFormat("en-NG").format(Number(value || 0));
const crops = [
  {name:"Chili",level:1,profit:10000,icon:"🌶️",note:"One-time welcome crop"},
  {name:"Beet",level:2,profit:1000,icon:"🫜"},
  {name:"Pumpkin",level:15,profit:1500,icon:"🎃"},
  {name:"Pineapple",level:30,profit:2000,icon:"🍍"},
  {name:"Apple",level:60,profit:4000,icon:"🍎"},
  {name:"Orange",level:100,profit:8000,icon:"🍊"},
  {name:"Grapes",level:200,profit:15000,icon:"🍇"},
  {name:"Strawberry",level:500,profit:30000,icon:"🍓"},
  {name:"Watermelon",level:1000,profit:40000,icon:"🍉",note:"Elite crop"}
];
function renderCrops(level,chiliClaimed){
  const list=$("#crop-list");list.replaceChildren();
  let unlocked=0;
  for(const crop of crops){
    const usedWelcomeCrop=crop.name==="Chili"&&chiliClaimed;
    const available=level>=crop.level&&!usedWelcomeCrop;
    if(available)unlocked++;
    const card=available?document.createElement("a"):document.createElement("article");card.className="farm-crop-card"+(available?" is-unlocked":" is-locked");if(available){card.href="plant-crop.html?crop="+encodeURIComponent(crop.name.toLowerCase());card.setAttribute("aria-label","Plant "+crop.name+" in your single field for free");}
    const art=document.createElement("div");art.className="farm-crop-art";art.textContent=crop.icon;
    const details=document.createElement("div");details.className="farm-crop-details";
    const name=document.createElement("strong");name.textContent=crop.name;
    const meta=document.createElement("span");meta.textContent=crop.level===1?"Available from the start":"Unlock at Level "+fmt(crop.level);
    const profit=document.createElement("span");profit.className="farm-crop-profit";profit.textContent=crop.profit===null?"Starter crop · reward details coming with planting": "Harvest profit: "+fmt(crop.profit)+" FP";const usage=document.createElement("span");usage.className="farm-crop-profit";usage.textContent=crop.note||"Uses 1 plot";
    details.append(name,meta,profit,usage);
    const state=document.createElement("span");state.className="farm-crop-state";state.textContent=usedWelcomeCrop?"WELCOME USED":available?"UNLOCKED":"LOCKED";
    card.append(art,details,state);list.append(card);
  }
  $("#crop-unlocked").textContent=unlocked+" / "+crops.length;
}
async function boot(){
  const {data:{session},error:sessionError}=await supabase.auth.getSession();
  if(sessionError)throw sessionError;
  if(!session){location.replace("../index.html");return;}
  const {data:farm,error}=await supabase.from("yarnhub_farms").select("level,farm_name,chili_welcome_claimed").maybeSingle();
  if(error)throw error;
  if(!farm){
    $("#crop-subtitle").textContent="Create your farm before choosing crops.";
    $("#crop-message").textContent="No farm found yet. Visit Farm Home to create your farm.";
    $("#crop-list").replaceChildren();
    const link=document.createElement("a");link.className="farm-button";link.href="index.html";link.textContent="Go to Farm Home";
    $("#crop-list").append(link);
    $("#crop-level").textContent="—";$("#crop-unlocked").textContent="0 / "+crops.length;
    return;
  }
  const level=Number(farm.level)||1;
  $("#crop-subtitle").textContent=farm.farm_name+" · One field · Crop access is based on your current level.";
  $("#crop-level").textContent=fmt(level);
  renderCrops(level,Boolean(farm.chili_welcome_claimed));
}
boot().catch(error=>{console.error("YarnHub crop catalogue:",error);$("#crop-subtitle").textContent="We couldn't load your crop catalogue.";$("#crop-message").textContent=error.message||"Please refresh and try again.";$("#crop-message").classList.add("farm-error");});
