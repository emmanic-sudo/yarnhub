import { supabase, getYarnHubSession } from "./yarnhub-client.js";
const EVENT = "emmanic-birthday-2026";
const OWNER_USERNAME = "emmanic";
const BUCKET = "yarnhub-celebration-wishes";
const MAX_BYTES = 1024 * 1024;
const MAX_SOURCE = 8 * 1024 * 1024;
const $ = (selector) => document.querySelector(selector);
const feed = $("#wish-feed");
const form = $("#wish-form");
const message = $("#wish-message");
const status = $("#wish-status");
const submit = $("#wish-submit");
const imageInput = $("#wish-image");
const clearImage = $("#wish-clear-image");
let currentUser = null;
let editingWish = null;
let existingImagePath = null;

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
function expiryLabel(value) {
  const ms = new Date(value).getTime() - Date.now();
  if (ms <= 0) return "Expired";
  const hours = Math.floor(ms / 3600000);
  const minutes = Math.floor((ms % 3600000) / 60000);
  return hours ? "Expires in " + hours + "h " + minutes + "m" : "Expires in " + minutes + "m";
}
function imageUrl(path) {
  return supabase.storage.from(BUCKET).getPublicUrl(path).data.publicUrl;
}
async function compressImage(file) {
  if (!file || !["image/jpeg", "image/png", "image/webp"].includes(file.type)) {
    throw new Error("Choose a JPG, PNG or WebP image.");
  }
  if (file.size > MAX_SOURCE) throw new Error("The selected image is larger than 8 MB.");
  if (!("createImageBitmap" in window)) throw new Error("This browser cannot compress this image. Try a smaller photo.");
  const bitmap = await createImageBitmap(file);
  const scale = Math.min(1, 1400 / Math.max(bitmap.width, bitmap.height));
  const canvas = document.createElement("canvas");
  canvas.width = Math.max(1, Math.round(bitmap.width * scale));
  canvas.height = Math.max(1, Math.round(bitmap.height * scale));
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("Image processing is unavailable.");
  ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  bitmap.close();
  let quality = 0.82;
  let blob = await new Promise(resolve => canvas.toBlob(resolve, "image/webp", quality));
  while (blob && blob.size > MAX_BYTES && quality > 0.42) {
    quality -= 0.1;
    blob = await new Promise(resolve => canvas.toBlob(resolve, "image/webp", quality));
  }
  if (!blob || blob.size > MAX_BYTES) throw new Error("This image could not be compressed below 1 MB.");
  return new File([blob], "birthday-wish.webp", { type: "image/webp", lastModified: Date.now() });
}
async function uploadImage(file) {
  const image = await compressImage(file);
  const path = currentUser.id + "/" + (crypto.randomUUID?.() || Date.now() + "-" + Math.random().toString(36).slice(2)) + ".webp";
  const { error } = await supabase.storage.from(BUCKET).upload(path, image, {
    contentType: "image/webp", cacheControl: "3600", upsert: false
  });
  if (error) throw error;
  return path;
}
function resetEditor() {
  editingWish = null;
  existingImagePath = null;
  form.reset();
  $("#wish-count").textContent = "0 / 300";
  $("#wish-editor-title").textContent = "💌 Send the owner a birthday wish";
  submit.textContent = "🎉 Post birthday wish";
  $("#wish-cancel-edit").hidden = true;
  $("#wish-current-image").hidden = true;
  clearImage.checked = false;
  showStatus("");
}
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
  } else avatar.hidden = true;
}
function beginEdit(wish) {
  editingWish = wish;
  existingImagePath = wish.image_path || null;
  message.value = wish.message || "";
  $("#wish-count").textContent = message.value.length + " / 300";
  $("#wish-editor-title").textContent = "✏️ Edit your birthday wish";
  submit.textContent = "Save changes";
  $("#wish-cancel-edit").hidden = false;
  $("#wish-current-image").hidden = !existingImagePath;
  if (existingImagePath) $("#wish-current-image").src = imageUrl(existingImagePath);
  clearImage.checked = false;
  imageInput.value = "";
  showStatus("You can update your message and replace or remove your photo.");
  form.scrollIntoView({ behavior: "smooth", block: "center" });
}
async function deleteWish(wish, button) {
  if (!confirm("Delete your birthday wish? This cannot be undone.")) return;
  button.disabled = true;
  const { error } = await supabase.from("yarnhub_celebration_wishes")
    .delete().eq("id", wish.id).eq("user_id", currentUser.id);
  if (error) {
    button.disabled = false;
    alert("Could not delete the wish: " + error.message);
    return;
  }
  if (wish.image_path) {
    const { error: storageError } = await supabase.storage.from(BUCKET).remove([wish.image_path]);
    if (storageError) console.warn("Wish image cleanup pending:", storageError.message);
  }
  await loadWishes();
}
async function loadWishes() {
  feed.replaceChildren(node("div", "empty", "Loading birthday wishes…"));
  const { data, error } = await supabase.from("yarnhub_celebration_wishes")
    .select("id,user_id,message,image_path,created_at,expires_at,profile:profiles(username,display_name)")
    .eq("event_slug", EVENT)
    .gt("expires_at", new Date().toISOString())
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
    const metadata = node("div", "wish-meta");
    metadata.append(
      node("time", "wish-time", timeLabel(wish.created_at)),
      node("span", "wish-expiry", expiryLabel(wish.expires_at))
    );
    head.append(name, metadata);
    card.append(head, node("p", "wish-message", wish.message));
    if (wish.image_path) {
      const photo = node("img", "wish-image");
      photo.src = imageUrl(wish.image_path);
      photo.alt = "Photo shared with a birthday wish";
      photo.loading = "lazy";
      card.append(photo);
    }
    if (currentUser && wish.user_id === currentUser.id) {
      const actions = node("div", "wish-actions");
      const edit = node("button", "delete", "Edit my wish");
      edit.type = "button";
      edit.addEventListener("click", () => beginEdit(wish));
      const remove = node("button", "delete", "Delete my wish");
      remove.type = "button";
      remove.addEventListener("click", () => deleteWish(wish, remove));
      actions.append(edit, remove);
      card.append(actions);
    }
    feed.append(card);
  }
}
message.addEventListener("input", () => {
  $("#wish-count").textContent = message.value.length + " / 300";
});
clearImage.addEventListener("change", () => {
  if (clearImage.checked) imageInput.value = "";
});
$("#wish-cancel-edit").addEventListener("click", resetEditor);
form.addEventListener("submit", async (event) => {
  event.preventDefault();
  const text = message.value.trim();
  if (!text) return showStatus("Write a birthday message first.", true);
  if (!currentUser) return showStatus("Please sign in to post your birthday wish.", true);
  submit.disabled = true;
  submit.textContent = editingWish ? "Saving…" : "Posting…";
  showStatus("");
  let newImagePath = null;
  try {
    if (imageInput.files[0]) newImagePath = await uploadImage(imageInput.files[0]);
    const imagePath = newImagePath || (clearImage.checked ? null : existingImagePath);
    let result;
    if (editingWish) {
      result = await supabase.from("yarnhub_celebration_wishes")
        .update({ message: text, image_path: imagePath, updated_at: new Date().toISOString() })
        .eq("id", editingWish.id).eq("user_id", currentUser.id);
    } else {
      result = await supabase.from("yarnhub_celebration_wishes").insert({
        event_slug: EVENT, user_id: currentUser.id, message: text, image_path: imagePath
      });
    }
    if (result.error) throw result.error;
    const oldImage = editingWish?.image_path;
    if (oldImage && oldImage !== imagePath) {
      const { error: removeError } = await supabase.storage.from(BUCKET).remove([oldImage]);
      if (removeError) console.warn("Previous wish image cleanup pending:", removeError.message);
    }
    resetEditor();
    showStatus(editingWish ? "Your birthday wish has been updated." : "Your birthday wish has been posted. Thank you! 🎉");
    await loadWishes();
  } catch (error) {
    if (newImagePath) await supabase.storage.from(BUCKET).remove([newImagePath]);
    showStatus("Your wish could not be saved: " + (error.message || "Please try again."), true);
  } finally {
    submit.disabled = false;
    if (!editingWish) submit.textContent = "🎉 Post birthday wish";
    else submit.textContent = "Save changes";
  }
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
