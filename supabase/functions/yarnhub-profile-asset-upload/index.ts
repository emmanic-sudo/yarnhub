import { withSupabase } from "npm:@supabase/server";

const BUCKET = "yarnhub-profile-customization";
const MAX_BYTES = 5 * 1024 * 1024;
const MAX_DIMENSION = 10000;
const MAX_PIXELS = 40000000;
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}
function u16le(b: Uint8Array, i: number) { return b[i] | (b[i + 1] << 8); }
function u24le(b: Uint8Array, i: number) { return b[i] | (b[i + 1] << 8) | (b[i + 2] << 16); }
function dimensions(bytes: Uint8Array, mime: string): { width: number; height: number } | null {
  const ascii = (i: number, s: string) => Array.from(s).every((c, n) => bytes[i + n] === c.charCodeAt(0));
  if (mime === "image/png" && bytes.length >= 24 && ascii(0, "\x89PNG\r\n\x1a\n") && ascii(12, "IHDR")) {
    return { width: (bytes[16] * 0x1000000) + (bytes[17] << 16) + (bytes[18] << 8) + bytes[19], height: (bytes[20] * 0x1000000) + (bytes[21] << 16) + (bytes[22] << 8) + bytes[23] };
  }
  if (mime === "image/gif" && bytes.length >= 10 && (ascii(0, "GIF87a") || ascii(0, "GIF89a"))) {
    return { width: u16le(bytes, 6), height: u16le(bytes, 8) };
  }
  if (mime === "image/webp" && bytes.length >= 30 && ascii(0, "RIFF") && ascii(8, "WEBP")) {
    if (ascii(12, "VP8X")) return { width: 1 + u24le(bytes, 24), height: 1 + u24le(bytes, 27) };
    if (ascii(12, "VP8 ") && bytes[23] === 0x9d && bytes[24] === 0x01 && bytes[25] === 0x2a) {
      return { width: u16le(bytes, 26) & 0x3fff, height: u16le(bytes, 28) & 0x3fff };
    }
    if (ascii(12, "VP8L") && bytes[20] === 0x2f) {
      return {
        width: 1 + bytes[21] + ((bytes[22] & 0x3f) << 8),
        height: 1 + (bytes[22] >> 6) + (bytes[23] << 2) + ((bytes[24] & 0x0f) << 10),
      };
    }
  }
  if (mime === "image/jpeg" && bytes.length >= 4 && bytes[0] === 0xff && bytes[1] === 0xd8) {
    let i = 2;
    while (i + 4 < bytes.length) {
      if (bytes[i] !== 0xff) { i++; continue; }
      while (bytes[i] === 0xff) i++;
      const marker = bytes[i++];
      if (marker === 0xd8 || marker === 0xd9 || (marker >= 0xd0 && marker <= 0xd7) || marker === 0x01) continue;
      if (i + 1 >= bytes.length) break;
      const length = (bytes[i] << 8) | bytes[i + 1];
      if (length < 2 || i + length > bytes.length) break;
      if ([0xc0,0xc1,0xc2,0xc3,0xc5,0xc6,0xc7,0xc9,0xca,0xcb,0xcd,0xce,0xcf].includes(marker)) {
        if (length < 7) break;
        return { height: (bytes[i + 3] << 8) | bytes[i + 4], width: (bytes[i + 5] << 8) | bytes[i + 6] };
      }
      i += length;
    }
  }
  return null;
}
function structurallyComplete(bytes: Uint8Array, mime: string) {
  const n = bytes.length;
  if (mime === "image/jpeg") return n >= 4 && bytes[n - 2] === 0xff && bytes[n - 1] === 0xd9;
  if (mime === "image/png") {
    return n >= 45 && bytes[n - 12] === 0 && bytes[n - 11] === 0 &&
      bytes[n - 10] === 0 && bytes[n - 9] === 0 &&
      bytes[n - 8] === 0x49 && bytes[n - 7] === 0x45 &&
      bytes[n - 6] === 0x4e && bytes[n - 5] === 0x44;
  }
  if (mime === "image/gif") return n >= 14 && bytes[n - 1] === 0x3b && bytes.includes(0x2c);
  if (mime === "image/webp") {
    const declaredSize = bytes[4] | (bytes[5] << 8) | (bytes[6] << 16) | (bytes[7] << 24);
    return n >= 30 && declaredSize === n - 8;
  }
  return false;
}
function validateImage(bytes: Uint8Array, mime: string) {
  if (!structurallyComplete(bytes, mime)) return null;
  const dims = dimensions(bytes, mime);
  if (!dims || !Number.isInteger(dims.width) || !Number.isInteger(dims.height) ||
      dims.width < 1 || dims.height < 1 || dims.width > MAX_DIMENSION ||
      dims.height > MAX_DIMENSION || dims.width * dims.height > MAX_PIXELS) return null;
  return dims;
}

