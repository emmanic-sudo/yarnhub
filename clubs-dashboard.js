import { supabase, getYarnHubSession } from "./yarnhub-client.js";

const topicLink = document.getElementById("fresh-topic-winner");
const clubLink = document.getElementById("fresh-club-winner");
const text = (el, value) => { if (el) el.textContent = value; };

async function loadClubHighlights() {
  if (!topicLink || !clubLink) return;
  try {
    const { data: session, error: sessionError } = await getYarnHubSession();
    if (sessionError) throw sessionError;
    if (!session?.session?.user) {
      text(topicLink, "Sign in to view");
      text(clubLink, "Sign in to view");
      return;
    }

    const [daily, weekly] = await Promise.all([
      supabase.from("yarnhub_club_topic_daily_awards")
        .select("topic_id, creator_id, club_id, award_date")
        .order("award_date", { ascending: false }).limit(1).maybeSingle(),
      supabase.from("yarnhub_club_weekly_awards")
        .select("club_id, week_start")
        .order("week_start", { ascending: false }).limit(1).maybeSingle()
    ]);
    if (daily.error) throw daily.error;
    if (weekly.error) throw weekly.error;

    if (daily.data) {
      const [topic, creator] = await Promise.all([
        supabase.from("yarnhub_club_topics").select("title").eq("id", daily.data.topic_id).maybeSingle(),
        supabase.from("profiles").select("username,display_name").eq("id", daily.data.creator_id).maybeSingle()
      ]);
      if (topic.error) throw topic.error;
      if (creator.error) throw creator.error;
      const creatorName = creator.data?.display_name || creator.data?.username || "YarnHub member";
      text(topicLink, topic.data?.title ? topic.data.title + " · " + creatorName : creatorName);
    } else {
      text(topicLink, "Coming Soon");
    }

    if (weekly.data) {
      const { data, error } = await supabase.from("yarnhub_clubs").select("name").eq("id", weekly.data.club_id).maybeSingle();
      if (error) throw error;
      text(clubLink, data?.name || "View winner");
    } else {
      text(clubLink, "Coming Soon");
    }
  } catch (error) {
    console.error("Could not load Clubs dashboard highlights:", error);
    text(topicLink, "View Topic of the Day");
    text(clubLink, "View Club of the Week");
  }
}

loadClubHighlights();
