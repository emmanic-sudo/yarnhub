import { supabase, getYarnHubSession } from "./yarnhub-client.js";
const $=id=>document.getElementById(id);
let user=null,clubs=[],members=[],profileMap=new Map(),myMemberships=new Set(),myRank=1,myBalance=0;
const money=n=>Number(n||0).toLocaleString("en-NG");
const safe=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
function status(id,msg,error=false){const el=$(id);el.textContent=msg;el.classList.toggle("error",!!error)}
async function boot(){
 const {data,error}=await getYarnHubSession();
 if(error)throw error;
 user=data?.session?.user;
 if(!user){$("clubs").innerHTML='<div class="empty">Please sign in to discover and join YarnHub Clubs. <a href="dashboard-fresh.html">Return to YarnHub</a>.</div>';$("create-btn").disabled=true;return}
 const [rank,wallet,clubRes,memberRes]=await Promise.all([
  supabase.from("yarnhub_member_rank_progress").select("current_rank").eq("user_id",user.id).maybeSingle(),
  supabase.rpc("yarnhub_get_bonus_status",{p_user_id:user.id}),
  supabase.from("yarnhub_clubs").select("*").eq("status","active").order("created_at",{ascending:false}),
  supabase.from("yarnhub_club_members").select("club_id,role,status").eq("user_id",user.id)
 ]);
 if(rank.error)throw rank.error;if(wallet.error)throw wallet.error;if(clubRes.error)throw clubRes.error;if(memberRes.error)throw memberRes.error;
 myRank=rank.data?.current_rank||1;myBalance=wallet.data?.[0]?.balance??0;
 $("wallet-balance").textContent=money(myBalance)+" Credits";
 $("rank-status").textContent="Your rank: "+(myRank>=4?"Rank "+myRank+" · Eligible":"Rank "+myRank+" · Rank 4 required");
 clubs=clubRes.data||[];members=memberRes.data||[];myMemberships=new Set(members.filter(m=>m.status==="active").map(m=>m.club_id));
 const ownerIds=[...new Set(clubs.map(c=>c.owner_id))];
 if(ownerIds.length){const p=await supabase.from("profiles").select("id,username,display_name").in("id",ownerIds);if(!p.error)for(const x of p.data||[])profileMap.set(x.id,x)}
 const counts=new Map();const all=await supabase.from("yarnhub_club_members").select("club_id").eq("status","active");
 if(!all.error)for(const m of all.data||[])counts.set(m.club_id,(counts.get(m.club_id)||0)+1);
 clubs=clubs.map(c=>({...c,member_count:counts.get(c.id)||0}));
 render();
 if(myRank<4){$("create-btn").disabled=true;$("create-btn").textContent="Rank 4 Required"}
}
function render(){
 const q=$("search").value.trim().toLowerCase(),cat=$("category").value;
 const list=clubs.filter(c=>(!cat||c.category===cat)&&(!q||(c.name+" "+c.description+" "+c.category).toLowerCase().includes(q)));
 $("club-count").textContent=list.length+" clubs";
 $("clubs").innerHTML=list.length?list.map(c=>{const owner=profileMap.get(c.owner_id);const joined=myMemberships.has(c.id);return '<article class="club"><h3>'+safe(c.name)+'</h3><div class="club-meta"><span class="tag">'+safe(c.category)+'</span><span>'+c.member_count+' members</span><span>Owner: '+safe(owner?.display_name||owner?.username||"YarnHub member")+'</span></div><p>'+safe(c.description||"A YarnHub community. Join the conversation.")+'</p><div class="row"><span class="hint">'+(joined?"You are a member":"Discover this community")+'</span>'+(joined?'<a class="btn alt" href="club.html?id='+encodeURIComponent(c.id)+'">Open Club</a>':'<button class="btn join-btn" data-id="'+c.id+'">Join Club</button>')+'</div></article>'}).join(""):'<div class="empty">No clubs found. Try another search or create the first club.</div>';
 document.querySelectorAll(".join-btn").forEach(b=>b.addEventListener("click",()=>join(b.dataset.id,b)));
}
async function join(id,btn){
 btn.disabled=true;btn.textContent="Joining…";
 const {error}=await supabase.rpc("yarnhub_club_join",{p_club_id:id});
 if(error){status("directory-status",error.message,true);btn.disabled=false;btn.textContent="Join Club";return}
 myMemberships.add(id);status("directory-status","You joined the club successfully.");render();
}
$("search").addEventListener("input",render);$("category").addEventListener("change",render);
$("create-form").addEventListener("submit",async e=>{
 e.preventDefault();if(!user){status("create-status","Sign in first.",true);return}if(myRank<4){status("create-status","Rank 4 (Active Member) is required.",true);return}
 const btn=$("create-btn");btn.disabled=true;btn.textContent="Creating…";status("create-status","Checking eligibility and Credits…");
 const {data,error}=await supabase.rpc("yarnhub_club_create",{p_name:$("club-name").value.trim(),p_description:$("club-description").value.trim(),p_category:$("club-category").value});
 if(error){status("create-status",error.message,true);btn.disabled=false;btn.textContent="Create Club";return}
 status("create-status","Club created successfully. 100,000 Credits were charged.");location.href="club.html?id="+encodeURIComponent(data);
});
boot().catch(e=>{console.error(e);status("directory-status",e.message||"Could not load Clubs. Refresh and try again.",true);$("clubs").innerHTML='<div class="empty">Could not load Clubs. Please refresh the page.</div>'});