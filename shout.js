import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";
import { attachShoutLike } from "./shout-likes.js?v=20261211-2";
import { attachShoutComments } from "./shout-comments.js?v=20261211-2";
import { attachShoutRepost } from "./shout-reposts.js?v=20261211-2";
import { checkShoutTagPermission, updateShoutTagHint, renderShoutTags } from "./shout-tags.js?v=20261211-2";
import { mountShoutNotifications } from "./shout-notifications.js?v=20261211-2";
const supabase=createClient("https://ylikssojlqsbgrglcrdr.supabase.co","sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA");
const $=s=>document.querySelector(s),PAGE_SIZE=20;
let session=null,shoutStatus=null,historyOffset=0,historyLoading=false,draft="",isVip=false;
const setMessage=(message,kind="")=>{const el=$("#shout-message");el.textContent=message;el.className="shout-message"+(kind?" "+kind:"");};
const money=value=>Number(value||0).toLocaleString("en-NG")+" Credits";
const localTime=value=>new Intl.DateTimeFormat("en-NG",{day:"numeric",month:"short",year:"numeric",hour:"2-digit",minute:"2-digit",timeZone:"Africa/Lagos"}).format(new Date(value));
function makeShoutCard(shout){
 const card=document.createElement("article");card.className="shout-card";card.id="shout-card-"+shout.id;
 const meta=document.createElement("div");meta.className="shout-card-meta";
 const identity=document.createElement("div");identity.className="shout-card-identity";
 if(shout.avatar_url&&/^https?:\/\//i.test(shout.avatar_url)){const img=document.createElement("img");img.className="shout-avatar";img.src=shout.avatar_url;img.alt="";img.loading="lazy";img.onerror=()=>img.remove();identity.append(img);}
 else{const avatar=document.createElement("span");avatar.className="shout-avatar shout-avatar-fallback";avatar.textContent=(shout.display_name||shout.username||"?").trim().charAt(0).toUpperCase();identity.append(avatar);}
 const who=document.createElement("div");who.className="shout-author-block";const name=document.createElement("a");name.className="shout-author";name.href="profile.html?username="+encodeURIComponent(shout.username);name.textContent=shout.display_name||shout.username;
 const handle=document.createElement("span");handle.className="shout-handle";handle.textContent="@"+shout.username;who.append(name,handle);identity.append(who);
 const time=document.createElement("time");time.dateTime=shout.created_at;time.textContent=localTime(shout.created_at);meta.append(identity,time);
 const body=document.createElement("p");body.className="shout-card-content";renderShoutTags(body,shout.content);card.append(meta,body);
 Promise.all([attachShoutLike(card,shout,supabase,session),attachShoutComments(card,shout,supabase,session),attachShoutRepost(card,shout,supabase,session)]).catch(error=>console.warn("Shout interactions unavailable:",error));
 return card;
}
function renderList(target,rows,empty){const el=$(target);el.replaceChildren();if(!rows?.length){const p=document.createElement("p");p.className="empty-feed";p.textContent=empty;el.append(p);return;}rows.forEach(row=>el.append(makeShoutCard(row)));}
async function loadLatest(){const {data,error}=await supabase.rpc("yarnhub_shout_list",{p_limit:4,p_offset:0});if(error){renderList("#shout-latest-list",[],"Shouts are temporarily unavailable. Please refresh.");console.warn(error.message);return;}renderList("#shout-latest-list",data||[],"No Shouts yet. Be the first to publish one!");}
async function loadHistory(reset=false){
 if(historyLoading)return;historyLoading=true;const more=$("#shout-history-more");more.disabled=true;more.textContent="Loading…";
 if(reset){historyOffset=0;$("#shout-history-list").replaceChildren();}
 const {data,error}=await supabase.rpc("yarnhub_shout_list",{p_limit:PAGE_SIZE,p_offset:historyOffset});historyLoading=false;
 if(error){if(historyOffset===0)renderList("#shout-history-list",[],"Shout History is temporarily unavailable.");setMessage(error.message,"error");more.hidden=true;more.disabled=false;more.textContent="Load more Shouts";return;}
 const rows=data||[];if(reset&&!rows.length)renderList("#shout-history-list",[],"No Shouts have been published in the last seven days.");else rows.forEach(row=>$("#shout-history-list").append(makeShoutCard(row)));
 historyOffset+=rows.length;more.hidden=rows.length<PAGE_SIZE;more.disabled=false;more.textContent="Load more Shouts";
}
function selectTab(tab){const isHistory=tab==="history";$("#shout-tab").classList.toggle("active",!isHistory);$("#history-tab").classList.toggle("active",isHistory);$("#shout-tab").setAttribute("aria-selected",String(!isHistory));$("#history-tab").setAttribute("aria-selected",String(isHistory));$("#shout-view").hidden=isHistory;$("#history-view").hidden=!isHistory;if(isHistory){if(historyOffset===0)loadHistory(true);if(location.hash!=="#history")history.replaceState(null,"","#history");}else if(location.hash!=="#shout")history.replaceState(null,"","#shout");}
async function loadStatus(){if(!session)return;const {data,error}=await supabase.rpc("yarnhub_shout_status");if(error){setMessage("We couldn't load your Shout pricing: "+error.message,"error");return;}shoutStatus=Array.isArray(data)?data[0]:data;if(!shoutStatus)return;isVip=await checkShoutTagPermission(supabase,session);updateShoutTagHint($("#shout-content").value,isVip,$("#shout-tag-hint"));$("#shout-credits-balance").textContent=money(shoutStatus.credits_balance);$("#shout-usage").textContent=shoutStatus.discounted_shouts_remaining+" discounted Shout"+(shoutStatus.discounted_shouts_remaining===1?"":"s")+" remaining today · "+shoutStatus.discounted_shouts_used+"/5 used";}
function showPreview(){const value=$("#shout-content").value.trim();if(!value){setMessage("Write something before previewing your Shout.","error");return;}if(!updateShoutTagHint(value,isVip,$("#shout-tag-hint"))){setMessage("Only active VIP members can tag people in Shouts.","error");return;}if(value.length>280){setMessage("Your Shout must be 280 characters or fewer.","error");return;}if(!shoutStatus){setMessage("Your Shout pricing is still loading. Please try again.","error");return;}draft=value;$("#shout-preview-content").textContent=draft;const cost=Number(shoutStatus.discounted_shouts_used)<5?200:10000;$("#shout-preview-cost").textContent="Publishing this Shout will cost "+money(cost)+".";$("#shout-preview-card").hidden=false;$("#shout-preview-card").scrollIntoView({behavior:"smooth",block:"nearest"});setMessage("");}
async function publishShout(){const button=$("#shout-publish-button");button.disabled=true;button.textContent="Publishing…";const {data,error}=await supabase.rpc("yarnhub_shout_publish",{p_content:draft});button.disabled=false;button.textContent="Confirm & Publish";if(error){setMessage(error.message||"Your Shout could not be published.","error");await loadStatus();return;}const result=Array.isArray(data)?data[0]:data;$("#shout-content").value="";$("#shout-character-count").textContent="0 / 280";$("#shout-preview-card").hidden=true;draft="";setMessage("Your Shout has been published! "+money(result?.charged_credits)+" deducted.","success");await Promise.all([loadStatus(),loadLatest()]);if(historyOffset>0)await loadHistory(true);}
async function init(){const {data,error}=await supabase.auth.getSession();if(error)console.warn(error.message);session=data?.session||null;$("#shout-login-link").textContent=session?"Member Home":"Login";$("#shout-login-link").href=session?"dashboard.html":"index.html";$("#shout-login-prompt").hidden=!!session;$("#shout-member-area").hidden=!session;if(session)await loadStatus();await loadLatest();}
$("#shout-tab").addEventListener("click",()=>selectTab("shout"));$("#history-tab").addEventListener("click",()=>selectTab("history"));
$("#shout-compose-form").addEventListener("submit",event=>{event.preventDefault();showPreview();});
$("#shout-content").addEventListener("input",event=>{$("#shout-character-count").textContent=event.target.value.length+" / 280";updateShoutTagHint(event.target.value,isVip,$("#shout-tag-hint"));});
$("#shout-edit-button").addEventListener("click",()=>{$("#shout-preview-card").hidden=true;$("#shout-content").focus();});
$("#shout-publish-button").addEventListener("click",publishShout);$("#shout-history-more").addEventListener("click",()=>loadHistory(false));
const initial=location.hash==="#history"||new URLSearchParams(location.search).has("shout")?"history":"shout";await init();if(session)await mountShoutNotifications(supabase,session);if(initial==="history"){selectTab("history");const target=new URLSearchParams(location.search).get("shout");if(target){setTimeout(()=>document.getElementById("shout-card-"+target)?.scrollIntoView({behavior:"smooth",block:"center"}),500);}}
