import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";
import { attachShoutLike } from "./shout-likes.js?v=20261220-clickable-count";
import { checkShoutTagPermission, updateShoutTagHint, renderShoutTags } from "./shout-tags.js?v=20261211-2";

const $=s=>document.querySelector(s),PAGE_SIZE=10;
let session=null,shoutStatus=null,historyOffset=0,historyPage=1,historyTotal=0,historyLoading=false,draft="",isVip=false;
const setMessage=(message,kind="")=>{const el=$("#shout-message");el.textContent=message;el.className="shout-message"+(kind?" "+kind:"");};
const money=value=>Number(value||0).toLocaleString("en-NG")+" Credits";
const localTime=value=>new Intl.DateTimeFormat("en-GB",{day:"2-digit",month:"2-digit",year:"numeric",hour:"2-digit",minute:"2-digit",second:"2-digit",hour12:true,timeZone:"Africa/Lagos"}).format(new Date(value)).replace(",","").toUpperCase();
function makeShoutCard(shout){
 const card=document.createElement("article");
 card.className="shout-card shout-history-card";
 card.id="shout-card-"+shout.id;
 const isSystemPost=shout.username==="system_1";
 const isChampionPost=isSystemPost&&String(shout.content||"").includes("YARNHUB DAILY CHAMPION");
 if(isChampionPost){card.classList.add("shout-system-achievement");}
 const line=document.createElement("p");
 line.className="shout-card-content shout-inline-content";
 const prefix=document.createElement("span");
 prefix.className="shout-online-indicator";
 prefix.setAttribute("role","img");
 prefix.setAttribute("aria-label","Active");
 const name=isSystemPost?document.createElement("span"):document.createElement("a");
 name.className="shout-author";
 if(isSystemPost){name.textContent="YarnHub System";name.style.cssText="color:#e8c36e;font-weight:800";const badge=document.createElement("span");badge.textContent=" ✓ OFFICIAL";badge.style.cssText="display:inline-block;margin-left:6px;padding:2px 6px;border-radius:10px;background:#d5ad5c22;color:#e8c36e;font-size:.68em;font-weight:800;letter-spacing:.03em";name.append(badge);}
 else{name.href="profile.html?username="+encodeURIComponent(shout.username);name.textContent=shout.display_name||shout.username;}
 const colon=document.createTextNode(": ");
 line.append(prefix,name,colon);
 const body=document.createElement("span");
 body.className="shout-message-text";
 renderShoutTags(body,shout.content);
 line.append(body);
 if(isChampionPost){const crown=document.createElement("div");crown.className="shout-champion-label";crown.textContent="🏆 YARNHUB DAILY CHAMPION";card.append(crown);}
 card.append(line);
 if(!isSystemPost){
  const points=document.createElement("p");
  points.className="shout-member-points";
  points.textContent="Points = "+Number(shout.member_day_points||0);
  card.append(points);
 }
 const tags=isSystemPost?[]:[...new Set([...String(shout.content||"").matchAll(/(^|[^A-Za-z0-9_])@([A-Za-z0-9_]{2,30})/g)].map(m=>m[2]))];
 if(tags.length){const tagged=document.createElement("p");tagged.className="shout-tagged-to";const label=document.createElement("strong");label.textContent="Tagged to: ";tagged.append(label);tags.forEach((username,index)=>{if(index)tagged.append(document.createTextNode(", "));const link=document.createElement("a");link.href="profile.html?username="+encodeURIComponent(username);link.textContent=username;tagged.append(link);});card.append(tagged);}
 if(shout.image_path){const image=document.createElement("img");image.className="shout-image";image.loading="lazy";image.alt="Image attached to Shout";image.src=supabase.storage.from("yarnhub-shouts").getPublicUrl(shout.image_path).data.publicUrl;card.append(image);}
 const tag=document.createElement("a");tag.className="shout-action-button";tag.textContent="🔖 Tag";tag.href="shout-tags.html?shout="+encodeURIComponent(shout.id);tag.style.textDecoration="none";
 const isPoster=!!session&&String(shout.user_id)===String(session.user.id);
 if(!isPoster||!isVip){tag.removeAttribute("href");tag.setAttribute("aria-disabled","true");tag.title=!isPoster?"Only the person who posted this Shout can tag members.":"Only active VIP members can tag.";tag.style.opacity=".45";}
 Promise.all([attachShoutLike(card,shout,supabase,session)]).then(async()=>{
  const actions=card.querySelector(".shout-actions");
  const likesPage=document.createElement("a");likesPage.className="shout-action-button";likesPage.style.textDecoration="none";likesPage.href="shout-likes.html?shout="+encodeURIComponent(shout.id);likesPage.textContent="👥";likesPage.title="View who liked this Shout";likesPage.setAttribute("aria-label","View who liked this Shout");
  const comments=document.createElement("a");comments.className="shout-action-button";comments.style.textDecoration="none";comments.style.display="inline-flex";comments.href="shout-comment-detail.html?shout="+encodeURIComponent(shout.id);comments.textContent="🎙️ Comments ["+(Number(shout.comment_count)||0)+"]";
  if(actions){actions.append(tag,likesPage,comments);}
  try{const {data}=await supabase.rpc("yarnhub_shout_interactions",{p_shout_id:shout.id});comments.textContent="🎙️ Comments ["+Number(data?.[0]?.comment_count||0)+"]";}catch(error){console.warn("Shout comment count unavailable:",error);}
 }).catch(error=>console.warn("Shout interactions unavailable:",error));
 return card;
}
function renderList(target,rows,empty){const el=$(target);el.replaceChildren();if(!rows?.length){const p=document.createElement("p");p.className="empty-feed";p.textContent=empty;el.append(p);return;}rows.forEach(row=>el.append(makeShoutCard(row)));}
async function loadLatest(){const {data,error}=await supabase.rpc("yarnhub_shout_list_with_points",{p_limit:4,p_offset:0});if(error){if(!$("#shout-latest-list").children.length)renderList("#shout-latest-list",[],"Shouts are temporarily unavailable. Please refresh.");console.warn(error.message);return;}renderList("#shout-latest-list",data||[],"No Shouts yet. Be the first to publish one!");}
async function loadHistory(page=1){
 if(historyLoading)return;historyLoading=true;historyPage=Math.max(1,Math.min(Number(page)||1,Math.max(1,Math.ceil(historyTotal/PAGE_SIZE))));
 const list=$("#shout-history-list");if(!list.children.length)list.textContent="Your Shout history will appear here.";
 const [countResult,rowsResult,topResult]=await Promise.all([
  supabase.rpc("yarnhub_shout_count"),
  supabase.rpc("yarnhub_shout_list_with_points",{p_limit:PAGE_SIZE,p_offset:(historyPage-1)*PAGE_SIZE}),
  historyPage===1?supabase.rpc("yarnhub_shout_top_with_points"):Promise.resolve({data:null,error:null})
 ]);
 historyLoading=false;
 if(countResult.error||rowsResult.error){renderList("#shout-history-list",[], "Shout History is temporarily unavailable.");setMessage((countResult.error||rowsResult.error).message,"error");return;}
 historyTotal=Number(countResult.data||0);historyOffset=(historyPage-1)*PAGE_SIZE+(rowsResult.data||[]).length;
 const rows=rowsResult.data||[];
 if(!rows.length)renderList("#shout-history-list",[],"No Shouts have been published in the last seven days.");
 else rows.forEach(row=>list.append(makeShoutCard(row)));
 if(historyPage===1){
  const top=$("#shout-top-card");top.replaceChildren();
  if(topResult.error){top.textContent="Top Shout is temporarily unavailable.";}
  else if(topResult.data?.length){const item=topResult.data[0];const card=makeShoutCard(item);const heading=document.createElement("p");heading.className="shout-top-meta";heading.textContent="biggest: "+localTime(item.created_at);card.prepend(heading);const counts=document.createElement("p");counts.className="shout-top-counts";counts.textContent="👍 Like ["+item.like_count+"]   🎙️ Comments ["+item.comment_count+"]";card.append(counts);top.append(card);}
  else top.textContent="No Shouts yet.";
 }
 const pages=Math.max(1,Math.ceil(historyTotal/PAGE_SIZE));
 $("#shout-history-page-label").textContent="Page "+historyPage+" of "+pages;
 $("#shout-history-prev").disabled=historyPage<=1;
 $("#shout-history-next").disabled=historyPage>=pages;
 $("#shout-history-page-input").max=String(pages);
 $("#shout-history-page-input").value=String(historyPage);
}
function selectTab(tab){const isHistory=tab==="history";$("#shout-tab").classList.toggle("active",!isHistory);$("#history-tab").classList.toggle("active",isHistory);$("#shout-tab").setAttribute("aria-selected",String(!isHistory));$("#history-tab").setAttribute("aria-selected",String(isHistory));$("#shout-view").hidden=isHistory;$("#history-view").hidden=!isHistory;if(isHistory){if(historyTotal===0||historyOffset===0)loadHistory(1);if(location.hash!=="#history")history.replaceState(null,"","#history");}else if(location.hash!=="#shout")history.replaceState(null,"","#shout");}
async function loadStatus(){if(!session)return;const {data,error}=await supabase.rpc("yarnhub_shout_status");if(error){setMessage("We couldn't load your Shout pricing: "+error.message,"error");return;}shoutStatus=Array.isArray(data)?data[0]:data;if(!shoutStatus)return;isVip=await checkShoutTagPermission(supabase,session);updateShoutTagHint($("#shout-content").value,isVip,$("#shout-tag-hint"));$("#shout-credits-balance").textContent=money(shoutStatus.credits_balance);$("#shout-usage").textContent="You have added "+shoutStatus.discounted_shouts_used+" Shouts within 24 hours";}
function showPreview(){const value=$("#shout-content").value.trim();if(!value){setMessage("Write something before previewing your Shout.","error");return;}if(!updateShoutTagHint(value,isVip,$("#shout-tag-hint"))){setMessage("Only active VIP members can tag people in Shouts.","error");return;}if(value.length>2000){setMessage("Your Shout must be 2,000 characters or fewer.","error");return;}const segments=[...new Intl.Segmenter(undefined,{granularity:"grapheme"}).segment(value)];const emojiCount=segments.filter(x=>/\p{Extended_Pictographic}/u.test(x.segment)).length;if(emojiCount>3){setMessage("Please use no more than 3 smilies per Shout.","error");return;}if(!shoutStatus){setMessage("Your Shout pricing is still loading. Please try again.","error");return;}draft=value;$("#shout-preview-content").textContent=draft;const cost=Number(shoutStatus.discounted_shouts_used)<3?100:10000;$("#shout-preview-cost").textContent="Publishing this Shout will cost "+money(cost)+".";$("#shout-compose-form").hidden=true;$("#shout-preview-card").hidden=false;const previewImage=$("#shout-preview-image");const selectedImage=$("#shout-image").files?.[0];if(selectedImage){previewImage.src=URL.createObjectURL(selectedImage);previewImage.hidden=false;}else{previewImage.removeAttribute("src");previewImage.hidden=true;}$("#shout-preview-card").scrollIntoView({behavior:"smooth",block:"nearest"});setMessage("");}
async function publishShout(){const button=$("#shout-publish-button");button.disabled=true;button.textContent="Publishing…";let imagePath=null;const file=$("#shout-image").files?.[0];try{if(file){if(file.size>5*1024*1024)throw new Error("Image must be 5 MB or smaller.");const ext=({ "image/jpeg":"jpg","image/png":"png","image/webp":"webp","image/gif":"gif"})[file.type];if(!ext)throw new Error("Choose a JPG, PNG, WEBP or GIF image.");imagePath=session.user.id+"/"+crypto.randomUUID()+"."+ext;const {error:uploadError}=await supabase.storage.from("yarnhub-shouts").upload(imagePath,file,{contentType:file.type,upsert:false});if(uploadError)throw uploadError;}const {data,error}=await supabase.rpc("yarnhub_shout_publish",{p_content:draft,p_image_path:imagePath});button.disabled=false;button.textContent="OK Shout NOW";if(error){setMessage(error.message||"Your Shout could not be published.","error");await loadStatus();return;}const result=Array.isArray(data)?data[0]:data;$("#shout-content").value="";$("#shout-character-count").textContent="0 / 2000";$("#shout-image").value="";$("#shout-image-name").textContent="No image selected";$("#shout-preview-card").hidden=true;$("#shout-compose-form").hidden=false;$("#shout-preview-image").hidden=true;draft="";setMessage("Your Shout has been published! "+money(result?.charged_credits)+" deducted.","success");await loadStatus();await loadLatest();if(historyTotal>0)await loadHistory(historyPage);}catch(uploadOrPublishError){button.disabled=false;button.textContent="Confirm & Publish";setMessage(uploadOrPublishError.message||"Your Shout could not be published.","error");await loadStatus();}}
function applySession(nextSession){
 const wasSignedIn=!!session;
 session=nextSession||null;
 const signedIn=!!session;
 $("#shout-login-link").textContent=signedIn?"Member Home":"Login";
 $("#shout-login-link").href=signedIn?"dashboard.html":"index.html";
 $("#shout-login-prompt").hidden=signedIn;
 $("#shout-member-area").hidden=!signedIn;
 if(signedIn&&!wasSignedIn)loadStatus().catch(error=>setMessage(error.message||"Could not load Shout details.","error"));
 if(!signedIn){shoutStatus=null;isVip=false;$("#shout-credits-balance").textContent="—";$("#shout-usage").textContent="Sign in to view your Shout allowance.";}
}
async function init(){
 // Listen before reading the stored session so a refreshed or newly restored
 // Supabase session is reflected immediately on the Shout page.
 supabase.auth.onAuthStateChange((_event,nextSession)=>applySession(nextSession));
 const {data,error}=await supabase.auth.getSession();
 if(error)console.warn("Shout session check:",error.message);
 applySession(data?.session||null);
 if(session)await loadStatus();
}
$("#shout-tab").addEventListener("click",()=>selectTab("shout"));$("#history-tab").addEventListener("click",()=>selectTab("history"));
$("#shout-bottom-history").addEventListener("click",event=>{event.preventDefault();selectTab("history");window.scrollTo({top:0,behavior:"smooth"});});$("#shout-bottom-shout").addEventListener("click",event=>{event.preventDefault();selectTab("shout");$("#shout-compose-form").scrollIntoView({behavior:"smooth",block:"center"});});
$("#shout-compose-form").addEventListener("submit",event=>{event.preventDefault();showPreview();});
$("#shout-content").addEventListener("input",event=>{$("#shout-character-count").textContent=event.target.value.length+" / 2000";updateShoutTagHint(event.target.value,isVip,$("#shout-tag-hint"));});
$("#shout-edit-button").addEventListener("click",()=>{$("#shout-preview-card").hidden=true;$("#shout-compose-form").hidden=false;$("#shout-content").focus();});$("#shout-image").addEventListener("change",event=>{$("#shout-image-name").textContent=event.target.files?.[0]?.name||"No image selected";});
$("#shout-publish-button").addEventListener("click",publishShout);$("#shout-history-prev").addEventListener("click",()=>loadHistory(historyPage-1));$("#shout-history-next").addEventListener("click",()=>loadHistory(historyPage+1));$("#shout-history-jump").addEventListener("submit",event=>{event.preventDefault();loadHistory(Number($("#shout-history-page-input").value));});
const initial=location.hash==="#history"||new URLSearchParams(location.search).has("shout")?"history":"shout";await init();await loadLatest();if(initial==="history"){selectTab("history");const target=new URLSearchParams(location.search).get("shout");if(target){setTimeout(()=>document.getElementById("shout-card-"+target)?.scrollIntoView({behavior:"smooth",block:"center"}),500);}}
