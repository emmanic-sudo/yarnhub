import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s),fmt=n=>new Intl.NumberFormat("en-NG").format(Number(n||0));
const key=new URLSearchParams(location.search).get("animal");
let state=null,busy=false;
function message(t,error=false){const e=$("#purchase-message");e.textContent=t||"";e.classList.toggle("farm-error",error);}
function render(){
 const box=$("#purchase-content");box.replaceChildren();
 const farm=state?.farm,animal=(state?.catalog||[]).find(a=>a.animal_key===key);
 if(!animal){message("This animal could not be found in the Farm catalogue.",true);return;}
 $("#purchase-title").textContent=animal.animal_name;
 $("#purchase-subtitle").textContent="Review your animal details and Farm Points before purchase.";
 const wrap=document.createElement("div");wrap.className="animal-purchase-layout";
 const art=document.createElement("div");art.className="animal-purchase-art";art.textContent=animal.icon||"🐾";
 const info=document.createElement("div");info.className="animal-purchase-info";
 const name=document.createElement("h2");name.textContent=animal.animal_name;
 const product=document.createElement("p");product.textContent="Produces: "+animal.product_name;
 const unlock=document.createElement("div");unlock.className="animal-purchase-detail";unlock.innerHTML="<span>Unlock level</span><strong>Level "+fmt(animal.unlock_level)+"</strong>";
 const price=document.createElement("div");price.className="animal-purchase-detail";price.innerHTML="<span>Purchase price</span><strong>"+fmt(animal.price_fp)+" FP</strong>";
 const yieldInfo=document.createElement("div");yieldInfo.className="animal-purchase-detail";yieldInfo.innerHTML="<span>Product value</span><strong>"+fmt(animal.product_gold_coins)+" Gold Coins each</strong>";
 info.append(name,product,unlock,price,yieldInfo);wrap.append(art,info);box.append(wrap);
 const wallet=document.createElement("div");wallet.className="animal-purchase-wallet";
 const balance=document.createElement("div");balance.innerHTML="<small>Your available balance</small><strong>"+fmt(farm?.available_fp)+" FP</strong>";
 const after=document.createElement("div");after.innerHTML="<small>Balance after purchase</small><strong>"+fmt(Math.max(0,Number(farm?.available_fp||0)-Number(animal.price_fp||0)))+" FP</strong>";
 wallet.append(balance,after);box.append(wallet);
 const note=document.createElement("p");note.className="animal-purchase-note";
 const owned=Boolean(state?.animal),levelOk=Number(farm?.level||0)>=Number(animal.unlock_level),fundsOk=Number(farm?.available_fp||0)>=Number(animal.price_fp);
 note.textContent=owned?"You already own an animal. Sell it before purchasing another.":!levelOk?"Reach Farm Level "+fmt(animal.unlock_level)+" to unlock this animal.":!fundsOk?"You need "+fmt(Number(animal.price_fp)-Number(farm?.available_fp||0))+" more FP to purchase this animal.":"Only one animal can be owned at a time. This purchase will deduct "+fmt(animal.price_fp)+" FP.";
 box.append(note);
 const button=document.createElement("button");button.type="button";button.className="farm-button animal-purchase-submit";button.textContent=busy?"Processing purchase…":"Confirm purchase · "+fmt(animal.price_fp)+" FP";button.disabled=busy||owned||!levelOk||!fundsOk||!farm;
 button.addEventListener("click",purchase);box.append(button);
}
async function load(){const {data,error}=await supabase.rpc("yarnhub_get_my_animal_farm");if(error)throw error;state=data;render();}
async function purchase(){
 if(busy)return;const animal=(state?.catalog||[]).find(a=>a.animal_key===key);if(!animal)return;
 busy=true;render();message("Processing your animal purchase…");
 try{const {data,error}=await supabase.rpc("yarnhub_buy_farm_animal",{p_animal_key:key});if(error)throw error;message(data?.message||"Animal purchased successfully.");await load();}
 catch(e){message(e.message||"Purchase could not be completed.",true);await load().catch(()=>{});}
 finally{busy=false;render();}
}
async function boot(){const {data:{session},error}=await supabase.auth.getSession();if(error)throw error;if(!session){location.replace("../index.html");return;}await load();}
boot().catch(e=>message(e.message||"Could not load animal details.",true));
