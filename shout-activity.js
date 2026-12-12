import { supabase } from "./yarnhub-client.js?v=20261212-shared-client";
const $=s=>document.querySelector(s);
const type=document.body.dataset.activity;
const config={
 comments:{title:"ShoutBox Comments",rpc:"yarnhub_shout_comments_feed",empty:"No comments on active Shouts yet."},
 likes:{title:"ShoutBox Likes",rpc:"yarnhub_shout_likes_feed",empty:"No likes on active Shouts yet."},
 tags:{title:"ShoutBox Tags",rpc:"yarnhub_shout_tags_feed",empty:"No member tags in active Shouts yet."}
};
function el(tag,cls,content){const n=document.createElement(tag);if(cls)n.className=cls;if(content!==undefined)n.textContent=content;return n;}
function profileLink(username,label){const a=el("a","activity-user",label||("@"+username));a.href="profile.html?username="+encodeURIComponent(username||"");return a;}
function time(value){return value?new Intl.DateTimeFormat("en-NG",{day:"2-digit",month:"short",year:"numeric",hour:"2-digit",minute:"2-digit",timeZone:"Africa/Lagos"}).format(new Date(value)):"";}
function card(title,subtitle,body,date){const box=el("article","activity-card");const h=el("div","activity-card-head");h.append(title);const d=el("time","",time(date));h.append(d);box.append(h);if(subtitle)box.append(subtitle);box.append(el("p","activity-quote",body||""));return box;}
async function boot(){
 const cfg=config[type];if(!cfg)return;
 document.title="YarnHub — "+cfg.title;$("#activity-title").textContent=cfg.title;
 const {data:{session}}=await supabase.auth.getSession();
 if(!session){location.replace("index.html");return;}
 const shoutFilter=new URLSearchParams(location.search).get("shout");
 const {data,error}=await supabase.rpc(cfg.rpc,{p_limit:100});
 const list=$("#activity-list");list.replaceChildren();
 if(error){list.append(el("p","activity-empty","Could not load this ShoutBox activity: "+error.message));return;}
 const rows=(data||[]).filter(row=>!shoutFilter||String(row.shout_id)===String(shoutFilter));
 if(!rows.length){list.append(el("p","activity-empty",cfg.empty));return;}
 if(shoutFilter){const note=el("p","activity-note","Showing activity for the selected Shout.");list.before(note);}
 for(const row of rows){
  let box,sub;
  if(type==="comments"){
   sub=el("div","activity-subline");sub.append(profileLink(row.commenter_username,row.commenter_display_name||row.commenter_username),el("span",""," commented on "),profileLink(row.shout_username,row.shout_display_name||row.shout_username));
   box=card("Comment",sub,row.comment_content,row.comment_created_at);
   box.append(el("p","activity-context","Original Shout: "+(row.shout_content||"")));
  }else if(type==="likes"){
   sub=el("div","activity-subline");sub.append(profileLink(row.liker_username,row.liker_display_name||row.liker_username),el("span",""," liked "),profileLink(row.shout_username,row.shout_display_name||row.shout_username));
   box=card("Like",sub,row.shout_content,row.liked_at);
  }else{
   sub=el("div","activity-subline");sub.append(profileLink(row.shout_username,row.shout_display_name||row.shout_username),el("span",""," tagged "),profileLink(row.tagged_username,row.tagged_display_name||row.tagged_username));
   box=card("Member tag",sub,row.shout_content,row.shout_created_at);
  }
  const link=el("a","activity-open","Open ShoutBox");link.href="shout.html#history";box.append(link);list.append(box);
 }
}
boot().catch(error=>{$("#activity-list").replaceChildren(el("p","activity-empty","Unable to load this page. Please refresh."));console.error(error);});
