import { supabase } from "./yarnhub-client.js?v=20261214-nickname-colors";

const $=s=>document.querySelector(s);
const type=["users","staff","vip"].includes(new URLSearchParams(location.search).get("type"))?new URLSearchParams(location.search).get("type"):"users";
const labels={users:["Online YarnHub Users","Members who are online right now."],staff:["Online YarnHub Staff","Staff members who are online right now."],vip:["Online VIP Members","VIP members who are online right now."]};
$("#directory-title").textContent=labels[type][0];$("#directory-subtitle").textContent=labels[type][1];
document.querySelectorAll("[data-type]").forEach(a=>a.classList.toggle("active",a.dataset.type===type));
const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");throw new Error("Sign in required");}
let rows=[],offset=0,loading=false,done=false,nicknameColors=new Map(),searchTerm="";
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
function loadingMarkup(){return '<p class="directory-note"><span class="yh-spinner" aria-hidden="true"></span> Finding members who are online…</p>';}
function card(p){
 const id=p.id||p.user_id,name=p.display_name||p.username||"YarnHub member";
 const avatar=p.avatar_url&&/^(https?:\/\/|data:image\/)/i.test(p.avatar_url)?'<span class="directory-avatar"><img src="'+esc(p.avatar_url)+'" alt="" loading="lazy"></span>':'<span class="directory-avatar">'+esc(name.slice(0,1).toUpperCase())+'</span>';
 const role=type==="staff"?(p.staff_roles||"Staff"):type==="vip"?({month_1:"1 Month VIP",month_3:"3 Months VIP",month_6:"6 Months VIP",year_1:"1 Year VIP",lifetime:"Lifetime VIP"}[p.plan_code]||"VIP Member"):"";
 return '<article class="directory-member">'+avatar+'<span class="directory-member-info"><a href="profile.html?username='+encodeURIComponent(p.username||"")+'"'+(nicknameColors.has(id)?' style="color:'+esc(nicknameColors.get(id))+'"':"")+'>'+esc(name)+'</a><small>@'+esc(p.username||"member")+(p.country?" · "+esc(p.country):"")+'</small></span><span class="directory-online"><i aria-hidden="true"></i>Online</span>'+(role?'<span class="directory-role">'+esc(role)+'</span>':"")+'</article>';
}
function render(){
 const list=searchTerm?rows.filter(p=>(p.username||"").toLowerCase().includes(searchTerm)||(p.display_name||"").toLowerCase().includes(searchTerm)||(p.country||"").toLowerCase().includes(searchTerm)):rows;
 $("#directory-list").innerHTML=list.length?list.map(card).join(""):'<p class="directory-note">'+(searchTerm?"No online members match your search.":"Nobody from this list is online right now.")+'</p>';
 $("#directory-count").textContent=list.length+(list.length===1?" member online":" members online");
 $("#directory-more").hidden=done||type!=="users";
}
async function loadPage(reset=false){
 if(loading||done&&!reset)return;
 loading=true;
 if(reset){offset=0;done=false;rows=[];searchTerm="";$("#directory-query").value="";$("#directory-list").innerHTML=loadingMarkup();}
 $("#directory-more").disabled=true;$("#directory-more").textContent="Loading…";
 try{
  let candidates=[];
  if(type==="users"){
   // Continue through the newest profiles until we collect a full page of online members.
   while(candidates.length<PAGE_SIZE&&!done){
    const {data,error}=await supabase.from("profiles").select("id,username,display_name,country,avatar_url,created_at").order("created_at",{ascending:false}).range(offset,offset+FETCH_SIZE-1);
    if(error)throw error;
    const batch=data||[];offset+=batch.length;
    if(batch.length<FETCH_SIZE)done=true;
    if(batch.length){
     const online=await getOnlineIds(batch.map(p=>p.id));
     candidates.push(...batch.filter(p=>online.has(p.id)));
    }else done=true;
   }
   if(candidates.length>PAGE_SIZE)candidates=candidates.slice(0,PAGE_SIZE);
  }else{
   const {data,error}=await supabase.rpc(type==="staff"?"yarnhub_list_staff_members":"yarnhub_list_vip_members");
   if(error)throw error;
   const batch=data||[],online=await getOnlineIds(batch.map(p=>p.user_id||p.id));
   candidates=batch.filter(p=>online.has(p.user_id||p.id));done=true;
  }
  rows=reset?candidates:rows.concat(candidates);
  await loadNicknameColors(rows.map(p=>p.id||p.user_id));
  render();
 }catch(e){
  $("#directory-list").innerHTML='<p class="directory-note">Could not load the online list: '+esc(e.message)+'</p><button class="directory-more" type="button" data-retry>Try again</button>';
  $("#directory-count").textContent="";
 }finally{
  loading=false;$("#directory-more").disabled=false;$("#directory-more").textContent="Load more online members";
 }
}
$("#directory-more").addEventListener("click",()=>loadPage());
$("#directory-list").addEventListener("click",event=>{if(event.target.closest("[data-retry]"))loadPage(true);});
$("#directory-search").addEventListener("submit",e=>{e.preventDefault();searchTerm=$("#directory-query").value.trim().toLowerCase();render();});
await loadPage(true);
// Recheck the displayed members regularly so people who go offline disappear promptly.
window.setInterval(async()=>{
 if(document.visibilityState!=="visible"||loading||!rows.length)return;
 try{
  const online=await getOnlineIds(rows.map(p=>p.id||p.user_id));
  rows=rows.filter(p=>online.has(p.id||p.user_id));
  render();
 }catch(error){console.warn("Online directory refresh failed:",error);}
},15000);
