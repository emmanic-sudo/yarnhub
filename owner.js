import { supabase } from "./yarnhub-client.js?v=20261213-online-grace";

const $=s=>document.querySelector(s);
const {data:{session}}=await supabase.auth.getSession();
if(!session){window.location.replace("index.html");throw new Error("Sign in required");}
const {data:profile}=await supabase.from("profiles").select("username,display_name").eq("id",session.user.id).single();
const {data:isOwner,error:ownerError}=await supabase.rpc("yarnhub_is_platform_owner");
if(ownerError||isOwner!==true){
  document.querySelector(".owner-shell").innerHTML='<section class="owner-card owner-denied"><h1>Owner access required</h1><p>This control panel is restricted to YarnHub’s permanent Owner account.</p><a class="owner-primary owner-button-link" href="dashboard.html">Return to dashboard</a></section>';
  throw new Error("Owner access required");
}
const ownerSections=["overview","staff","automation","economy","football"];
const requestedSection=new URLSearchParams(location.search).get("section")||"overview";
const ownerSection=ownerSections.includes(requestedSection)?requestedSection:"overview";
document.body.dataset.ownerSection=ownerSection;
document.querySelectorAll("[data-owner-link]").forEach(link=>{
  if(link.dataset.ownerLink===ownerSection)link.setAttribute("aria-current","page");
  else link.removeAttribute("aria-current");
});
$("#owner-display-name").textContent=profile?.display_name||profile?.username||"YarnHub Owner";
$("#owner-userid").textContent="@"+(profile?.username||"");
$("#staff-management").hidden=false;
$("#staff-list-card").hidden=false;
$("#owner-autopost-card").hidden=false;
function message(text,isError=false){const el=$("#staff-status");el.textContent=text;el.classList.toggle("error",isError);}
function make(tag,cls,txt){const e=document.createElement(tag);if(cls)e.className=cls;if(txt!==undefined)e.textContent=txt;return e;}
async function loadStaff(){
  const box=$("#staff-list");box.replaceChildren(make("p","owner-muted","Loading staff…"));
  const {data,error}=await supabase.rpc("yarnhub_owner_list_staff");
  box.replaceChildren();
  if(error){box.append(make("p","owner-muted","Could not load staff: "+error.message));return;}
  $("#staff-total").textContent=(data?.length||0)+" staff";
  if(!data?.length){box.append(make("p","owner-muted","No Admins or Moderators have been appointed yet."));return;}
  data.forEach(person=>{
    const card=make("article","owner-staff-row");
    const details=make("div","owner-staff-details");
    const name=make("strong","",person.display_name||person.username);
    const userid=make("small","","@"+person.username);
    const role=make("span","owner-role "+person.role,person.role==="admin"?"ADMIN":"MODERATOR");
    details.append(name,userid);
    const actions=make("div","owner-staff-actions");actions.append(role);
    const remove=make("button","owner-remove","Remove");
    remove.type="button";remove.addEventListener("click",async()=>{
      if(!window.confirm("Remove "+person.username+" from the "+person.role+" role?"))return;
      remove.disabled=true;
      const {error:removeError}=await supabase.rpc("yarnhub_owner_remove_staff",{p_username:person.username});
      if(removeError){remove.disabled=false;window.alert("Could not remove staff: "+removeError.message);return;}
      await loadStaff();
    });
    actions.append(remove);card.append(details,actions);box.append(card);
  });
}
$("#staff-form").addEventListener("submit",async event=>{
  event.preventDefault();
  const username=$("#staff-userid").value.trim().toLowerCase();
  const role=$("#staff-role").value;
  const button=$("#appoint-staff");button.disabled=true;message("Checking member and saving staff role…");
  const {data,error}=await supabase.rpc("yarnhub_owner_assign_staff",{p_username:username,p_role:role});
  button.disabled=false;
  if(error){message(error.message,true);return;}
  message("@"+data.username+" has been appointed as "+data.role+".");
  $("#staff-userid").value="";
  await loadStaff();
});
$("#owner-logout").addEventListener("click",async()=>{
  const button=$("#owner-logout");button.disabled=true;
  try{
    const {error}=await supabase.functions.invoke("bonus-credit",{body:{action:"logout"}});
    if(error)throw error;
    const {error:signOutError}=await supabase.auth.signOut();
    if(signOutError)throw signOutError;
    window.location.replace("index.html");
  }catch(error){
    console.error("YarnHub logout:",error);button.disabled=false;
    window.alert("We could not reset your claim timers. Please check your connection and try again.");
  }
});
await loadStaff();

function autopostMessage(text,isError=false){
  const el=$("#autopost-status");el.textContent=text;el.classList.toggle("error",isError);
}
function renderAutopostHistory(rows){
  const box=$("#autopost-history");box.replaceChildren();
  if(!rows?.length){box.append(make("p","owner-muted","No automated posts recorded yet."));return;}
  rows.forEach(item=>{
    const row=make("article","owner-autopost-history-row");
    row.append(make("strong","",item.title),make("small","",item.category+" · "+item.post_type+" · "+new Date(item.created_at).toLocaleString()));
    box.append(row);
  });
}
async function loadAutopost(){
  const {data,error}=await supabase.rpc("yarnhub_owner_forum_autopost_status");
  if(error){autopostMessage("Could not load automation status: "+error.message,true);return;}
  $("#autopost-state").textContent=data.enabled?"ACTIVE":"PAUSED";
  $("#autopost-toggle").textContent=data.enabled?"Pause automation":"Resume automation";
  $("#autopost-forums").textContent=String(data.forum_count??0);
  $("#autopost-today").textContent=String(data.today_count??0);
  $("#autopost-last-run").textContent=data.last_run_at?new Date(data.last_run_at).toLocaleString():"Not yet run";
  renderAutopostHistory(data.recent_posts||[]);
}
$("#autopost-toggle").addEventListener("click",async()=>{
  const button=$("#autopost-toggle");button.disabled=true;
  const next=$("#autopost-state").textContent!=="ACTIVE";
  const {error}=await supabase.rpc("yarnhub_owner_set_forum_autopost_enabled",{p_enabled:next});
  button.disabled=false;
  if(error){autopostMessage(error.message,true);return;}
  autopostMessage(next?"Daily forum posting has been enabled.":"Daily forum posting is paused.");
  await loadAutopost();
});
$("#autopost-run").addEventListener("click",async()=>{
  const button=$("#autopost-run");button.disabled=true;autopostMessage("Checking today's forum posts…");
  const {data,error}=await supabase.rpc("yarnhub_owner_run_forum_autopost");
  button.disabled=false;
  if(error){autopostMessage(error.message,true);return;}
  autopostMessage(data.status==="paused"?"Automation is paused. Resume it before running.":data.created+" new posts published; "+data.skipped+" already completed or skipped.");
  await loadAutopost();
});
await loadAutopost();

