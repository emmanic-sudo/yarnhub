import { createClient } from "https://esm.sh/@supabase/supabase-js@2.120.0";

const SUPABASE_URL = "https://ylikssojlqsbgrglcrdr.supabase.co";
const SUPABASE_PUBLISHABLE_KEY = "sb_publishable_qN2Ng37dRJe5Bt1wraRQfA_2_FMIekA";
const supabase = createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY);

const loginForm = document.querySelector("#login-form");
const registerForm = document.querySelector("#register-form");
const dashboard = document.querySelector("#dashboard");
const greeting = document.querySelector("#member-greeting");
const countryLabel = document.querySelector("#member-country");
const message = document.querySelector("#auth-message");
const loginTab = document.querySelector("#show-login");
const registerTab = document.querySelector("#show-register");

document.querySelector("#year").textContent = new Date().getFullYear();

function showMessage(text, kind = "") {
  message.textContent = text;
  message.className = "auth-message" + (kind ? " " + kind : "");
}

function setMode(mode) {
  const registering = mode === "register";
  loginForm.hidden = registering;
  registerForm.hidden = !registering;
  loginTab.classList.toggle("active", !registering);
  registerTab.classList.toggle("active", registering);
  loginTab.setAttribute("aria-selected", String(!registering));
  registerTab.setAttribute("aria-selected", String(registering));
  showMessage("");
}

loginTab.addEventListener("click", () => setMode("login"));
registerTab.addEventListener("click", () => setMode("register"));

loginForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = new FormData(loginForm);
  const email = String(form.get("email")).trim();
  const password = String(form.get("password"));
  const button = loginForm.querySelector("button[type=submit]");
  button.disabled = true;
  button.textContent = "Signing in…";
  showMessage("");
  const { error } = await supabase.auth.signInWithPassword({ email, password });
  button.disabled = false;
  button.textContent = "Login to YarnHub";
  if (error) showMessage(error.message, "error");
});

registerForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  const form = new FormData(registerForm);
  const display_name = String(form.get("display_name")).trim();
  const username = String(form.get("username")).trim();
  const country = String(form.get("country"));
  const email = String(form.get("email")).trim();
  const password = String(form.get("password"));
  const button = registerForm.querySelector("button[type=submit]");
  button.disabled = true;
  button.textContent = "Creating account…";
  showMessage("");

  try {
    const { data, error } = await supabase.auth.signUp({
      email,
      password,
      options: {
        data: { username, display_name, country }
      }
    });

    if (error) throw error;

    if (!data.session) {
      showMessage("Instant registration is not enabled yet. The site owner must switch off Confirm email in YarnHub's Supabase Auth settings, then try again.", "error");
      return;
    }

    registerForm.reset();
    showMessage("Account created! Welcome to YarnHub.", "success");
    await renderSession(data.session);
  } catch (error) {
    showMessage(error.message || "We couldn't create your account. Please try again.", "error");
  } finally {
    button.disabled = false;
    button.textContent = "Create my account";
  }
});

document.querySelector("#forgot-button").addEventListener("click", async () => {
  const email = document.querySelector("#login-email").value.trim();
  if (!email) {
    showMessage("Enter your email address above first.", "error");
    return;
  }
  const { error } = await supabase.auth.resetPasswordForEmail(email, {
    redirectTo: window.location.origin
  });
  showMessage(error ? error.message : "If that email is registered, a password reset link is on its way.", error ? "error" : "success");
});

document.querySelector("#logout-button").addEventListener("click", async () => {
  const { error } = await supabase.auth.signOut();
  if (error) showMessage(error.message, "error");
});

async function renderSession(session) {
  if (!session) {
    dashboard.hidden = true;
    return;
  }
  const { data: profile, error } = await supabase
    .from("profiles")
    .select("username, display_name, country")
    .eq("id", session.user.id)
    .single();

  if (error) {
    showMessage("You are signed in, but your member profile could not load: " + error.message, "error");
    return;
  }

  greeting.textContent = "Welcome, " + (profile.display_name || profile.username) + "!";
  countryLabel.textContent = "@" + profile.username + (profile.country ? " · " + profile.country : "");
  dashboard.hidden = false;
  dashboard.scrollIntoView({ behavior: "smooth", block: "start" });
  loginForm.reset();
  registerForm.reset();
}

const { data: { session } } = await supabase.auth.getSession();
await renderSession(session);
supabase.auth.onAuthStateChange((_event, nextSession) => {
  window.setTimeout(() => renderSession(nextSession), 0);
});