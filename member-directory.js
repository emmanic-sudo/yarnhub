import { supabase } from "./yarnhub-client.js?v=20261214-nickname-colors";

const directoryStatusStyle=document.createElement("style");
directoryStatusStyle.textContent=".directory-online.is-online{color:#35c879!important}.directory-online.is-online i{background:#35c879!important}.directory-online.is-offline{color:#ef4444!important}.directory-online.is-offline i{background:#ef4444!important;box-shadow:none!important}";
document.head.appendChild(directoryStatusStyle);
const $=s=>document.querySelector(s);
const type=["users","staff","vip"].includes(new URLSearchParams(location.search).get("type"))?new URLSearchParams(location.search).get("type"):"users";
const labels={users:["YarnHub Users","Find all YarnHub members, whether online or offline."],staff:["YarnHub Staff","Browse all staff members and see who is online."],vip:["VIP Members","Browse all VIP members and see who is online."]};
$("#directory-title").textContent=labels[type][0];$("#directory-subtitle").textContent=labels[type][1];
document.querySelectorAll("[data-type]").forEach(a=>a.classList.toggle("active",a.dataset.type===type));
const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");throw new Error("Sign in required");}
let rows=[],offset=0,loading=false,done=false,nicknameColors=new Map(),onlineIds=new Set(),searchTerm="";
const PAGE_SIZE=20, FETCH_SIZE=100;
async function getOnlineIds(ids){
 if(!ids?.length)return new Set();
 const {data,error}=await supabase.rpc("yarnhub_get_member_presence",{p_user_ids:ids});
 if(error)throw error;
 return new Set((data||[]).filter(x=>x.is_online===true).map(x=>x.user_id));
}
async function loadNicknameColors(ids){
 if(!ids?.length)return;
 const {data,error}=await supabase.rpc("yarnhub_get_nickname_colors",{p_user_ids:ids});
 if(!error)(data||[]).forEach(x=>nicknameColors.set(x.user_id,x.nickname_color));
}
const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function loadingMarkup(){return '<p class="directory-note"><span class="yh-spinner" aria-hidden="true"></span> Loading members…</p>';}
function card(p){
 const id=p.id||p.user_id,name=p.display_name||p.username||"YarnHub member";
 const avatar=p.avatar_url&&(p.avatar_url.startsWith("https://")||p.avatar_url.startsWith("http://")||p.avatar_url.startsWith("data:image/"))?'<span class="directory-avatar"><img src="'+esc(p.avatar_url)+'" alt="" loading="lazy"></span>':'<span class="directory-avatar">'+esc(name.slice(0,1).toUpperCase())+'</span>';
 const role=type==="staff"?(p.staff_roles||"Staff"):type==="vip"?({month_1:"1 Month VIP",month_3:"3 Months VIP",month_6:"6 Months VIP",year_1:"1 Year VIP",lifetime:"Lifetime VIP"}[p.plan_code]||"VIP Member"):"";
 const isOnline=onlineIds.has(id);
 return '<article class="directory-member">'+avatar+'<span class="directory-member-info"><a href="profile.html?username='+encodeURIComponent(p.username||'')+'"'+(nicknameColors.has(id)?' style="color:'+esc(nicknameColors.get(id))+'"':"")+'>'+esc(name)+'</a><small>@'+esc(p.username||"member")+(p.country?" · "+esc(p.country):"")+'</small></span><span class="directory-online '+(isOnline?"is-online":"is-offline")+'"><i aria-hidden="true"></i>'+(isOnline?"Online":"Offline")+'</span>'+(role?'<span class="directory-role">'+esc(role)+'</span>':"")+'</article>';
}
function render(){
 const list=searchTerm?rows.filter(p=>(p.username||"").toLowerCase().includes(searchTerm)||(p.display_name||"").toLowerCase().includes(searchTerm)||(p.country||"").toLowerCase().includes(searchTerm)):rows;
 const onlineCount=list.filter(p=>onlineIds.has(p.id||p.user_id)).length;
 $("#directory-list").innerHTML=list.length?list.map(card).join(""):'<p class="directory-note">'+(searchTerm?"No members match your search.":"No members found.")+'</p>';
 $("#directory-count").textContent=list.length+" members · "+onlineCount+" online · "+(list.length-onlineCount)+" offline";
 $("#directory-more").hidden=done;
}
async function loadPage(reset=false){
 if(loading||done&&!reset)return;
 loading=true;
 if(reset){offset=0;done=false;rows=[];onlineIds=new Set();searchTerm="";$("#directory-query").value="";$("#directory-list").innerHTML=loadingMarkup();}
 $("#directory-more").disabled=true;$("#directory-more").textContent="Loading…";
 try{
  let batch=[];
  if(type==="users"){
   const {data,error}=await supabase.from("profiles").select("id,username,display_name,country,avatar_url,created_at").order("created_at",{ascending:false}).range(offset,offset+PAGE_SIZE-1);
   if(error)throw error;
   batch=data||[];offset+=batch.length;if(batch.length<PAGE_SIZE)done=true;
  }else if(reset){
   const {data,error}=await supabase.rpc(type==="staff"?"yarnhub_list_staff_members":"yarnhub_list_vip_members");
   if(error)throw error;
   batch=data||[];done=true;
  }
  if(batch.length){
   const ids=batch.map(p=>p.id||p.user_id).filter(Boolean);
   const online=await getOnlineIds(ids);
   ids.forEach(id=>onlineIds.delete(id));online.forEach(id=>onlineIds.add(id));
   rows=reset?batch:rows.concat(batch);
   await loadNicknameColors(rows.map(p=>p.id||p.user_id));
  }
  render();
 }catch(e){
  $("#directory-list").innerHTML='<p class="directory-note">Could not load members: '+esc(e.message)+'</p><button class="directory-more" type="button" data-retry>Try again</button>';
  $("#directory-count").textContent="";
 }finally{
  loading=false;$("#directory-more").disabled=false;$("#directory-more").textContent="Load more members";
 }
}
$("#directory-more").addEventListener("click",()=>loadPage());
$("#directory-list").addEventListener("click",event=>{if(event.target.closest("[data-retry]"))loadPage(true);});
$("#directory-search").addEventListener("submit",e=>{e.preventDefault();searchTerm=$("#directory-query").value.trim().toLowerCase();render();});
await loadPage(true);
// Refresh status labels without hiding offline members.
window.setInterval(async()=>{
 if(document.visibilityState!=="visible"||loading||!rows.length)return;
 try{
  const ids=rows.map(p=>p.id||p.user_id).filter(Boolean);
  onlineIds=await getOnlineIds(ids);
  render();
 }catch(error){console.warn("Directory presence refresh failed:",error);}
},15000);