/* Owner-only YarnHub Economy Control */
const economyCard=$("#owner-economy-card");
economyCard.hidden=false;
const fmtYC=n=>Number(n||0).toLocaleString("en-NG")+" YC";
const fmtGC=n=>Number(n||0).toLocaleString("en-NG")+" GC";
function economyStatus(text,isError=false){const el=$("#eco-settings-status");el.textContent=text;el.classList.toggle("error",isError);}
function renderEconomyLeaderboard(rows){
 const box=$("#eco-leaderboard");box.replaceChildren();
 if(!rows?.length){box.append(make("p","owner-muted","No funded member wallets yet."));return;}
 rows.forEach(person=>{
  const row=make("article","economy-member");
  const top=make("div","economy-member-top");
  const details=make("div");details.append(make("strong","",(Number(person.rank_number)===1?"🥇 ":Number(person.rank_number)===2?"🥈 ":Number(person.rank_number)===3?"🥉 ":"#"+person.rank_number+" ")+(person.display_name||person.username)),make("small","","@"+person.username));
  const balance=make("strong","",fmtYC(person.yc_balance));
  top.append(details,balance);row.append(top);
  if(person.wallet_frozen)row.append(make("small","economy-warning","YC wallet frozen"));
  box.append(row);
 });
}
function renderEconomyMembers(rows){
 const box=$("#eco-member-results");box.replaceChildren();
 if(!rows?.length){box.append(make("p","owner-muted","No matching YarnHub members found."));return;}
 rows.forEach(person=>{
  const row=make("article","economy-member");
  const top=make("div","economy-member-top");
  const details=make("div");
  details.append(make("strong","",person.display_name||person.username),make("small","","@"+person.username+(person.member_number?" · Member ID YH"+String(person.member_number).padStart(6,"0"):"")));
  const balance=make("strong","",fmtYC(person.yc_balance));
  top.append(details,balance);row.append(top);
  row.append(make("small","","Gold Coins: "+fmtGC(person.gc_balance)));
  if(person.wallet_frozen)row.append(make("small","economy-warning","FROZEN · "+(person.freeze_reason||"Reason recorded")));
  const actions=make("div","economy-actions");
  const toggle=make("button",person.wallet_frozen?"owner-primary":"owner-remove",person.wallet_frozen?"Unfreeze YC wallet":"Freeze YC wallet");
  toggle.type="button";
  toggle.addEventListener("click",async()=>{
   const reason=window.prompt((person.wallet_frozen?"Reason for unfreezing":"Reason for freezing")+" @"+person.username+"'s YC wallet:");
   if(reason===null)return;
   if(reason.trim().length<3){window.alert("Enter a reason of at least 3 characters.");return;}
   toggle.disabled=true;
   const {data,error}=await supabase.rpc("yarnhub_owner_set_wallet_freeze",{p_user_id:person.user_id,p_freeze:!person.wallet_frozen,p_reason:reason.trim()});
   toggle.disabled=false;
   if(error){window.alert("Wallet control failed: "+error.message);return;}
   await loadEconomyMembers();
   await loadEconomyOverview();
   await loadEconomyAudit();
   window.alert(data.wallet_frozen?"YC wallet frozen.":"YC wallet unfrozen.");
  });
  actions.append(toggle);row.append(actions);box.append(row);
 });
}
async function loadEconomyOverview(){
 const {data,error}=await supabase.rpc("yarnhub_owner_economy_overview");
 if(error){economyStatus("Could not load economy overview: "+error.message,true);return;}
 $("#eco-yc-circulation").textContent=fmtYC(data.yc_circulation);
 $("#eco-yc-earned").textContent=fmtYC(data.yc_earned_total);
 $("#eco-yc-spent").textContent=fmtYC(data.yc_spent_total);
 $("#eco-yc-fees").textContent=fmtYC(data.yc_fees_removed);
 $("#eco-yc-transfer-volume").textContent=fmtYC(data.yc_transfer_volume);
 $("#eco-gc-circulation").textContent=fmtGC(data.gc_circulation);
 $("#eco-gc-issued").textContent=fmtGC(data.gc_issued_total);
 $("#eco-frozen-count").textContent=Number(data.frozen_wallets||0).toLocaleString("en-NG");
 $("#eco-member-count").textContent=Number(data.member_count||0).toLocaleString("en-NG");
 $("#eco-updated-at").textContent="Economy settings last updated: "+(data.updated_at?new Date(data.updated_at).toLocaleString():"Not recorded");
 fillEconomySettings(data.settings||{});
}
function fillEconomySettings(s){
 $("#eco-yc-amount").value=s.yc_claim_amount??200;
 $("#eco-yc-interval").value=s.yc_claim_interval_minutes??30;
 $("#eco-gc-amount").value=s.gc_claim_amount??3;
 $("#eco-gc-interval").value=s.gc_claim_interval_minutes??30;
 $("#eco-transfer-min").value=s.transfer_min_yc??100;
 $("#eco-transfer-max").value=s.transfer_max_yc??100000;
 $("#eco-transfer-fee").value=s.transfer_sender_fee_percent??2;
 $("#eco-football-min").value=s.football_min_stake_yc??100;
 $("#eco-football-max").value=s.football_max_stake_yc??50000;
 $("#eco-football-margin").value=s.football_bookmaker_margin_percent??5;
 $("#eco-accumulator-max").value=s.football_max_accumulator_selections??30;
}
async function loadEconomyMembers(){
 const query=$("#eco-member-query").value.trim();
 const {data,error}=await supabase.rpc("yarnhub_owner_economy_find_members",{p_query:query,p_limit:20,p_offset:0});
 if(error){$("#eco-member-results").textContent="Member search failed: "+error.message;return;}
 renderEconomyMembers(data);
}
async function loadEconomyLeaderboard(){
 const {data,error}=await supabase.rpc("yarnhub_owner_economy_leaderboard");
 if(error){$("#eco-leaderboard").textContent="Leaderboard unavailable: "+error.message;return;}
 renderEconomyLeaderboard(data);
}
async function loadEconomyAudit(){
 const {data,error}=await supabase.rpc("yarnhub_owner_economy_audit",{p_limit:30});
 const box=$("#eco-audit");box.replaceChildren();
 if(error){box.append(make("p","owner-muted","Audit history unavailable: "+error.message));return;}
 if(!data?.length){box.append(make("p","owner-muted","No economy administration actions recorded yet."));return;}
 data.forEach(item=>{
  const row=make("article","economy-audit-row");
  row.append(make("strong","",String(item.action||"").replaceAll("_"," ").toUpperCase()));
  row.append(make("small","",(item.username?"Member @"+item.username+" · ":"")+(item.reason||"No reason provided")+" · "+new Date(item.created_at).toLocaleString()));
  box.append(row);
 });
}
$("#eco-member-search").addEventListener("click",loadEconomyMembers);
$("#eco-member-query").addEventListener("keydown",event=>{if(event.key==="Enter"){event.preventDefault();loadEconomyMembers();}});
$("#eco-settings-form").addEventListener("submit",async event=>{
 event.preventDefault();
 const button=$("#eco-save-settings");button.disabled=true;economyStatus("Saving future economy settings…");
 const args={
  p_yc_claim_amount:Number($("#eco-yc-amount").value),
  p_yc_claim_interval_minutes:Number($("#eco-yc-interval").value),
  p_gc_claim_amount:Number($("#eco-gc-amount").value),
  p_gc_claim_interval_minutes:Number($("#eco-gc-interval").value),
  p_transfer_min_yc:Number($("#eco-transfer-min").value),
  p_transfer_max_yc:Number($("#eco-transfer-max").value),
  p_transfer_sender_fee_percent:Number($("#eco-transfer-fee").value),
  p_football_min_stake_yc:Number($("#eco-football-min").value),
  p_football_max_stake_yc:Number($("#eco-football-max").value),
  p_football_bookmaker_margin_percent:Number($("#eco-football-margin").value),
  p_football_max_accumulator_selections:Number($("#eco-accumulator-max").value)
 };
 try{
  const {data,error}=await supabase.rpc("yarnhub_owner_economy_update_settings",args);
  if(error)throw error;
  economyStatus("Saved. These settings apply to future claims and new transfers/bets.");
  fillEconomySettings(data.settings||{});
  await loadEconomyOverview();await loadEconomyAudit();
 }catch(error){economyStatus(error.message||"Settings could not be saved.",true);}
 finally{button.disabled=false;}
});
$("#eco-reset-settings").addEventListener("click",async()=>{
 $("#eco-reset-settings").disabled=true;await loadEconomyOverview();$("#eco-reset-settings").disabled=false;economyStatus("Reloaded the saved economy settings.");
});
await Promise.all([loadEconomyOverview(),loadEconomyMembers(),loadEconomyLeaderboard(),loadEconomyAudit()]);


