import { withSupabase } from "npm:@supabase/server";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  return await withSupabase({ auth: "user" }, async (request, ctx) => {
    try {
      const body = await request.json().catch(() => ({}));
      const username = typeof body?.username === "string" ? body.username.trim() : "";
      if (!username || username.length > 20) return json({ error: "A valid username is required." }, 400);

      const { data: design, error: designError } = await ctx.supabase.rpc(
        "yarnhub_get_active_profile_design",
        { p_username: username },
      );
      if (designError) throw designError;
      if (!design?.active) return json({ active: false, reason: design?.reason || "default" });

      const config = design.design_config && typeof design.design_config === "object"
        ? design.design_config
        : {};
      const admin = ctx.supabaseAdmin;
      const assetUrls: Record<string, unknown> = { backgrounds: {}, effects: {} };
      const effectMetadata: Record<string, unknown> = {};
      let frameMetadata: Record<string, unknown> | null = null;

      const sign = async (bucket: string | null, path: string | null) => {
        if (!bucket || !path) return null;
        const { data, error } = await admin.storage.from(bucket).createSignedUrl(path, 900);
        if (error) return null;
        return data?.signedUrl || null;
      };

      const ownerId = design.user_id as string;
      const customAssetIds = [config.background_asset_id, config.cover_asset_id]
        .filter((value: unknown): value is string => typeof value === "string" && value.length > 0);

      if (customAssetIds.length) {
        const { data: assets, error } = await admin
          .from("profile_customization_assets")
          .select("id,asset_type,storage_bucket,storage_path")
          .eq("user_id", ownerId)
          .in("id", customAssetIds);
        if (error) throw error;
        for (const asset of assets || []) {
          const url = await sign(asset.storage_bucket, asset.storage_path);
          if (url) (assetUrls.backgrounds as Record<string, string>)[asset.id] = url;
        }
      }

      if (typeof config.frame_id === "string" && config.frame_id) {
        const { data: frame, error } = await admin
          .from("profile_frame_catalog")
          .select("id,frame_name,category,publication_status,storage_bucket,storage_path,metadata")
          .eq("id", config.frame_id)
          .maybeSingle();
        if (error) throw error;
        if (frame && frame.publication_status !== "draft") {
          let usable = frame.category === "starter" && frame.publication_status === "published";
          if (!usable) {
            const { data: ownership } = await admin
              .from("member_profile_frame_ownership")
              .select("ownership_status")
              .eq("user_id", ownerId)
              .eq("frame_id", frame.id)
              .maybeSingle();
            usable = ownership?.ownership_status === "owned";
          }
          if (usable) { assetUrls.frame = await sign(frame.storage_bucket, frame.storage_path); frameMetadata = { frame_name: frame.frame_name, visual_style: frame.metadata?.visual_style || null }; }
        }
      }

      const effectIds = Array.isArray(config.effect_ids)
        ? config.effect_ids.filter((value: unknown): value is string => typeof value === "string")
        : [];
      if (effectIds.length) {
        const { data: effects, error } = await admin
          .from("profile_effect_catalog")
          .select("id,effect_name,category,award_class,publication_status,storage_bucket,storage_path,metadata")
          .in("id", effectIds);
        if (error) throw error;
        for (const effect of effects || []) {
          if (effect.publication_status === "draft") continue;
          let usable = effect.award_class === "starter" && effect.publication_status === "published";
          if (!usable) {
            const { data: ownership } = await admin
              .from("member_profile_effect_ownership")
              .select("ownership_status")
              .eq("user_id", ownerId)
              .eq("effect_id", effect.id)
              .maybeSingle();
            usable = ownership?.ownership_status === "owned";
          }
          if (usable) {
            effectMetadata[effect.id] = { category: effect.category, effect_name: effect.effect_name, visual_style: effect.metadata?.visual_style || null };
            const url = await sign(effect.storage_bucket, effect.storage_path);
            if (url) (assetUrls.effects as Record<string, string>)[effect.id] = url;
          }
        }
      }

      return json({
        active: true,
        design_name: design.design_name,
        design_config: config,
        asset_urls: assetUrls,
        frame_metadata: frameMetadata,
        effect_metadata: effectMetadata,
        signed_url_expires_in: 900,
      });
    } catch (error) {
      return json({ error: error instanceof Error ? error.message : "Unable to load profile appearance." }, 400);
    }
  })(req);
});