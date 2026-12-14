import {supabase,getYarnHubSession} from "./yarnhub-client.js?v=20261212-online-grace";
const $=s=>document.querySelector(s), BUCKET="yarnhub-member-moments", MAX_BYTES=1024*1024, MAX_SOURCE=8*1024*1024;
let user=null,profile=null,isStaff=false;
const el=(tag,cls,txt)=>{const n=document.createElement(tag);if(cls)n.className=cls;if(txt!==undefined)n.textContent=txt;return n};
const status=(node,msg,bad=false)=>{node.textContent=msg;node.classList.toggle("error",bad)};
const when=v=>{const d=new Date(v),delta=Date.now()-d.getTime();if(delta<60000)return "just now";if(delta<3600000)return Math.floor(delta/60000)+"m ago";if(delta<86400000)return Math.floor(delta/3600000)+"h ago";return Math.floor(delta/86400000)+"d ago"};
const imageUrl=path=>supabase.storage.from(BUCKET).getPublicUrl(path).data.publicUrl;
async function compressImage(file){
 if(!file||!["image/jpeg","image/png","image/webp"].includes(file.type))throw new Error("Choose a JPG, PNG or WebP image.");
 if(file.size>MAX_SOURCE)throw new Error("The selected image is larger than 8 MB.");
 if(!("createImageBitmap" in window))throw new Error("This browser cannot safely compress this photo. Try a smaller image.");
 const bitmap=await createImageBitmap(file);
 const scale=Math.min(1,1400/Math.max(bitmap.width,bitmap.height));
 const canvas=document.createElement("canvas");canvas.width=Math.max(1,Math.round(bitmap.width*scale));canvas.height=Math.max(1,Math.round(bitmap.height*scale));
 const ctx=canvas.getContext("2d");if(!ctx)throw new Error("Image processing is unavailable.");ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);bitmap.close();
 let quality=.82,blob=await new Promise(resolve=>canvas.toBlob(resolve,"image/webp",quality));
 while(blob&&blob.size>MAX_BYTES&&quality>.42){quality-=.1;blob=await new Promise(resolve=>canvas.toBlob(resolve,"image/webp",quality));}
 if(!blob||blob.size>MAX_BYTES)throw new Error("This image could not be compressed below 1 MB. Choose a smaller photo.");
 return new File([blob],"moment.webp",{type:"image/webp",lastModified:Date.now()});
}
async function cleanExpired(){
 const {data,error}=await supabase.from("yarnhub_member_moments").select("id,image_path").eq("status","expired").eq("user_id",user.id).limit(100);
 if(error||!data?.length)return;
 const paths=data.map(x=>x.image_path).filter(Boolean);
 if(paths.length){const {error:removeError}=await supabase.storage.from(BUCKET).remove(paths);if(removeError){console.warn("Expired moment image cleanup pending",removeError);return;}}
 const ids=data.map(x=>x.id);const {error:deleteError}=await supabase.from("yarnhub_member_moments").delete().in("id",ids);
 if(deleteError)console.warn("Expired moment record cleanup pending",deleteError);
}
async function loadReports(){
 const host=$("#reports");const {data,error}=await supabase.from("yarnhub_moment_reports").select("id,reason,details,created_at,moment_id,reporter:profiles!yarnhub_moment_reports_reporter_user_id_fkey(username,display_name),moment:yarnhub_member_moments(id,caption,image_path,status)").order("created_at",{ascending:false}).limit(30);
 if(error){host.replaceChildren(el("div","empty","Could not load reports."));return;}
 const reports=(data||[]).filter(x=>x.moment?.status==="active");if(!reports.length){host.replaceChildren(el("div","empty","No active reports. Nice and peaceful."));return;}
 host.replaceChildren();for(const r of reports){const item=el("div","comment"),title=el("b","",r.reason+" · "+(r.reporter?.display_name||r.reporter?.username||"Member"));item.append(title,el("p","",r.details||r.moment?.caption||"No extra details"));const btn=el("button","btn danger","Hide moment");btn.type="button";btn.addEventListener("click",async()=>{btn.disabled=true;const {error:removeError}=await supabase.storage.from(BUCKET).remove([r.moment?.image_path].filter(Boolean));if(removeError){btn.disabled=false;alert("Could not remove the reported photo: "+removeError.message);return;}const {error}=await supabase.from("yarnhub_member_moments").update({status:"hidden"}).eq("id",r.moment_id);if(error){btn.disabled=false;alert(error.message);return;}await loadReports();await loadFeed();});item.append(btn);host.append(item);}
}
async function loadFeed(){
 const host=$("#feed");host.replaceChildren(el("div","empty","Loading moments…"));
 const {data:posts,error}=await supabase.from("yarnhub_member_moments").select("id,user_id,caption,image_path,created_at,expires_at,profile:profiles(username,display_name,avatar_url)").eq("status","active").gt("expires_at",new Date().toISOString()).order("created_at",{ascending:false}).limit(40);
 if(error){host.replaceChildren(el("div","empty","Could not load moments. Please refresh."));console.error(error);return;}
 if(!posts?.length){host.replaceChildren(el("div","empty","No moments yet. Be the first to share one!"));return;}
 const ids=posts.map(x=>x.id);
 const [likesRes,commentsRes]=await Promise.all([
  supabase.from("yarnhub_moment_likes").select("moment_id,user_id").in("moment_id",ids),
  supabase.from("yarnhub_moment_comments").select("id,moment_id,user_id,body,created_at,profile:profiles(username,display_name)").in("moment_id",ids).order("created_at",{ascending:true}).limit(300)
 ]);
 if(likesRes.error||commentsRes.error){host.replaceChildren(el("div","empty","Could not load reactions or comments."));return;}
 const likes=likesRes.data||[],comments=commentsRes.data||[];
 for(const post of posts){
  const card=el("article","moment"),head=el("div","moment-head"),avatar=el("img","avatar");avatar.alt="";avatar.loading="lazy";avatar.src=post.profile?.avatar_url||"";
  avatar.onerror=()=>{avatar.src="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 40 40'%3E%3Ccircle cx='20' cy='20' r='20' fill='%23294c38'/%3E%3Ctext x='20' y='27' text-anchor='middle' font-size='21' fill='%23e8bd62'%3E%E2%98%BA%3C/text%3E%3C/svg%3E";};
  const identity=el("div");identity.append(el("div","member",post.profile?.display_name||post.profile?.username||"YarnHub member"),el("div","moment-time",when(post.created_at)+" · expires "+new Date(post.expires_at).toLocaleDateString()));head.append(avatar,identity);card.append(head);
  const img=el("img","moment-image");img.src=imageUrl(post.image_path);img.alt=post.caption||"Member moment";img.loading="lazy";card.append(img);
  if(post.caption)card.append(el("div","caption",post.caption));
  const postLikes=likes.filter(x=>x.moment_id===post.id),myLike=postLikes.some(x=>x.user_id===user.id),postComments=comments.filter(x=>x.moment_id===post.id);
  const actions=el("div","actions"),like=el("button","btn alt",(myLike?"♥ Liked":"♡ Like")+" · "+postLikes.length);like.type="button";like.addEventListener("click",async()=>{like.disabled=true;let result;if(myLike)result=await supabase.from("yarnhub_moment_likes").delete().eq("moment_id",post.id).eq("user_id",user.id);else result=await supabase.from("yarnhub_moment_likes").insert({moment_id:post.id,user_id:user.id});if(result.error)alert(result.error.message);await loadFeed();});
  const commentsBtn=el("button","btn alt","💬 Comments · "+postComments.length);commentsBtn.type="button";
  const reportBtn=el("button","btn alt","Report");reportBtn.type="button";
  actions.append(like,commentsBtn);if(post.user_id===user.id){const del=el("button","btn danger","Delete");del.type="button";del.addEventListener("click",()=>deleteMoment(post));actions.append(del);}else actions.append(reportBtn);
  if(isStaff&&post.user_id!==user.id){const hide=el("button","btn danger","Hide");hide.type="button";hide.addEventListener("click",async()=>{if(!confirm("Hide this moment from the community?"))return;const {error:removeError}=await supabase.storage.from(BUCKET).remove([post.image_path]);if(removeError){alert("Could not remove the photo: "+removeError.message);return;}const {error}=await supabase.from("yarnhub_member_moments").update({status:"hidden"}).eq("id",post.id);if(error)alert(error.message);else await loadFeed();});actions.append(hide);}
  card.append(actions);
  const commentArea=el("section","comments");commentArea.hidden=true;
  for(const c of postComments){const row=el("div","comment"),name=el("b","",c.profile?.display_name||c.profile?.username||"Member");row.append(name,el("span","",": "+c.body));if(c.user_id===user.id){const remove=el("button","btn danger","×");remove.type="button";remove.style.marginLeft="8px";remove.addEventListener("click",async()=>{const {error}=await supabase.from("yarnhub_moment_comments").delete().eq("id",c.id);if(error)alert(error.message);else await loadFeed();});row.append(remove);}commentArea.append(row);}
  const form=el("form","comment-form"),textarea=el("textarea");textarea.maxLength=500;textarea.required=true;textarea.placeholder="Write a kind comment…";const submit=el("button","btn","Comment");submit.type="submit";const row=el("div","comment-row");row.append(el("span","muted","Maximum 500 characters"),submit);form.append(textarea,row);form.addEventListener("submit",async e=>{e.preventDefault();submit.disabled=true;const {error}=await supabase.from("yarnhub_moment_comments").insert({moment_id:post.id,user_id:user.id,body:textarea.value.trim()});if(error){submit.disabled=false;alert(error.message);}else await loadFeed();});commentArea.append(form);
  commentsBtn.addEventListener("click",()=>commentArea.hidden=!commentArea.hidden);card.append(commentArea);
  reportBtn.addEventListener("click",()=>{if(card.querySelector(".report-form"))return;const form=el("form","report-form"),select=el("select");for(const val of ["Inappropriate content","Harassment","Spam","Other"]){const o=el("option","",val);o.value=val;select.append(o);}const details=el("textarea");details.maxLength=500;details.placeholder="Add details (optional)…";const send=el("button","btn danger","Submit report");send.type="submit";form.append(select,details,send);form.addEventListener("submit",async e=>{e.preventDefault();send.disabled=true;const {error}=await supabase.from("yarnhub_moment_reports").insert({moment_id:post.id,reporter_user_id:user.id,reason:select.value,details:details.value.trim()});if(error){send.disabled=false;alert(error.code==="23505"?"You have already reported this moment.":error.message);}else{form.replaceChildren(el("span","status","Report sent to staff. Thank you."));}});card.append(form);});
  host.append(card);
 }
}
async function deleteMoment(post){
 if(!confirm("Delete this moment and its comments and likes? This cannot be undone."))return;
 const {error:storageError}=await supabase.storage.from(BUCKET).remove([post.image_path]);if(storageError){alert("Could not delete the photo: "+storageError.message);return;}
 const {error}=await supabase.from("yarnhub_member_moments").delete().eq("id",post.id).eq("user_id",user.id);if(error){alert(error.message);return;}await loadFeed();
}
$("#moment-form").addEventListener("submit",async e=>{
 e.preventDefault();const button=$("#post-btn"),msg=$("#post-status"),file=$("#moment-image").files[0];button.disabled=true;button.textContent="Preparing photo…";status(msg,"");
 let path=null;
 try{
  const image=await compressImage(file);path=user.id+"/"+(crypto.randomUUID?.()||Date.now()+"-"+Math.random().toString(36).slice(2))+".webp";
  button.textContent="Uploading…";const {error:uploadError}=await supabase.storage.from(BUCKET).upload(path,image,{contentType:"image/webp",cacheControl:"3600",upsert:false});if(uploadError)throw uploadError;
  button.textContent="Publishing…";const {error:insertError}=await supabase.from("yarnhub_member_moments").insert({user_id:user.id,caption:$("#caption").value.trim(),image_path:path});if(insertError){await supabase.storage.from(BUCKET).remove([path]);throw insertError;}
  $("#moment-form").reset();status(msg,"Your moment has been shared. It will expire in seven days.");await loadFeed();
 }catch(err){status(msg,err.message||"Could not share your moment. Please try again.",true);if(path)console.warn("Moment upload failed",err);}
 finally{button.disabled=false;button.textContent="Share moment";}
});
$("#refresh").addEventListener("click",async()=>{await cleanExpired();await loadFeed();if(isStaff)await loadReports();});
async function init(){
 const {data,error}=await getYarnHubSession();if(error||!data?.session?.user){$("#feed").replaceChildren(el("div","empty","Please sign in to view and share Member Moments."));$("#moment-form").hidden=true;return;}
 user=data.session.user;
 const [{data:myProfile},{data:staff}] = await Promise.all([
  supabase.from("profiles").select("username,display_name,avatar_url").eq("id",user.id).maybeSingle(),
  supabase.rpc("yarnhub_is_support_staff")
 ]);
 profile=myProfile;isStaff=staff===true;if(isStaff)$("#moderation").hidden=false;
 await cleanExpired();await loadFeed();if(isStaff)await loadReports();
}
init();