/* Private Football Arena fixture management — Phase 5 */
const footballCard=$("#owner-football-card");
footballCard.hidden=false;
function footballMessage(text,isError=false){
 const el=$("#football-status");el.textContent=text;el.classList.toggle("error",isError);
}
function renderFootballFixtures(rows){
 const box=$("#football-fixtures");box.replaceChildren();
 if(!rows?.length){box.append(make("p","owner-muted","No fixtures stored yet. Sync the provider or add a manual test fixture."));return;}
 rows.forEach(f=>{
  const row=make("article","economy-member");
  const top=make("div","economy-member-top");
  const teams=make("div");
  teams.append(make("strong","",f.home_team_name+" vs "+f.away_team_name));
  teams.append(make("small","",(f.competition_name||"Football")+" · "+new Date(f.starts_at).toLocaleString()));
  const state=make("strong","",f.is_live?"LIVE":(f.home_score!==null&&f.away_score!==null?f.home_score+" - "+f.away_score:f.match_status||"Scheduled"));
  top.append(teams,state);row.append(top);
  const flags=[f.is_manual?"Manual":"Provider: "+f.provider_key,f.is_approved?"Approved":"Pending approval",f.is_suspended?"Suspended":"Open",f.provider_has_odds?"Provider reports odds":"No provider odds flag"];
  row.append(make("small","",flags.join(" · ")));
  const actions=make("div","economy-actions");
  const approve=make("button",f.is_approved?"owner-remove":"owner-primary",f.is_approved?"Revoke approval":"Approve fixture");
  approve.type="button";
  approve.addEventListener("click",()=>changeFootballFixture(f,!f.is_approved,f.is_suspended));
  const suspend=make("button",f.is_suspended?"owner-primary":"owner-remove",f.is_suspended?"Reopen fixture":"Suspend fixture");
  suspend.type="button";
  suspend.addEventListener("click",()=>changeFootballFixture(f,f.is_approved,!f.is_suspended));
  actions.append(approve,suspend);row.append(actions);box.append(row);
 });
}
async function loadFootballStatus(){
 const {data,error}=await supabase.rpc("yarnhub_owner_football_status");
 if(error){footballMessage("Could not load Football Arena status: "+error.message,true);return;}
 const provider=data.provider||{};
 $("#football-provider-state").textContent=provider.last_sync_status==="success"?"Connected":provider.last_sync_status==="not_configured"?"Not configured":String(provider.last_sync_status||"Unknown").replaceAll("_"," ");
 $("#football-fixture-count").textContent=Number(data.fixture_count||0).toLocaleString("en-NG");
 $("#football-pending-count").textContent=Number(data.pending_count||0).toLocaleString("en-NG");
 $("#football-approved-count").textContent=Number(data.approved_count||0).toLocaleString("en-NG");
 $("#football-provider-message").textContent=(provider.last_sync_message||"No provider sync recorded yet.")+(provider.last_sync_at?" · Last sync: "+new Date(provider.last_sync_at).toLocaleString():"");
}
async function loadFootballFixtures(){
 const {data,error}=await supabase.rpc("yarnhub_owner_football_fixtures",{p_limit:150});
 if(error){$("#football-fixtures").textContent="Could not load fixtures: "+error.message;return;}
 renderFootballFixtures(data||[]);
}

