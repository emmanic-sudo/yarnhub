export async function mountShoutNotifications(supabase,session){
 const root=document.querySelector("#shout-notifications, #notifications-list");if(!root)return;
 root.replaceChildren();if(!session){root.hidden=true;return;}root.hidden=false;
 const list=document.createElement("div");list.className="shout-notification-list";list.textContent="Loading notifications…";root.append(list);
 const formatDate=value=>new Intl.DateTimeFormat("en-NG",{day:"numeric",month:"short",hour:"2-digit",minute:"2-digit",timeZone:"Africa/Lagos"}).format(new Date(value));
 async function refresh(){
  const [shoutResult,friendResult]=await Promise.all([
   supabase.rpc("yarnhub_shout_notifications_list",{p_limit:15}),
   supabase.from("friend_requests").select("id,requester_id,recipient_id,status,created_at,updated_at").or("requester_id.eq."+session.user.id+",recipient_id.eq."+session.user.id).in("status",["pending","accepted"]).order("created_at",{ascending:false}).limit(30)
  ]);
  const items=[];
  if(!shoutResult.error){
   for(const n of shoutResult.data||[]){
    const isFootball=String(n.notification_type||"").startsWith("football_");
    items.push({kind:isFootball?"football":"shout",id:n.id,message:n.message,created_at:n.created_at,is_read:n.is_read,shout_id:n.shout_id,href:isFootball?(n.link_url||"notifications.html"):"shout.html?shout="+encodeURIComponent(n.shout_id||"")+"#history"});
   }
  }else console.warn("YarnHub Shout notifications:",shoutResult.error.message);
  const followResult=await supabase.from("member_follows").select("follower_id,created_at").eq("followed_id",session.user.id).order("created_at",{ascending:false}).limit(30);
  if(!followResult.error){
   const followRows=followResult.data||[];
   const followIds=[...new Set(followRows.map(r=>r.follower_id))];
   let followProfiles=[];
   if(followIds.length){
    const profileResult=await supabase.from("profiles").select("id,username,display_name").in("id",followIds);
    if(!profileResult.error)followProfiles=profileResult.data||[];
   }
   const byFollower=new Map(followProfiles.map(p=>[p.id,p]));
   for(const r of followRows){
    const person=byFollower.get(r.follower_id);
    const name=person?.display_name||person?.username||"A YarnHub member";
    items.push({kind:"follow",id:r.follower_id+":"+r.created_at,message:name+" started following you.",created_at:r.created_at,is_read:false,href:person?.username?"profile.html?username="+encodeURIComponent(person.username):"followers.html"});
   }
  }else console.warn("YarnHub follow notifications:",followResult.error.message);
  if(!friendResult.error){
   const relevant=(friendResult.data||[]).filter(r=>(r.status==="pending"&&r.recipient_id===session.user.id)||(r.status==="accepted"&&r.requester_id===session.user.id));
   const memberIds=[...new Set(relevant.map(r=>r.status==="pending"?r.requester_id:r.recipient_id))];
   let profiles=[];
   if(memberIds.length){
    const profileResult=await supabase.from("profiles").select("id,username,display_name").in("id",memberIds);
    if(!profileResult.error)profiles=profileResult.data||[];
   }
   const byId=new Map(profiles.map(p=>[p.id,p]));
   for(const r of relevant){
    const person=byId.get(r.status==="pending"?r.requester_id:r.recipient_id);
    const name=person?.display_name||person?.username||"A YarnHub member";
    items.push({kind:"friend",id:r.id,message:r.status==="pending"?name+" sent you a friend request.":name+" accepted your friend request.",created_at:r.status==="accepted"?(r.updated_at||r.created_at):r.created_at,is_read:r.status==="accepted",href:r.status==="pending"?"friends.html?tab=incoming":"friends.html"});
   }
  }else console.warn("YarnHub friend notifications:",friendResult.error.message);
  items.sort((a,b)=>new Date(b.created_at)-new Date(a.created_at));
  // Opening the Notifications page marks relationship alerts as seen on this device.
  // Shout/football alerts retain their server-backed Mark read action.
  let seen=[];try{seen=JSON.parse(localStorage.getItem("yarnhub_seen_relationship_notifications")||"[]");if(!Array.isArray(seen))seen=[];}catch(_){seen=[];}
  for(const n of items){if(n.kind==="follow"||n.kind==="friend"){seen.push(n.kind+":"+(n.kind==="friend"?n.id:n.id));n.is_read=true;}}
  seen=[...new Set(seen)].slice(-500);
  try{localStorage.setItem("yarnhub_seen_relationship_notifications",JSON.stringify(seen));}catch(_){}
  list.replaceChildren();
  const unread=items.filter(n=>!n.is_read).length;const count=document.querySelector("#notifications-count");if(count)count.textContent=unread+"/"+items.length;
  if(!items.length){list.textContent="You're all caught up.";return;}
  for(const n of items.slice(0,20)){
   const item=document.createElement("article");item.className="shout-notification"+(!n.is_read?" is-unread":"");
   const link=document.createElement("a");link.className="dashboard-notification-link";link.href=n.href;link.textContent=n.message;item.append(link);
   const date=document.createElement("time");date.dateTime=n.created_at;date.textContent=formatDate(n.created_at);item.append(date);
   if((n.kind==="shout"||n.kind==="football")&&!n.is_read){
    const read=document.createElement("button");read.type="button";read.className="shout-reply-button";read.textContent="Mark read";
    read.addEventListener("click",async()=>{read.disabled=true;const {error}=await supabase.rpc("yarnhub_shout_notification_read",{p_notification_id:n.id});if(!error){item.classList.remove("is-unread");read.remove();}else{read.disabled=false;console.warn("Could not mark notification read:",error.message);}});
    item.append(read);
   }
   list.append(item);
  }
 }
 await refresh();
 const timer=window.setInterval(()=>{if(document.visibilityState==="visible")refresh();},30000);
 window.addEventListener("pagehide",()=>window.clearInterval(timer),{once:true});
}
