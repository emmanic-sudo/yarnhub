import { supabase, getYarnHubSession, withYarnHubTimeout } from "./yarnhub-client.js?v=20261212-shared-client";

const $ = (selector) => document.querySelector(selector);
const put = (selector, value) => { const node = $(selector); if (node) node.textContent = value; };
const status = (message, error = false) => { const node = $("#preview-status"); if (node) { node.textContent = message; node.classList.toggle("preview-error", error); } };
const deadline = (promise, label) => withYarnHubTimeout(promise, label, 12000);

put("#member-date", new Intl.DateTimeFormat(undefined,{weekday:"short",day:"2-digit",month:"short",year:"numeric",hour:"2-digit",minute:"2-digit"}).format(new Date()));
const logoutButton = $("#logout-button");
logoutButton?.addEventListener("click", async () => {
  logoutButton.disabled = true;
  logoutButton.textContent = "Signing out…";
  try {
    const { error } = await deadline(supabase.auth.signOut(), "Sign out");
    if (error) throw error;
    window.location.replace("index.html");
  } catch (error) {
    console.error("YarnHub preview logout failed:", error);
    logoutButton.disabled = false;
    logoutButton.textContent = "Try Logout Again";
    status("Logout could not finish. Please try again.", true);
  }
});

async function runSection(name, task, fallback) {
  try { await deadline(task(), name); }
  catch (error) { console.error("Dashboard preview " + name + ":", error); fallback?.(error); }
}

async function start() {
  let result;
  try { result = await getYarnHubSession(15000); }
  catch (error) { status("Could not verify your sign-in. Reload and try again.", true); put("#member-greeting","Connection problem"); return; }
  const session = result.data?.session;
  if (result.error || !session) {
    status("You are not signed in. Returning to login…", true);
    window.setTimeout(() => window.location.replace("index.html"), 900);
    return;
  }
  status("Signed in. Loading your dashboard sections…");
  const uid = session.user.id;

  await Promise.allSettled([
    runSection("profile", async () => {
      const {data,error}=await supabase.from("profiles").select("username,display_name,country").eq("id",uid).single();
      if(error) throw error;
      const name=data.display_name||data.username||"Member";
      put("#member-greeting","Welcome, "+name+"!");
      put("#member-country","@"+data.username+(data.country?" · "+data.country:""));
    }, () => { put("#member-greeting","Welcome to YarnHub"); put("#member-country","Your profile details could not be loaded."); }),

    runSection("inbox", async () => {
      const {count,error}=await supabase.from("messages").select("id",{count:"exact",head:true}).neq("sender_id",uid).is("read_at",null);
      if(error) throw error;
      put("#inbox-count","("+(count||0)+" new)");
      put("#inbox-menu-count","["+(count||0)+" new messages]");
    }, () => { put("#inbox-count","(Retry)"); put("#inbox-menu-count","Inbox unavailable"); }),

    runSection("friends", async () => {
      const {data,error}=await supabase.from("friend_requests").select("requester_id,recipient_id,status").or("requester_id.eq."+uid+",recipient_id.eq."+uid);
      if(error) throw error;
      const rows=data||[];
      const friends=rows.filter(row=>row.status==="accepted").length;
      const requests=rows.filter(row=>row.status==="pending"&&row.recipient_id===uid).length;
      put("#friends-nav-count","("+friends+" friends)");
      put("#friends-menu-count","["+friends+" friends · "+requests+" requests]");
    }, () => { put("#friends-nav-count","(Retry)"); put("#friends-menu-count","Friends unavailable"); }),

    runSection("statistics", async () => {
      const [users,staff,vip]=await Promise.all([
        supabase.from("profiles").select("id",{count:"exact",head:true}),
        supabase.rpc("yarnhub_list_staff_members"),
        supabase.rpc("yarnhub_list_vip_members")
      ]);
      put("#users-count",users.error?"Retry":String(users.count??0));
      put("#staff-count",staff.error?"Retry":String(staff.data?.length??0));
      put("#vip-count",vip.error?"Retry":String(vip.data?.length??0));
      if(users.error||staff.error||vip.error) throw new Error("One or more statistics could not be loaded.");
    }, () => { put("#users-count","Unavailable"); put("#staff-count","Unavailable"); put("#vip-count","Unavailable"); }),

    runSection("Member of the Day", async () => {
      const {data,error}=await supabase.rpc("yarnhub_get_member_day_page",{p_page:1});
      if(error) throw error;
      const leader=data?.[0];
      put("#member-day-leader",leader?.username?"@"+leader.username:"No. 1 not available");
      if(leader?.username) $("#member-day-leader").href="profile.html?username="+encodeURIComponent(leader.username);
    }, () => put("#member-day-leader","Temporarily unavailable")),

    runSection("ShoutBox", async () => {
      const {data,error}=await supabase.rpc("yarnhub_shout_list",{p_limit:4,p_offset:0});
      if(error) throw error;
      const feed=$("#shout-feed"); feed.replaceChildren();
      if(!data?.length){feed.textContent="No Shouts yet. Be the first to post.";return;}
      for(const shout of data){
        const article=document.createElement("article"); article.className="shout-preview";
        const author=document.createElement("a"); author.href="profile.html?username="+encodeURIComponent(shout.username); author.textContent=shout.display_name||shout.username||"YarnHub member";
        const meta=document.createElement("small"); meta.append(author,document.createTextNode(" · "+new Intl.DateTimeFormat("en-GB",{day:"2-digit",month:"short",hour:"2-digit",minute:"2-digit"}).format(new Date(shout.created_at))));
        const body=document.createElement("p"); body.textContent=shout.content||"";
        article.append(meta,body); feed.append(article);
      }
    }, () => put("#shout-feed","ShoutBox is temporarily unavailable."))
  ]);
  status("Dashboard preview loaded. If a section says Retry or Unavailable, that section's request failed; check the browser console or report which one.");
}
start();
