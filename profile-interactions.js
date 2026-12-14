import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";
const $=s=>document.querySelector(s);
let rows=[],filter="all";
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function ago(value){const d=new Date(value),sec=Math.max(0,Math.floor((Date.now()-d.getTime())/1000));if(sec<60)return "Just now";if(sec<3600)return Math.floor(sec/60)+"m ago";if(sec<86400)return Math.floor(sec/3600)+"h ago";return d.toLocaleDateString(undefined,{day:"numeric",month:"short",year:"numeric"});}
function render(){
 const visible=rows.filter(r=>filter==="all"||r.direction.toLowerCase()===filter);
 $("#interaction-list").innerHTML=visible.length?visible.map(r=>{
  const name=r.display_name||r.username||"YarnHub member",href="profile.html?username="+encodeURIComponent(r.username||"");
  const icon=r.interaction_type==="Love"?"🧡":"♥";
  const action=r.direction==="Received"?"gave you":"you gave";
  return '<article class="interaction-row"><span class="interaction-avatar">'+esc(name.slice(0,1).toUpperCase())+'</span><div class="interaction-copy"><strong><a style="color:inherit;text-decoration:none" href="'+esc(href)+'">'+esc(name)+'</a></strong><p>'+icon+" "+esc(r.interaction_type)+" · "+action+'</p><time datetime="'+esc(r.created_at)+'">'+esc(ago(r.created_at))+'</time></div><span class="interaction-kind">'+esc(r.direction)+'</span></article>';
 }).join(""):'<p class="interaction-empty">No interactions to show here yet.</p>';
}
async function boot(){
 const {data:{session}}=await supabase.auth.getSession();
 if(!session){location.replace("index.html");return;}
 const {data,error}=await supabase.rpc("yarnhub_get_my_profile_interactions");
 if(error){$("#interaction-list").innerHTML='<p class="interaction-empty">Could not load interactions: '+esc(error.message)+'</p>';return;}
 rows=data||[];
 $("#likes-total").textContent=rows.filter(r=>r.interaction_type==="Like"&&r.direction==="Received").length;
 $("#love-total").textContent=rows.filter(r=>r.interaction_type==="Love"&&r.direction==="Received").length;
 render();
}
document.querySelectorAll("[data-filter]").forEach(button=>button.addEventListener("click",()=>{
 filter=button.dataset.filter;
 document.querySelectorAll("[data-filter]").forEach(b=>b.classList.toggle("active",b===button));
 render();
}));
boot();
