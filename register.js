(function () {
  "use strict";
  var form = document.getElementById("register-form");
  var message = document.getElementById("auth-message");
  var year = document.getElementById("year");
  if (year) year.innerHTML = String(new Date().getFullYear());
  if (!form || !message) return;

  var API = "https://ylikssojlqsbgrglcrdr.supabase.co/auth/v1/signup";
  var config = document.getElementById("yarnhub-register-config");
  var API_KEY = config ? config.getAttribute("content") : "";

  function field(name) {
    var el = form.elements[name];
    return el ? String(el.value || "").replace(/^\s+|\s+$/g, "") : "";
  }
  function show(text, kind) {
    message.className = "auth-message" + (kind ? " " + kind : "");
    message.innerHTML = "";
    message.appendChild(document.createTextNode(text));
  }
  function validDate(value) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
    var parts = value.split("-");
    var date = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]));
    return date.getFullYear() === Number(parts[0]) &&
      date.getMonth() === Number(parts[1]) - 1 &&
      date.getDate() === Number(parts[2]);
  }
  function request(payload, button) {
    var xhr = new XMLHttpRequest();
    xhr.open("POST", API, true);
    xhr.setRequestHeader("Content-Type", "application/json");
    xhr.setRequestHeader("apikey", API_KEY);
    xhr.setRequestHeader("Accept", "application/json");
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return;
      button.disabled = false;
      button.innerHTML = "Create my account";
      var result = {};
      try { result = xhr.responseText ? JSON.parse(xhr.responseText) : {}; } catch (ignore) {}
      if (xhr.status >= 200 && xhr.status < 300 && (result.user || result.id)) {
        if (result.access_token && result.refresh_token) {
          show("Your account has been created. Please sign in using your UserID and password.", "success");
        } else {
          show("Your account request was received. Check your email and confirm your address, then return to YarnHub to log in. Also check Spam or Promotions.", "success");
        }
        form.reset();
        return;
      }
      var error = result.msg || result.message || result.error_description || result.error || "We couldn't create your account. Please check your details and try again.";
      if (xhr.status === 429) error = "An account has already been registered from this network recently. Please wait 24 hours before creating another YarnHub account.";
      if (xhr.status === 0) error = "Connection failed. Check your internet connection and try again. If this phone cannot open secure websites, try a newer browser.";
      if (String(error).toLowerCase().indexOf("already registered") >= 0 ||
          String(error).toLowerCase().indexOf("already been registered") >= 0) {
        error = "That email address is already registered. Try logging in or use password recovery.";
      }
      show(String(error), "error");
    };
    xhr.onerror = function () {
      button.disabled = false;
      button.innerHTML = "Create my account";
      show("Connection failed. Check your internet connection and try again.", "error");
    };
    xhr.send(JSON.stringify(payload));
  }

  form.onsubmit = function (event) {
    event = event || window.event;
    if (event.preventDefault) event.preventDefault();
    event.returnValue = false;

    var username = field("username").toLowerCase();
    var password = form.elements.password.value;
    var passwordAgain = form.elements.password_again.value;
    var birthday = field("birthday");
    var email = field("email");
    var country = field("country");
    var sex = field("sex");
    var locationName = field("location");
    var language = field("site_language");
    var referred = field("referred_by");
    var terms = form.elements.terms_accepted.checked;
    var button = form.getElementsByTagName("button")[0];

    if (!/^[a-z][a-z0-9_-]{3,19}$/.test(username)) {
      show("UserID must start with a letter and contain 4–20 lowercase letters, numbers, - or _.", "error"); return false;
    }
    var badWords = ["fuck","shit","bitch","asshole","dick","pussy","cunt","nigger","nigga"];
    for (var i = 0; i < badWords.length; i++) {
      if (username.indexOf(badWords[i]) !== -1) {
        show("Please choose a different UserID. Vulgar words are not allowed.", "error"); return false;
      }
    }
    if (!/^[a-z0-9_-]{6,}$/.test(password)) {
      show("Password must have at least 6 characters and use only a-z, 0-9, - or _.", "error"); return false;
    }
    if (password !== passwordAgain) {
      show("The two passwords do not match.", "error"); return false;
    }
    if (password === username || /^(1234|12345|123456|abcd|qwerty|password|1111|0000)$/.test(password)) {
      show("Choose a stronger password. Do not use your nickname, UserID or an easy password.", "error"); return false;
    }
    if (!validDate(birthday)) {
      show("Enter your birthday in YYYY-MM-DD format.", "error"); return false;
    }
    if (!/^\S+@\S+\.\S+$/.test(email)) {
      show("Enter a valid email address for account recovery.", "error"); return false;
    }
    if (!country || !sex || !locationName) {
      show("Please complete your country, sex and location.", "error"); return false;
    }
    if (!terms) {
      show("Please agree to the Terms of Service and Privacy Policy.", "error"); return false;
    }
    if (button.disabled) return false;
    button.disabled = true;
    button.innerHTML = "Creating account…";
    show("Please wait while YarnHub creates your account…", "");
    request({
      email: email,
      password: password,
      data: {
        username: username,
        country: country,
        birthday: birthday,
        sex: sex,
        location: locationName,
        site_language: language,
        referred_by: referred,
        terms_accepted_at: new Date().toISOString()
      }
    }, button);
    return false;
  };
}());
