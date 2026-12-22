import { supabase, getYarnHubSession } from "./yarnhub-client.js";

const EVENT = "emmanic-birthday-2026";
const OWNER_USERNAME = "emmanic";
const $ = (selector) => document.querySelector(selector);
const feed = $("#wish-feed");
const form = $("#wish-form");
const message = $("#wish-message");
const status = $("#wish-status");
const submit = $("#wish-submit");

function node(tag, className, value) {
  const item = document.createElement(tag);
  if (className) item.className = className;
  if (value !== undefined) item.textContent = value;
  return item;
}
function showStatus(text, isError = false) {
  status.textContent = text;
  status.classList.toggle("error", isError);
}
function timeLabel(value) {
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? "" : date.toLocaleString([], {
    day: "numeric", month: "short", hour: "numeric", minute: "2-digit"
  });
}
let currentUser = null;

async function loadOwner() {
  const { data, error } = await supabase.from("profiles")
    .select("display_name,username,avatar_url")
    .eq("username", OWNER_USERNAME).maybeSingle();
  if (error || !data) return;
  $("#owner-name").textContent = data.display_name || data.username || "Emmanic";
  const avatar = $("#owner-avatar");
  if (data.avatar_url) {
    avatar.src = data.avatar_url;
    avatar.onerror = () => { avatar.hidden = true; };
  } else {
    avatar.hidden = true;
  }
}

async function loadWishes() {
  feed.replaceChildren(node("div", "empty", "Loading birthday wishes…"));
  const { data, error } = await supabase.from("yarnhub_celebration_wishes")
    .select("id,user_id,message,created_at,profile:profiles(username,display_name)")
    .eq("event_slug", EVENT)
    .order("created_at", { ascending: false })
    .limit(100);
  if (error) {
    feed.replaceChildren(node("div", "empty", "Could not load wishes. Please refresh."));
    console.error("Celebration wishes:", error);
    return;
  }
  if (!data?.length) {
    feed.replaceChildren(node("div", "empty", "Be the first to send Emmanic a birthday wish! 🎂"));
    return;
  }
  feed.replaceChildren();
  for (const wish of data) {
    const card = node("article", "wish");
    const head = node("div", "wish-head");
    const name = node("span", "wish-name", wish.profile?.display_name || wish.profile?.username || "YarnHub member");
    const time = node("time", "wish-time", timeLabel(wish.created_at));
    head.append(name, time);
    card.append(head, node("p", "wish-message", wish.message));
    if (currentUser && wish.user_id === currentUser.id) {
      const remove = node("button", "delete", "Delete my wish");
      remove.type = "button";
      remove.addEventListener("click", async () => {
        if (!confirm("Delete your birthday wish?")) return;
        remove.disabled = true;
        const { error: deleteError } = await supabase.from("yarnhub_celebration_wishes")
          .delete().eq("id", wish.id).eq("user_id", currentUser.id);
        if (deleteError) {
          remove.disabled = false;
          alert("Could not delete the wish: " + deleteError.message);
        } else {
          await loadWishes();
        }
      });
      card.append(remove);
    }
    feed.append(card);
  }
}

message.addEventListener("input", () => {
  $("#wish-count").textContent = message.value.length + " / 300";
});
form.addEventListener("submit", async (event) => {
  event.preventDefault();
  const text = message.value.trim();
  if (!text) return showStatus("Write a birthday message first.", true);
  if (!currentUser) return showStatus("Please sign in to post your birthday wish.", true);
  submit.disabled = true;
  submit.textContent = "Posting…";
  showStatus("");
  const { error } = await supabase.from("yarnhub_celebration_wishes").insert({
    event_slug: EVENT,
    user_id: currentUser.id,
    message: text
  });
  if (error) {
    showStatus("Your wish could not be posted: " + error.message, true);
  } else {
    form.reset();
    $("#wish-count").textContent = "0 / 300";
    showStatus("Your birthday wish has been posted. Thank you! 🎉");
    await loadWishes();
  }
  submit.disabled = false;
  submit.textContent = "🎉 Post birthday wish";
});
$("#refresh-wishes").addEventListener("click", loadWishes);

async function init() {
  const { data, error } = await getYarnHubSession();
  if (!error) currentUser = data?.session?.user || null;
  if (!currentUser) {
    message.placeholder = "Sign in to send Emmanic a birthday wish…";
    submit.disabled = true;
    showStatus("Sign in to YarnHub to post a birthday wish.");
  }
  await Promise.all([loadOwner(), loadWishes()]);
}
init();
