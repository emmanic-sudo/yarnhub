export async function mountShoutNotifications(supabase,session){
 const root=document.querySelector("#shout-notifications");if(!root)return;
 root.replaceChildren();if(!session){root.hidden=true;return;}root.hidden=false;
 const heading=document.createElement("div");heading.className="shout-feed-heading";const title=document.createElement("h2");title.textContent="Your Shout notifications";heading.append(title);root.append(heading);
 const list=document.createElement("div");list.className="shout-notification-list";list.textContent="Loading notifications…";root.append(list);
 const {data,error}=await supabase.rpc("yarnhub_shout_notifications_list",{p_limit:10});list.replaceChildren();
 if(error){list.textContent="Notifications are temporarily unavailable.";return;}
 if(!data?.length){list.textContent="No Shout notifications yet.";return;}
 for(const n of data){const item=document.createElement("article");item.className="shout-notification"+(n.is_read?"":" is-unread");const link=document.createElement("a");link.href="shout.html?shout="+encodeURIComponent(n.shout_id||"")+"#history";link.textContent=n.message;item.append(link);const date=document.createElement("time");date.textContent=new Intl.DateTimeFormat("en-NG",{day:"numeric",month:"short",hour:"2-digit",minute:"2-digit",timeZone:"Africa/Lagos"}).format(new Date(n.created_at));item.append(date);if(!n.is_read){const read=document.createElement("button");read.type="button";read.className="shout-reply-button";read.textContent="Mark read";read.addEventListener("click",async()=>{const {error:err}=await supabase.rpc("yarnhub_shout_notification_read",{p_notification_id:n.id});if(!err){item.classList.remove("is-unread");read.remove();}});item.append(read);}list.append(item);}
}
