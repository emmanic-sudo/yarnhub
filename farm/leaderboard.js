import { supabase } from "../yarnhub-client.js?v=20261213-online-grace";
const $ = (selector) => document.querySelector(selector);
const fmt = value => new Intl.NumberFormat("en-NG").format(Number(value || 0));
const medals = ["🥇","🥈","🥉"];
let loading = false;

function makeStat(label, value) {
  const wrap = document.createElement("div");
  wrap.className = "farm-leader-stat";
  const strong = document.createElement("strong");
  strong.textContent = value;
  const small = document.createElement("span");
  small.textContent = label;
  wrap.append(strong, small);
  return wrap;
}

function renderFarm(farm, currentUserId) {
  const card = document.createElement("article");
  card.className = "farm-leader-card" + (farm.user_id === currentUserId ? " is-you" : "");
  const rank = document.createElement("div");
  rank.className = "farm-leader-rank";
  rank.textContent = medals[Number(farm.rank)-1] || "#" + farm.rank;
  const identity = document.createElement("div");
  identity.className = "farm-leader-identity";
  const name = document.createElement("strong");
  name.textContent = farm.display_name || farm.username || "YarnHub Farmer";
  const farmName = document.createElement("span");
  farmName.textContent = farm.farm_name || "Community Farm";
  const level = document.createElement("small");
  level.textContent = "Level " + fmt(farm.farm_level) + (farm.country ? " · " + farm.country : "");
  identity.append(name, farmName, level);
  if (farm.user_id === currentUserId) {
    const you = document.createElement("span");
    you.className = "farm-leader-you";
    you.textContent = "YOU";
    identity.append(you);
  }
  const stats = document.createElement("div");
  stats.className = "farm-leader-stats";
  stats.append(
    makeStat("Lifetime FP", fmt(farm.lifetime_fp)),
    makeStat("Available FP", fmt(farm.available_fp)),
    makeStat("Harvests", fmt(farm.harvest_count)),
    makeStat("Today's farm MOD points", fmt(farm.today_farm_sale_points))
  );
  const badges = document.createElement("div");
  badges.className = "farm-leader-badges";
  (Array.isArray(farm.badges) ? farm.badges : []).forEach(item => {
    const badge = document.createElement("span");
    badge.className = "farm-leader-badge";
    badge.textContent = item.icon + " " + item.title;
    badge.title = item.title;
    badges.append(badge);
  });
  if (badges.childElementCount) card.append(rank, identity, stats, badges);
  else card.append(rank, identity, stats);
  return card;
}

async function loadLeaderboard() {
  if (loading) return;
  loading = true;
  const button = $("#refresh-leaderboard");
  button.disabled = true;
  button.textContent = "Refreshing…";
  if (!$("#leaderboard-list").childElementCount) $("#leaderboard-status").textContent = "Getting the latest farm rankings…";
  try {
    const { data: { session }, error: sessionError } = await supabase.auth.getSession();
    if (sessionError) throw sessionError;
    if (!session) {
      location.replace("../index.html");
      return;
    }
    const { data, error } = await supabase.rpc("yarnhub_get_farm_leaderboard");
    if (error) throw error;
    const farms = Array.isArray(data) ? data : [];
    if (!farms.length) {
      $("#leaderboard-list").replaceChildren();
      $("#leaderboard-status").textContent = "No farms have entered the rankings yet. Create your farm and start harvesting!";
    } else {
      const fragment = document.createDocumentFragment();
      farms.forEach(farm => fragment.append(renderFarm(farm, session.user.id)));
      $("#leaderboard-list").replaceChildren(fragment);
      $("#leaderboard-status").textContent = farms.length + (farms.length === 1 ? " farm ranked so far." : " farms ranked so far.");
    }
    $("#leaderboard-updated").textContent = "Updated " + new Intl.DateTimeFormat("en-NG", {hour:"2-digit",minute:"2-digit"}).format(new Date());
  } catch (error) {
    console.error("Farm leaderboard:", error);
    $("#leaderboard-status").textContent = error.message || "We couldn't load the farm rankings. Please try again.";
  } finally {
    loading = false;
    button.disabled = false;
    button.textContent = "Refresh rankings";
  }
}
$("#refresh-leaderboard").addEventListener("click", loadLeaderboard);
loadLeaderboard();
setInterval(() => { if (!document.hidden) loadLeaderboard(); }, 60000);