async function loadFootballLiveCentre(){
 const box=$("#football-live-match-centre");
 const {data,error}=await supabase.rpc("yarnhub_owner_football_live_centre",{p_limit:30});
 if(error){box.textContent="Live Match Centre unavailable: "+error.message;return;}
 box.replaceChildren();
 const matches=data?.matches||[];
 if(!matches.length){box.append(make("p","owner-muted","No approved live matches are currently available. Sync the provider to check live fixtures."));return;}
 matches.forEach(match=>{
  const card=make("article","economy-member");
  const top=make("div","economy-member-top");
  const left=make("div");
  left.append(make("strong","",match.home_team+" vs "+match.away_team));
  left.append(make("small","",match.competition+" · "+String(match.match_status||"LIVE").replaceAll("_"," ").toUpperCase()));
  top.append(left,make("strong","",String(match.home_score??0)+" - "+String(match.away_score??0)));
  card.append(top);
  card.append(make("small","", "Last provider update: "+(match.last_update?new Date(match.last_update).toLocaleTimeString():"not recorded")));
  const events=match.events||[];
  if(events.length){
   events.forEach(event=>{
    const minute=event.minute===null?"":String(event.minute)+(event.extra_minute?"+"+event.extra_minute:"")+"′ ";
    const details=[event.type,event.player,event.team,event.detail].filter(Boolean).join(" · ");
    card.append(make("small","",minute+details));
   });
  }else card.append(make("small","","No match events supplied yet."));
  box.append(card);
 });
}
$("#football-provider-mapping-form").addEventListener("submit",async event=>{
 event.preventDefault();const button=$("#football-provider-mapping-save");button.disabled=true;
 try{
  let aliases;try{aliases=JSON.parse($("#football-provider-selection-aliases").value);}catch{throw new Error("Selection aliases must be valid JSON.");}
  if(!aliases||Array.isArray(aliases)||typeof aliases!=="object")throw new Error("Selection aliases must be a JSON object.");
  const reason=window.prompt("Reason for saving this Sportmonks market mapping:");
  if(reason===null)return;if(reason.trim().length<3)throw new Error("Enter a reason of at least 3 characters.");
  const {error}=await supabase.rpc("yarnhub_owner_football_set_market_mapping",{
   p_external_market_id:Number($("#football-provider-market-id").value),
   p_market_code:$("#football-provider-market-code").value,
   p_selection_aliases:aliases,
   p_approved:$("#football-provider-mapping-status").value==="approved",
   p_reason:reason.trim()
  });
  if(error)throw error;
  footballControlMessage("Provider market mapping saved. Only explicitly approved aliases will be marked mapped.");
  await loadFootballProviderFeed();
 }catch(error){footballControlMessage(error.message||"Could not save provider mapping.",true);}
 finally{button.disabled=false;}
});
const selectedProviderOdds=new Set();
function updateProviderImportButton(){
 const button=$("#football-import-provider-market");
 button.disabled=selectedProviderOdds.size<2;
 button.textContent="Import selected odds as draft test market ("+selectedProviderOdds.size+")";
}
$("#football-import-provider-market").addEventListener("click",async()=>{
 if(selectedProviderOdds.size<2)return;
 const reason=window.prompt("Reason for importing these approved provider odds into a private draft test market:");
 if(reason===null)return;if(reason.trim().length<3){footballControlMessage("Enter a reason of at least 3 characters.",true);return;}
 const button=$("#football-import-provider-market");button.disabled=true;
 try{
  const {data,error}=await supabase.rpc("yarnhub_owner_football_import_provider_market",{p_feed_ids:Array.from(selectedProviderOdds),p_reason:reason.trim()});
  if(error)throw error;
  selectedProviderOdds.clear();
  footballControlMessage("Provider odds imported into a private DRAFT test market. Review selections and open it manually when ready.");
  await Promise.all([loadFootballProviderFeed(),loadFootballMarkets()]);
 }catch(error){footballControlMessage(error.message||"Could not import provider odds.",true);}
 finally{updateProviderImportButton();}
});
async function loadFootballProviderFeed(){
 const {data,error}=await supabase.rpc("yarnhub_owner_football_provider_feed",{p_limit:60});
 if(error){$("#football-provider-quotes").textContent="Provider feed unavailable: "+error.message;$("#football-provider-events").textContent="Provider events unavailable.";return;}
 const summary=data?.summary||{};
 $("#football-prematch-quotes").textContent=Number(summary.prematch_quotes||0).toLocaleString("en-NG");
 $("#football-inplay-quotes").textContent=Number(summary.inplay_quotes||0).toLocaleString("en-NG");
 $("#football-event-count").textContent=Number(summary.events||0).toLocaleString("en-NG");
 const quoteBox=$("#football-provider-quotes");quoteBox.replaceChildren();
 if(!data?.quotes?.length) quoteBox.append(make("p","owner-muted","No provider odds have been staged yet. Sync fixtures to check available feeds."));
 (data?.quotes||[]).forEach(q=>{
  const row=make("article","economy-member");
  const selectable=q.feed_type==="pre_match"&&q.mapping_status==="approved"&&q.mapped_selection_key&&!q.is_suspended&&!q.is_stopped;
  if(selectable){
   const pick=document.createElement("input");pick.type="checkbox";pick.checked=selectedProviderOdds.has(Number(q.feed_id));pick.setAttribute("aria-label","Select provider odds row "+q.feed_id);
   pick.addEventListener("change",()=>{if(pick.checked)selectedProviderOdds.add(Number(q.feed_id));else selectedProviderOdds.delete(Number(q.feed_id));updateProviderImportButton();});
   row.append(pick);
  }
  row.append(make("strong","",q.home_team_name+" vs "+q.away_team_name));
  row.append(make("small","",(q.feed_type==="inplay"?"IN-PLAY":"PRE-MATCH")+" · "+(q.market_name||("Provider market "+q.external_market_id))+" · "+q.selection_label+" · "+q.decimal_odds));
  row.append(make("small","",(q.bookmaker_name||"Bookmaker not identified")+" · "+(q.is_suspended||q.is_stopped?"Suspended/stopped":"Provider reports active")+" · Mapping: "+q.mapping_status+(q.yarnhub_market_code?" · "+q.yarnhub_market_code:"")+(q.mapped_selection_key?" / "+q.mapped_selection_key:"")+(q.mapping_status==="approved"&&!q.mapped_selection_key?" · selection alias missing":"")+" · "+new Date(q.received_at).toLocaleString()));
  quoteBox.append(row);
 });
 updateProviderImportButton();
 const eventBox=$("#football-provider-events");eventBox.replaceChildren();
 if(!data?.events?.length) eventBox.append(make("p","owner-muted","No provider match events stored yet."));
 (data?.events||[]).forEach(e=>{
  const row=make("article","economy-member");
  const minute=e.minute===null?"":String(e.minute)+(e.extra_minute?"+"+e.extra_minute:"")+"′ · ";
  row.append(make("strong","",e.home_team_name+" vs "+e.away_team_name));
  row.append(make("small","",minute+e.event_type+" · "+(e.team_name||"Team unknown")+(e.player_name?" · "+e.player_name:"")));
  if(e.detail)row.append(make("small","",e.detail));
  eventBox.append(row);
 });
 const catalogueBox=$("#football-provider-market-catalogue");catalogueBox.replaceChildren();
 const mappingSelect=$("#football-provider-market-code");mappingSelect.replaceChildren();
 (footballMarketCatalog||[]).forEach(m=>{const option=document.createElement("option");option.value=m.market_code;option.textContent=m.market_name;mappingSelect.append(option);});
 if(!data?.market_catalogue?.length) catalogueBox.append(make("p","owner-muted","No provider market catalogue discovered yet. Run provider sync."));
 (data?.market_catalogue||[]).forEach(m=>{
  const item=make("article","economy-member");
  item.append(make("strong","",m.market_name+" · ID "+m.external_market_id));
  item.append(make("small","",m.developer_name||"No developer name · "+m.mapping_status));
  item.append(make("small","",m.mapping_status+" · "+(m.yarnhub_market_code||"Not mapped")));
  if(m.selection_aliases)item.append(make("small","",JSON.stringify(m.selection_aliases)));
  const button=make("button","owner-remove","Load mapping");
  button.type="button";button.addEventListener("click",()=>{
   $("#football-provider-market-id").value=m.external_market_id;
   if(m.yarnhub_market_code)mappingSelect.value=m.yarnhub_market_code;
   $("#football-provider-selection-aliases").value=m.selection_aliases?JSON.stringify(m.selection_aliases,null,2):"";
   $("#football-provider-mapping-status").value=m.mapping_status==="approved"?"approved":"candidate";
  });
  item.append(button);catalogueBox.append(item);
 });
}
async function changeFootballFixture(f,approved,suspended){
 const reason=window.prompt("Reason for "+(approved?"approval":suspended?"suspension":"fixture control")+" of "+f.home_team_name+" vs "+f.away_team_name+":");
 if(reason===null)return;
 if(reason.trim().length<3){window.alert("Enter a reason of at least 3 characters.");return;}
 const {error}=await supabase.rpc("yarnhub_owner_football_set_fixture",{p_fixture_id:f.id,p_approved:approved,p_suspended:suspended,p_reason:reason.trim()});
 if(error){footballMessage(error.message,true);return;}
 footballMessage("Fixture controls saved and recorded in the Owner audit.");
 await Promise.all([loadFootballStatus(),loadFootballFixtures(),loadFootballProviderFeed(),loadFootballLiveCentre()]);
}
$("#football-sync").addEventListener("click",async()=>{
 const button=$("#football-sync");button.disabled=true;footballMessage("Requesting today’s fixtures from Sportmonks…");
 try{
  const {data,error}=await supabase.functions.invoke("yarnhub-football-provider",{body:{action:"sync_today"}});
  if(error)throw error;
  if(data?.error)throw new Error(data.error);
  footballMessage("Provider sync complete. "+Number(data.imported||0)+" fixtures imported; "+Number(data.event_records_upserted||0)+" match events stored; "+Number(data.prematch_quotes_staged||0)+" pre-match and "+Number(data.inplay_quotes_staged||0)+" in-play quotes staged; "+Number(data.provider_markets_discovered||0)+" provider markets discovered.");
  await Promise.all([loadFootballStatus(),loadFootballFixtures(),loadFootballProviderFeed(),loadFootballLiveCentre()]);
 }catch(error){
  let detail=error.message||"Provider sync failed.";
  try{
   const response=error.context;
   if(response instanceof Response){
    const payload=await response.clone().json();
    if(payload?.error)detail=payload.error+(payload.stage?" · Stage: "+payload.stage:"")+(payload.http_status?" · HTTP "+payload.http_status:"");
   }
  }catch{}
  footballMessage(detail,true);
  await Promise.all([loadFootballStatus(),loadFootballLiveCentre()]);
 }
 finally{button.disabled=false;}
});
$("#football-refresh").addEventListener("click",async()=>{
 const button=$("#football-refresh");button.disabled=true;
 await loadFootballMarketCatalog();await Promise.all([loadFootballStatus(),loadFootballFixtures(),loadFootballProviderFeed(),loadFootballLiveCentre()]);button.disabled=false;
});
$("#football-manual-form").addEventListener("submit",async event=>{
 event.preventDefault();
 const button=$("#football-manual-add");button.disabled=true;footballMessage("Adding private test fixture…");
 const kickoff=new Date($("#football-manual-start").value);
 if(Number.isNaN(kickoff.getTime())){footballMessage("Enter a valid kickoff date and time.",true);button.disabled=false;return;}
 const {data,error}=await supabase.rpc("yarnhub_owner_football_add_manual_fixture",{
  p_competition_name:$("#football-manual-competition").value.trim(),
  p_home_team_name:$("#football-manual-home").value.trim(),
  p_away_team_name:$("#football-manual-away").value.trim(),
  p_starts_at:kickoff.toISOString(),
  p_country_name:$("#football-manual-country").value.trim()||null
 });
 button.disabled=false;
 if(error){footballMessage(error.message,true);return;}
 $("#football-manual-form").reset();
 footballMessage("Manual fixture added as pending approval.");
 await Promise.all([loadFootballStatus(),loadFootballFixtures(),loadFootballProviderFeed()]);
});
await loadFootballMarketCatalog();await Promise.all([loadFootballStatus(),loadFootballFixtures(),loadFootballProviderFeed()]);

