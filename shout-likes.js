export async function attachShoutLike(card,shout,supabase,session){
 const wrap=document.createElement("div");wrap.className="shout-actions";
 const button=document.createElement("button");button.type="button";button.className="shout-action-button";
 const count=document.createElement("span");count.className="shout-action-count";
 const {data,error}=await supabase.rpc("yarnhub_shout_interactions",{p_shout_id:shout.id});
 let liked=!!data?.[0]?.liked;count.textContent=String(data?.[0]?.like_count??0);
 button.textContent="❤️ Like ["+count.textContent+"]";
 button.disabled=!session||!!error;
 if(!session)button.title="Sign in to like Shouts";
 button.addEventListener("click",async()=>{button.disabled=true;const {data:result,error:err}=await supabase.rpc("yarnhub_shout_toggle_like",{p_shout_id:shout.id});button.disabled=false;if(err){button.title=err.message;return;}liked=!!result?.[0]?.liked;count.textContent=String(result?.[0]?.like_count??0);button.textContent="❤️ Like ["+count.textContent+"]";});
 const view=document.createElement("a");view.className="shout-action-button shout-likers-link";view.href="shout-likes.html?shout="+encodeURIComponent(shout.id);view.textContent="👥";view.title="View who liked this Shout";view.setAttribute("aria-label","View who liked this Shout");\n wrap.append(button,view);card.append(wrap);
}
