import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";
const box=document.querySelector("#richest-list");
const fmt=n=>Number(n||0).toLocaleString("en-NG");
function node(tag,cls,text){const el=document.createElement(tag);if(cls)el.className=cls;if(text!==undefined)el.textContent=text;return el;}
async function load(){
 const {data,error}=await supabase.rpc("yarnhub_richest_members");
 box.replaceChildren();
 if(error){box.append(node("div","richest-status","The leaderboard is temporarily unavailable. Please try again later."));return;}
 if(!data?.length){box.append(node("div","richest-status","No members have a positive YC balance yet."));return;}
 data.forEach(person=>{
  const row=node("article","richest-row");
  const pos=node("div","richest-position",person.rank_number===1?"🥇":person.rank_number===2?"🥈":person.rank_number===3?"🥉":"#"+person.rank_number);
  let avatar;
  if(person.avatar_url){avatar=document.createElement("img");avatar.className="richest-avatar";avatar.src=person.avatar_url;avatar.alt="";avatar.loading="lazy";avatar.referrerPolicy="no-referrer";}
  else avatar=node("div","richest-avatar",(person.display_name||person.username||"?").trim().slice(0,1).toUpperCase());
  const name=node("div","richest-name");
  const link=node("a","");link.href="profile.html?username="+encodeURIComponent(person.username);link.style.cssText="color:inherit;text-decoration:none";
  link.append(node("strong","",person.display_name||person.username),node("small","","@"+person.username));
  name.append(link,node("span","richest-rank",person.rank_name+(person.is_immortal?" · Special award":"")));
  const balance=node("div","richest-balance",fmt(person.yc_balance)+" YC");balance.append(node("small","","YarnHub Coins"));
  row.append(pos,avatar,name,balance);box.append(row);
 });
}
load();