/* Football Arena Phase 6B — private test wallets and manual test markets */
function footballControlMessage(message,isError=false){footballMessage(message,isError);}
let footballTestWallets=[];
let footballMarketCatalog=[];
let footballApprovedFixtures=[];
function renderFootballTestWallets(rows){
 footballTestWallets=rows||[];
 const select=$("#football-test-wallet-select");select.replaceChildren();
 const placeholder=document.createElement("option");placeholder.value="";placeholder.textContent="Select test wallet";select.append(placeholder);
 const box=$("#football-test-wallet-list");box.replaceChildren();
 if(!rows?.length){box.append(make("p","owner-muted","No test wallets yet. Create one above."));return;}
 rows.forEach(w=>{
  const option=document.createElement("option");option.value=w.id;option.textContent=w.wallet_name+" — "+fmtYC(w.balance_yc);select.append(option);
  const item=make("article","economy-member");item.append(make("strong","",w.wallet_name),make("small","",fmtYC(w.balance_yc)+" · "+(w.is_active?"Active":"Inactive")+" · Test-only wallet"));box.append(item);
 });
}
async function loadFootballTestWallets(){
 const {data,error}=await supabase.rpc("yarnhub_owner_football_test_wallets");
 if(error){$("#football-test-wallet-list").textContent="Could not load test wallets: "+error.message;return;}
 renderFootballTestWallets(data||[]);
}
$("#football-test-wallet-create").addEventListener("submit",async event=>{
 event.preventDefault();const button=$("#football-test-wallet-add");button.disabled=true;
 try{
  const {error}=await supabase.rpc("yarnhub_owner_football_test_wallet_create",{p_wallet_name:$("#football-test-wallet-name").value.trim()});
  if(error)throw error;$("#football-test-wallet-create").reset();footballControlMessage("Empty isolated test wallet created.");await loadFootballTestWallets();
 }catch(error){footballControlMessage(error.message||"Could not create test wallet.",true);}
 finally{button.disabled=false;}
});
$("#football-test-wallet-fund").addEventListener("click",async()=>{
 const walletId=$("#football-test-wallet-select").value;const amount=Number($("#football-test-wallet-amount").value);
 if(!walletId){footballControlMessage("Select a test wallet first.",true);return;}
 if(!Number.isSafeInteger(amount)||amount<100||amount>1000000000){footballControlMessage("Enter a funding amount from 100 to 1,000,000,000 YC.",true);return;}
 const reason=window.prompt("Reason for funding this private test wallet:");
 if(reason===null)return;if(reason.trim().length<3){footballControlMessage("Enter a reason of at least 3 characters.",true);return;}
 const button=$("#football-test-wallet-fund");button.disabled=true;
 try{
  const {data,error}=await supabase.rpc("yarnhub_owner_football_test_wallet_fund",{p_wallet_id:walletId,p_amount_yc:amount,p_reason:reason.trim()});
  if(error)throw error;footballControlMessage("Test wallet funded. New test balance: "+fmtYC(data.balance_yc));await loadFootballTestWallets();
 }catch(error){footballControlMessage(error.message||"Test wallet funding failed.",true);}
 finally{button.disabled=false;}
});
function renderFootballCatalog(rows){
 footballMarketCatalog=rows||[];const box=$("#football-market-catalog");box.replaceChildren();const select=$("#football-market-code");select.replaceChildren();
 if(!rows?.length){box.append(make("p","owner-muted","No market types available."));return;}
 rows.forEach(m=>{
  const option=document.createElement("option");option.value=m.market_code;option.textContent=m.market_name+(m.enabled?" (enabled)":" (disabled)");select.append(option);
  const item=make("article","economy-member");const top=make("div","economy-member-top");
  top.append(make("strong","",m.market_name),make("small","",m.enabled?"Enabled for private setup":"Disabled"));
  const button=make("button",m.enabled?"owner-remove":"owner-primary",m.enabled?"Disable type":"Enable for testing");button.type="button";
  button.addEventListener("click",async()=>{
   const reason=window.prompt("Reason for "+(m.enabled?"disabling":"enabling")+" "+m.market_name+":");if(reason===null)return;
   if(reason.trim().length<3){footballControlMessage("Enter a reason of at least 3 characters.",true);return;}
   button.disabled=true;
   const {error}=await supabase.rpc("yarnhub_owner_football_market_catalog_set",{p_market_code:m.market_code,p_enabled:!m.enabled,p_reason:reason.trim()});
   button.disabled=false;if(error){footballControlMessage(error.message,true);return;}
   footballControlMessage("Market type setting updated.");await loadFootballMarketCatalog();
  });
  item.append(top,button);box.append(item);
 });
}
async function loadFootballMarketCatalog(){
 const {data,error}=await supabase.rpc("yarnhub_owner_football_market_catalog");
 if(error){$("#football-market-catalog").textContent="Could not load market types: "+error.message;return;}
 renderFootballCatalog(data||[]);
}
async function refreshApprovedFixtureOptions(){
 const {data,error}=await supabase.rpc("yarnhub_owner_football_fixtures",{p_limit:150});
 if(error){footballControlMessage("Could not load fixture choices: "+error.message,true);return;}
 footballApprovedFixtures=(data||[]).filter(f=>f.is_approved&&!f.is_suspended&&!f.is_live&&new Date(f.starts_at).getTime()>Date.now()&&["scheduled","not_started"].includes(f.match_status));
 const select=$("#football-market-fixture");select.replaceChildren();const placeholder=document.createElement("option");placeholder.value="";placeholder.textContent="Select approved fixture";select.append(placeholder);
 footballApprovedFixtures.forEach(f=>{const option=document.createElement("option");option.value=f.id;option.textContent=f.home_team_name+" vs "+f.away_team_name+" · "+new Date(f.starts_at).toLocaleString();select.append(option);});
}
$("#football-test-market-form").addEventListener("submit",async event=>{
 event.preventDefault();const button=$("#football-market-create");button.disabled=true;
 try{
  const selections=$("#football-market-selections").value.split(/\r?\n/).map(line=>line.trim()).filter(Boolean).map((line,index)=>{
   const comma=line.lastIndexOf(",");if(comma<1)throw new Error("Each line must be Selection label, decimal odds.");
   const label=line.slice(0,comma).trim();const odds=Number(line.slice(comma+1).trim());
   if(!label||!Number.isFinite(odds)||odds<=1||odds>10000)throw new Error("Each selection needs a label and decimal odds above 1.");
   return {selection_key:"sel_"+(index+1),selection_label:label,decimal_odds:odds};
  });
  const reason=window.prompt("Reason for creating this private test market:");
  if(reason===null)return;if(reason.trim().length<3)throw new Error("Enter a reason of at least 3 characters.");
  const {error}=await supabase.rpc("yarnhub_owner_football_market_create",{p_fixture_id:$("#football-market-fixture").value,p_market_code:$("#football-market-code").value,p_market_label:$("#football-market-label").value.trim(),p_selections:selections,p_reason:reason.trim()});
  if(error)throw error;$("#football-test-market-form").reset();footballControlMessage("Draft test market created with adjusted odds.");await loadFootballMarkets();
 }catch(error){footballControlMessage(error.message||"Could not create test market.",true);}
 finally{button.disabled=false;}
});
function renderFootballMarkets(rows){
 const box=$("#football-test-markets");box.replaceChildren();
 if(!rows?.length){box.append(make("p","owner-muted","No private test markets created yet."));return;}
 rows.forEach(m=>{
  const item=make("article","economy-member");item.append(make("strong","",m.fixture_label+" · "+m.market_label),make("small","",m.status.toUpperCase()+" · "+(m.odds_source==="provider"?"Sportmonks provider odds":"Manual test odds (not provider verified)")));
  (m.selections||[]).forEach(s=>item.append(make("small","",s.selection_label+": "+Number(s.provider_decimal_odds).toFixed(2)+" → offered "+Number(s.offered_decimal_odds).toFixed(2)+(s.is_active===false?" · unavailable":""))));
  const actions=make("div","economy-actions");
  if(m.odds_source==="provider"){
   const refresh=make("button","owner-remove","Refresh provider odds");refresh.type="button";
   refresh.addEventListener("click",async()=>{
    const reason=window.prompt("Reason for refreshing this provider market. It will remain suspended until you review and reopen it:");
    if(reason===null)return;if(reason.trim().length<3){footballControlMessage("Enter a reason of at least 3 characters.",true);return;}
    refresh.disabled=true;
    const {data,error}=await supabase.rpc("yarnhub_owner_football_refresh_provider_market",{p_market_id:m.id,p_reason:reason.trim()});
    refresh.disabled=false;if(error){footballControlMessage(error.message,true);return;}
    footballControlMessage((data.message||"Provider odds refreshed.")+" Updated: "+data.updated_selections+" · Missing: "+data.missing_selections);
    await loadFootballMarkets();await loadFootballBetSelectionChoices();
   });actions.append(refresh);
   if(m.status==="open"){
    const liveRefresh=make("button","owner-remove","Refresh in-play prices");liveRefresh.type="button";
   liveRefresh.addEventListener("click",async()=>{
    const reason=window.prompt("Reason for refreshing this live market from fresh in-play provider odds:");
    if(reason===null)return;if(reason.trim().length<3){footballControlMessage("Enter a reason of at least 3 characters.",true);return;}
    liveRefresh.disabled=true;
    const {data,error}=await supabase.rpc("yarnhub_owner_football_refresh_live_market",{p_market_id:m.id,p_reason:reason.trim()});
    liveRefresh.disabled=false;if(error){footballControlMessage(error.message,true);return;}
    footballControlMessage("In-play refresh complete. Updated: "+data.updated_selections+" · Missing/disabled: "+data.missing_selections+". Review the market before allowing new test bets.");
    await loadFootballMarkets();await loadFootballBetSelectionChoices();
   });actions.append(liveRefresh);
   const ingest=make("button","owner-remove","Ingest fresh Cash Out odds");ingest.type="button";
    ingest.addEventListener("click",async()=>{
     const reason=window.prompt("Reason for ingesting the latest provider prices for private Cash Out testing:");
     if(reason===null)return;if(reason.trim().length<3){footballControlMessage("Enter a reason of at least 3 characters.",true);return;}
     ingest.disabled=true;
     const {data,error}=await supabase.rpc("yarnhub_owner_football_test_cashout_ingest_staged_odds",{p_market_id:m.id,p_reason:reason.trim()});
     ingest.disabled=false;if(error){footballControlMessage(error.message,true);return;}
     footballControlMessage(data.success?"Fresh "+data.quotes_ingested+" provider odds snapshots ingested for "+data.feed_type+" Cash Out testing.":"Cash Out odds unavailable: "+(data.reason||"No fresh feed."));
    });actions.append(ingest);
   }
  }
  ["open","suspended","closed","draft"].forEach(status=>{
   if(status===m.status)return;const button=make("button",status==="open"?"owner-primary":"owner-remove",status==="open"?"Open for private tests":status==="suspended"?"Suspend":"Set "+status);button.type="button";
   button.addEventListener("click",async()=>{
    const reason=window.prompt("Reason for changing market to "+status+":");if(reason===null)return;
    if(reason.trim().length<3){footballControlMessage("Enter a reason of at least 3 characters.",true);return;}
    button.disabled=true;const {error}=await supabase.rpc("yarnhub_owner_football_market_control",{p_market_id:m.id,p_status:status,p_reason:reason.trim()});button.disabled=false;
    if(error){footballControlMessage(error.message,true);return;}footballControlMessage("Market updated: "+status+".");await loadFootballMarkets();
   });actions.append(button);
  });
  item.append(actions);box.append(item);
 });
}
async function loadFootballMarkets(){
 const {data,error}=await supabase.rpc("yarnhub_owner_football_markets",{p_limit:150});
 if(error){$("#football-test-markets").textContent="Could not load test markets: "+error.message;return;}
 renderFootballMarkets(data||[]);
}