const handler = withSupabase({ auth: "user" }, async (req, ctx) => {
  try {
    if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);
    const contentLength = Number(req.headers.get("content-length") || 0);
    if (contentLength > MAX_BYTES + 256 * 1024) return json({ error: "Upload exceeds the 5 MB limit." }, 413);

    const userId = ctx.userClaims?.id;
    if (typeof userId !== "string" || !userId) return json({ error: "Sign in to upload profile artwork." }, 401);

    const form = await req.formData();
    const assetType = form.get("asset_type");
    const file = form.get("file");
    if (assetType !== "background" && assetType !== "cover") return json({ error: "Invalid artwork type." }, 400);
    if (!(file instanceof File)) return json({ error: "Choose an image file to upload." }, 400);
    if (file.size < 1 || file.size > MAX_BYTES) return json({ error: "Each upload must be 5 MB or smaller." }, 413);

    const allowed = ["image/jpeg", "image/png", "image/webp", "image/gif"];
    if (!allowed.includes(file.type)) return json({ error: "Only JPG, PNG, WebP and GIF images are accepted." }, 415);

    const bytes = new Uint8Array(await file.arrayBuffer());
    if (bytes.byteLength !== file.size) return json({ error: "The uploaded file could not be read safely." }, 400);
    const dims = validateImage(bytes, file.type);
    if (!dims) return json({ error: "The file is not a valid supported image, or its dimensions are too large." }, 415);

    const { data: profile, error: profileError } = await ctx.supabase
      .from("profiles").select("username").eq("id", userId).maybeSingle();
    if (profileError || !profile?.username) return json({ error: "Your YarnHub profile could not be verified." }, 403);

    const { data: member, error: memberError } = await ctx.supabase
      .rpc("yarnhub_get_member_profile", { p_username: profile.username });
    if (memberError || member?.is_owner !== true || member?.is_vip !== true) {
      return json({ error: "An active CL Premium membership is required to upload profile artwork." }, 403);
    }

    const ext = file.type === "image/jpeg" ? "jpg" : file.type === "image/png" ? "png" : file.type === "image/gif" ? "gif" : "webp";
    const path = userId + "/" + assetType + "/" + crypto.randomUUID() + "." + ext;
    const { error: uploadError } = await ctx.supabase.storage.from(BUCKET).upload(path, bytes, {
      cacheControl: "3600", upsert: false, contentType: file.type,
    });
    if (uploadError) return json({ error: uploadError.message }, 400);

    const { data: asset, error: metadataError } = await ctx.supabase
      .from("profile_customization_assets")
      .insert({
        user_id: userId, asset_type: assetType, storage_bucket: BUCKET, storage_path: path,
        mime_type: file.type, byte_size: file.size, width_px: dims.width, height_px: dims.height,
        is_animated: file.type === "image/gif",
      })
      .select("id,asset_type,storage_bucket,storage_path,mime_type,byte_size,width_px,height_px,is_animated")
      .single();

    if (metadataError || !asset) {
      await ctx.supabase.storage.from(BUCKET).remove([path]);
      return json({ error: metadataError?.message || "Could not save artwork details." }, 400);
    }
    return json({ success: true, asset });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : "Upload failed. Please try again." }, 400);
  }
});

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  return handler(req);
});
