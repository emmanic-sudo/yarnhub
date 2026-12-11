import { renderShoutTags } from "./shout-tags.js";
export async function attachShoutComments(card,shout,supabase,session){
 const details=document.createElement("details");details.className="shout-comments";
 const summary=document.createElement("summary");summary.textContent="Comments and replies";details.append(summary);
 const list=document.createElement("div");list.className="shout-comment-list";list.textContent="Open to load comments.";details.append(list);
 const form=document.createElement("form");form.className="shout-comment-form";
 const input=document.createElement("textarea");input.rows=2;input.maxLength=500;input.placeholder=session?"Write a comment… (VIP members can use @tags)":"Sign in to comment";input.disabled=!session;input.required=true;
 const send=document.createElement("button");send.type="submit";send.className="shout-action-button";send.textContent="Comment";send.disabled=!session;
 const status=document.createElement("small");status.className="shout-inline-status";
 let parentId=null;
 form.append(input,send);details.append(form,status);card.append(details);
 async function load(){const {data,error}=await supabase.rpc("yarnhub_shout_comment_list",{p_shout_id:shout.id});list.replaceChildren();if(error){list.textContent="Comments are temporarily unavailable.";return;}if(!data?.length){list.textContent="No comments yet. Start the conversation.";return;}for(const c of data){const item=document.createElement("div");item.className="shout-comment";const head=document.createElement("div");head.className="shout-comment-head";const author=document.createElement("a");author.href="profile.html?username="+encodeURIComponent(c.username);author.textContent=c.display_name||c.username;const date=document.createElement("time");date.textContent=new Intl.DateTimeFormat("en-NG",{day:"numeric",month:"short",hour:"2-digit",minute:"2-digit",timeZone:"Africa/Lagos"}).format(new Date(c.created_at));head.append(author,date);const body=document.createElement("p");renderShoutTags(body,c.content);item.append(head,body);if(session){const reply=document.createElement("button");reply.type="button";reply.className="shout-reply-button";reply.textContent="Reply";reply.addEventListener("click",()=>{parentId=c.id;input.placeholder="Replying to "+(c.display_name||c.username)+"…";input.focus();});item.append(reply);}list.append(item);}}
 details.addEventListener("toggle",()=>{if(details.open)load();});
 form.addEventListener("submit",async e=>{e.preventDefault();const content=input.value.trim();if(!content)return;send.disabled=true;status.textContent="Posting…";const {error}=await supabase.rpc("yarnhub_shout_add_comment",{p_shout_id:shout.id,p_content:content,p_parent_comment_id:parentId});send.disabled=false;if(error){status.textContent=error.message;return;}input.value="";parentId=null;input.placeholder="Write a comment… (VIP members can use @tags)";status.textContent="Comment posted.";await load();});
}
