const loginForm = document.querySelector("#login-form");
const dashboard = document.querySelector("#dashboard");
const greeting = document.querySelector("#member-greeting");
const logoutButton = document.querySelector("#logout-button");

document.querySelector("#year").textContent = new Date().getFullYear();

loginForm.addEventListener("submit", (event) => {
  event.preventDefault();
  const username = document.querySelector("#username").value.trim();
  if (!username) return;
  greeting.textContent = "Welcome, " + username + "!";
  dashboard.hidden = false;
  dashboard.scrollIntoView({ behavior: "smooth", block: "start" });
  loginForm.reset();
});

logoutButton.addEventListener("click", () => {
  dashboard.hidden = true;
  document.querySelector(".login-panel").scrollIntoView({ behavior: "smooth" });
});