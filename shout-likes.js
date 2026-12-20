export async function attachShoutLike(card,shout,supabase,session){
 const wrap=document.createElement("div");
 wrap.className="shout-actions";
 const button=document.createElement("button");
 button.type="button";
 button.className="shout-action-button";
 button.textContent="❤️ Like [0]";
 button.disabled=!session;
 if(!session)button.title="Sign in to like Shouts";
 try{
  const {data,error}=await supabase.rpc("yarnhub_shout_interactions",{p_shout_id:shout.id});
  if(error)throw error;
  let liked=!!data?.[0]?.liked;
  const count=Number(data?.[0]?.like_count||0);
  button.textContent=(liked?"❤️ Liked [":"❤️ Like [")+count+"]";
  button.addEventListener("click",async()=>{
   if(button.disabled)return;
   button.disabled=true;
   try{
    const {data:result,error:toggleError}=await supabase.rpc("yarnhub_shout_toggle_like",{p_shout_id:shout.id});
    if(toggleError)throw toggleError;
    liked=!!result?.[0]?.liked;
    button.textContent=(liked?"❤️ Liked [":"❤️ Like [")+Number(result?.[0]?.like_count||0)+"]";
    if(liked){
     const message=document.querySelector("#shout-message");
     if(message){
      message.replaceChildren();
      message.className="shout-message success";
      const confirmation=document.createElement("span");
      confirmation.textContent="✅ You Liked The Shout";
      const home=document.createElement("a");
      home.href="dashboard.html";
      home.textContent="* Home";
      home.style.marginLeft="10px";
      message.append(confirmation,document.createTextNode(" "),home);
     }
    }
   }catch(err){button.title=err.message||"Could not update Like."; }
   finally{button.disabled=!session;}
  });
 }catch(err){
  button.disabled=true;
  button.title=err.message||"Like is temporarily unavailable.";
  console.warn("Shout like status unavailable:",err);
 }
 wrap.append(button);
 card.append(wrap);
}