// Private test bet slip — all calls are Owner-gated server RPCs.
let footballCurrentQuote=null;
function renderFootballBetSelections(rows){
 const box=$("#football-bet-selection-list");box.replaceChildren();
 const choices=(rows||[]).filter(m=>m.status==="open").flatMap(m=>(m.selections||[]).filter(s=>s.is_active!==false&&Number(s.offered_decimal_odds)>1).map(s=>({market:m,selection:s})));
 if(!choices.length){box.append(make("p","owner-muted","No open test market selections yet. Open a draft market above first."));return;}
 choices.forEach(({market,selection})=>{
  const row=make("label","economy-member");row.style.display="flex";row.style.alignItems="center";row.style.gap="10px";
  const input=document.createElement("input");input.type="checkbox";input.value=selection.id||selection.selection_id;input.dataset.fixture=market.fixture_id||"";input.dataset.market=market.id;
  input.style.minWidth="20px";input.addEventListener("change",()=>{footballCurrentQuote=null;$("#football-bet-place").disabled=true;$("#football-bet-quote-result").textContent="Slip changed. Preview again before placing.";});
  const details=make("span","");details.append(make("strong","",market.fixture_label+" · "+market.market_label),make("small","",selection.selection_label+" · "+Number(selection.offered_decimal_odds).toFixed(4)+" odds"));
  row.append(input,details);box.append(row);
 });
}
async function loadFootballBetSelectionChoices(){
 const {data,error}=await supabase.rpc("yarnhub_owner_football_markets",{p_limit:150});
 if(error){$("#football-bet-selection-list").textContent="Could not load selections: "+error.message;return;}
 renderFootballBetSelections(data||[]);
}
function syncBetWalletOptions(){
 const source=$("#football-test-wallet-select"),target=$("#football-bet-wallet"),selected=target.value;
 target.replaceChildren();const placeholder=document.createElement("option");placeholder.value="";placeholder.textContent="Select test wallet";target.append(placeholder);
 [...source.options].slice(1).forEach(o=>{const copy=o.cloneNode(true);target.append(copy);});
 if(selected)target.value=selected;
}
async function loadFootballTestBetHistory(){
 const walletId=$("#football-bet-wallet").value||null;
 const {data,error}=await supabase.rpc("yarnhub_owner_football_test_bets",{p_wallet_id:walletId,p_limit:40});
 const box=$("#football-test-bet-history");box.replaceChildren();
 if(error){box.append(make("p","owner-muted","Could not load test bet history: "+error.message));return;}
 if(!data?.length){box.append(make("p","owner-muted","No private test bets placed yet."));return;}
 data.forEach(b=>{
  const row=make("article","economy-member");row.append(make("strong","",b.bet_reference+" · "+b.status.toUpperCase()),make("small","",b.bet_type.replace("_"," ")+" · Stake "+fmtYC(b.stake_yc)+" · Odds "+Number(b.total_odds).toFixed(4)+" · Potential return "+fmtYC(b.potential_return_yc)));
  (b.legs||[]).forEach(l=>row.append(make("small","",l.fixture+" · "+l.market+" · "+l.selection+" @ "+Number(l.odds).toFixed(4))));
  box.append(row);
 });
}
$("#football-bet-wallet").addEventListener("change",()=>{footballCurrentQuote=null;$("#football-bet-place").disabled=true;loadFootballTestBetHistory();});
function invalidateFootballBetQuote(){footballCurrentQuote=null;$("#football-bet-place").disabled=true;$("#football-bet-quote-result").textContent="Slip details changed. Preview again before placing.";}
$("#football-bet-type").addEventListener("change",invalidateFootballBetQuote);
$("#football-bet-stake").addEventListener("input",invalidateFootballBetQuote);
$("#football-bet-quote").addEventListener("click",async()=>{
 const button=$("#football-bet-quote");button.disabled=true;$("#football-bet-place").disabled=true;footballCurrentQuote=null;
 try{
  const walletId=$("#football-bet-wallet").value;
  const ids=[...$("#football-bet-selection-list").querySelectorAll('input[type="checkbox"]:checked')].map(x=>x.value);
  if(!walletId)throw new Error("Select a test wallet first.");
  if(!ids.length)throw new Error("Select at least one outcome.");
  const stake=Number($("#football-bet-stake").value);
  const {data,error}=await supabase.rpc("yarnhub_owner_football_test_bet_quote",{p_wallet_id:walletId,p_bet_type:$("#football-bet-type").value,p_stake_yc:stake,p_selection_ids:ids});
  if(error)throw error;
  footballCurrentQuote={walletId,betType:$("#football-bet-type").value,stake,ids,quote:data};
  const q=data;
  $("#football-bet-quote-result").textContent="Slip valid · "+q.selection_count+" selections · Total odds "+Number(q.total_odds).toFixed(4)+" · Potential return "+fmtYC(q.potential_return_yc)+" · Profit "+fmtYC(q.potential_profit_yc)+" · Wallet balance "+fmtYC(q.wallet_balance_yc)+(q.sufficient_balance?"":" · INSUFFICIENT BALANCE");
  $("#football-bet-place").disabled=!q.sufficient_balance;
 }catch(error){$("#football-bet-quote-result").textContent=error.message||"Could not calculate bet slip.";}
 finally{button.disabled=false;}
});
$("#football-bet-place").addEventListener("click",async()=>{
 const button=$("#football-bet-place");if(!footballCurrentQuote)return;button.disabled=true;
 try{
  const q=footballCurrentQuote;
  const {data,error}=await supabase.rpc("yarnhub_owner_football_test_bet_place",{p_wallet_id:q.walletId,p_bet_type:q.betType,p_stake_yc:q.stake,p_selection_ids:q.ids,p_idempotency_key:crypto.randomUUID(),p_expected_total_odds:q.quote.total_odds});
  if(error)throw error;
  footballCurrentQuote=null;$("#football-bet-quote-result").textContent="Test bet placed · "+data.bet_reference+" · "+fmtYC(data.stake_yc)+" stake · "+Number(data.total_odds).toFixed(4)+" odds · New test balance "+fmtYC(data.wallet_balance_yc);
  $("#football-bet-selection-list").querySelectorAll('input[type="checkbox"]').forEach(x=>x.checked=false);
  await loadFootballTestWallets();syncBetWalletOptions();await loadFootballTestBetHistory();
await loadFootballLiveCentre();
 }catch(error){$("#football-bet-quote-result").textContent=error.message||"Bet placement failed.";}
 finally{button.disabled=true;}
});
const walletObserver=new MutationObserver(syncBetWalletOptions);walletObserver.observe($("#football-test-wallet-select"),{childList:true});
await Promise.all([loadFootballTestWallets(),loadFootballMarketCatalog(),refreshApprovedFixtureOptions(),loadFootballMarkets(),loadFootballBetSelectionChoices()]);
syncBetWalletOptions();
await loadFootballTestBetHistory();
