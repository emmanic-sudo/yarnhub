import { supabase } from "./yarnhub-client.js?v=20261215-profile-core1";
const params=new URLSearchParams(location.search);let username=(params.get("username")||"").trim();
const groups={
"profile-links":[["Basic Profile","profile.html"],["Personal Info","profile-personal.html"],["Site Info","profile-site.html"],["Edit Profile","edit-profile.html"],["All Profile Sections","profile-sections.html"]],
"community-links":[["Friends","profile-friends.html"],["Manage Friends","friends.html"],["Followers","followers.html"],["Following","following.html"],["Received Friend Requests","received-requests.html"],["Sent Friend Requests","sent-requests.html"],["Find Members","find-members.html"],["Profile Interactions","profile-interactions.html"]],
"content-links":[["Badges","profile-badges.html"],["Achievements","achievements.html"],["Guestbook","profile-guestbook.html"],["Member Timeline","profile-timeline.html"],["Photos","photos.html"],["Statistics","profile-statistics.html"],["Profile Visitors","profile-visitors.html"]],
"settings-links":[["Customise Profile","profile-customise.html"],["Preview Studio","profile-preview-studio.html"],["Saved Designs","profile-saved-designs.html"],["Profile Privacy","profile-privacy.html"],["Blocked Members","profile-blocked.html"],["Credits","bonus-credits.html"],["Gold Coins","gold-coins.html"],["Report Member","profile-report.html"],["Block Member","profile-block.html"]]
};
const $=s=>document.querySelector(s);
const {data:{session}}=await supabase.auth.getSession();if(!session){location.replace("index.html");}
else{
 if(!username){const {data}=await supabase.from("profiles").select("username").eq("id",session.user.id).maybeSingle();username=data?.username||"";}
 if(username){$("#back").href="profile.html?username="+encodeURIComponent(username);$("#title").textContent=username+"'s Profile Sections";}
 const {data:me}=await supabase.from("profiles").select("username").eq("id",session.user.id).maybeSingle();
 const viewingSelf=!!me?.username&&me.username.toLowerCase()===username.toLowerCase();
 if(!viewingSelf){groups["community-links"]=groups["community-links"].filter(([label])=>label!=="Manage Friends");groups["profile-links"]=groups["profile-links"].filter(([label])=>label!=="Edit Profile");groups["content-links"]=groups["content-links"].filter(([label])=>label!=="Profile Visitors");groups["settings-links"]=groups["settings-links"].filter(([label])=>!["Saved Designs","Profile Privacy","Blocked Members","Report Member","Block Member","Credits","Gold Coins","Customise Profile","Preview Studio"].includes(label));groups["community-links"]=groups["community-links"].filter(([label])=>!["Friend Requests","Profile Interactions"].includes(label));}
 for(const [id,items] of Object.entries(groups)){const host=document.getElementById(id);host.innerHTML=items.map(([label,path])=>{const needsUser=!["profile-customise.html","profile-preview-studio.html","profile-saved-designs.html","profile-privacy.html","profile-blocked.html","friend-requests.html","received-requests.html","sent-requests.html","find-members.html","friends.html","profile-interactions.html","bonus-credits.html","gold-coins.html","edit-profile.html"].includes(path);const url=path+(needsUser&&username?"?username="+encodeURIComponent(username):"");return '<a href="'+url+'">'+label+' <span>Open →</span></a>';}).join("");}
}