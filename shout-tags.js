export async function checkShoutTagPermission(supabase,session){
 if(!session)return false;
 const {data,error}=await supabase.rpc("yarnhub_get_my_vip_status");
 const row=Array.isArray(data)?data[0]:data;
 return !error&&!!row?.is_vip;
}
export function shoutContainsTags(value){return /(^|[^a-z0-9_])@[a-z0-9_]{2,30}/i.test(value||"");}
export function updateShoutTagHint(value,isVip,hint){
 if(!shoutContainsTags(value)){hint.textContent="Only active VIP members can tag people with @username.";hint.classList.remove("is-warning");return true;}
 if(!isVip){hint.textContent="Tagging is a VIP feature. Remove @tags or upgrade to VIP to publish.";hint.classList.add("is-warning");return false;}
 hint.textContent="VIP tagging enabled. Tagged members will receive a notification.";hint.classList.remove("is-warning");return true;
}

export function renderShoutTags(container,value){
 container.replaceChildren();
 const text=String(value||"");
 const pattern=/(^|[^A-Za-z0-9_])@([A-Za-z0-9_]{2,30})/g;
 let cursor=0,match;
 while((match=pattern.exec(text))){
  const start=match.index,mentionStart=start+match[1].length;
  if(start>cursor)container.append(document.createTextNode(text.slice(cursor,start)));
  if(match[1])container.append(document.createTextNode(match[1]));
  const link=document.createElement("a");link.href="profile.html?username="+encodeURIComponent(match[2]);link.className="shout-mention";link.textContent="@"+match[2];container.append(link);
  cursor=pattern.lastIndex;
 }
 if(cursor<text.length)container.append(document.createTextNode(text.slice(cursor)));
}
