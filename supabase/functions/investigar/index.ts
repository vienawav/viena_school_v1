// Viena School · función "investigar" (Supabase Edge Function)
// Investiga una canción con Claude + búsqueda web y devuelve la ficha en JSON.
// Necesita el secreto ANTHROPIC_API_KEY (Supabase → Edge Functions → Secrets).
// Solo la puede llamar el profe (usuario con sesión iniciada).
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const auth = req.headers.get("Authorization") ?? "";
    const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: auth } },
    });
    const { data: { user } } = await sb.auth.getUser();
    if (!user) return new Response(JSON.stringify({ error: "Solo el profe" }), { status: 401, headers: cors });
    const { data: perfil } = await sb.from("perfiles").select("rol").eq("user_id", user.id).maybeSingle();
    if (perfil?.rol !== "profe") return new Response(JSON.stringify({ error: "Solo el profe" }), { status: 403, headers: cors });

    const { title, artist, prompt } = await req.json();
    if (!title || !artist || !prompt) return new Response(JSON.stringify({ error: "Faltan datos" }), { status: 400, headers: cors });

    const r = await fetch("https://api.anthropic.com/v1/messages", {
      method: "POST",
      headers: {
        "x-api-key": Deno.env.get("ANTHROPIC_API_KEY")!,
        "anthropic-version": "2023-06-01",
        "content-type": "application/json",
      },
      body: JSON.stringify({
        model: "claude-sonnet-5-5",
        max_tokens: 4000,
        tools: [{ type: "web_search_20250305", name: "web_search", max_uses: 6 }],
        messages: [{ role: "user", content: String(prompt).slice(0, 6000) + "\n\nBuscá en la web para verificar álbum, año, guitarristas y equipo antes de responder. Al final respondé SOLO el JSON." }],
      }),
    });
    const j = await r.json();
    if (!r.ok) return new Response(JSON.stringify({ error: j?.error?.message ?? "Error de la IA" }), { status: 502, headers: cors });
    const text = (j.content ?? []).filter((b: any) => b.type === "text").map((b: any) => b.text).join("\n");
    const m = text.match(/\{[\s\S]*\}/);
    if (!m) return new Response(JSON.stringify({ error: "Respuesta sin JSON" }), { status: 502, headers: cors });
    return new Response(m[0], { headers: { ...cors, "content-type": "application/json" } });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), { status: 500, headers: cors });
  }
});
