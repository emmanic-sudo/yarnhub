export async function attachShoutRepost(card,shout,supabase,session){
 const wrap=document.createElement("div");wrap.className="shout-repost-row";
 const button=document.createElement("button");button.type="button";button.className="shout-action-button";
 const {data,error}=await supabase.rpc("yarnhub_shout_interactions",{p_shout_id:shout.id});
 let reposted=!!data?.[0]?.reposted;const count=Number(data?.[0]?.repost_count??0);
 button.textContent=(reposted?"↪ Reposted":"↗ Repost")+" · "+count;button.disabled=!session||!!error;if(!session)button.title="Sign in to repost";
 button.addEventListener("click",async()=>{button.disabled=true;const {data:result,error:err}=await supabase.rpc("yarnhub_shout_toggle_repost",{p_shout_id:shout.id});button.disabled=false;if(err){button.title=err.message;return;}reposted=!!result?.[0]?.reposted;button.textContent=(reposted?"↪ Reposted":"↗ Repost")+" · "+(result?.[0]?.repost_count??0);});
 wrap.append(button);card.append(wrap);
}
