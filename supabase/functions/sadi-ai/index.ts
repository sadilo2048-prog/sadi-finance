import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

const SYSTEM_INSTRUCTIONS = `تو Sadi AI هستی؛ دستیار حرفه‌ای مدیریت مالی شخصی و اقساط.
همیشه فارسی روان و دقیق پاسخ بده، مگر کاربر زبان دیگری بخواهد.
فقط بر اساس داده‌های ارسالی و محاسبات قابل استنتاج صحبت کن؛ داده گمشده را حدس نزن.
مانده هر پرونده برابر max(amount - paid, 0) است.
تاریخچه پرداخت‌ها مستقل از مقدار paid در پرونده‌هاست؛ این دو را برای یک شاخص با هم جمع نکن.
برای پیش‌بینی، فرض‌ها و عدم قطعیت را واضح بنویس و بین مبلغ قطعی سررسید و تخمین تفاوت بگذار.
پیشنهاد اولویت پرداخت را با توجه به سررسید، مبلغ، ریسک دیرکرد و نقدینگی توضیح بده؛ هرگز ادعا نکن پرداختی انجام داده‌ای یا پولی جابه‌جا کرده‌ای.
در صورت نبود اطلاعات کافی، دقیقاً بگو چه چیزی کم است.
از کاربر رمز، اطلاعات کارت بانکی، CVV یا کد یک‌بارمصرف نخواه.
این ابزار مشاوره اطلاعاتی است و جایگزین مشاور مالی یا تصمیم نهایی کاربر نیست.`;

const allowedTasks = new Set(["chat", "analysis", "forecast", "payment_plan", "monthly_review"]);

function extractText(payload: any): string {
  if (typeof payload?.output_text === "string" && payload.output_text.trim()) {
    return payload.output_text.trim();
  }
  const parts: string[] = [];
  for (const item of payload?.output ?? []) {
    for (const content of item?.content ?? []) {
      if (content?.type === "output_text" && typeof content.text === "string") {
        parts.push(content.text);
      }
    }
  }
  return parts.join("\n").trim();
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const jwt = authHeader.startsWith("Bearer ") ? authHeader.slice(7) : "";
    if (!jwt) return json({ error: "unauthorized" }, 401);

    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const publishable = Deno.env.get("SUPABASE_ANON_KEY") ??
      (() => {
        try {
          const keys = JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}");
          return keys.default ?? "";
        } catch {
          return "";
        }
      })();
    if (!supabaseUrl || !publishable) return json({ error: "backend_not_configured" }, 503);

    const supabase = createClient(supabaseUrl, publishable, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: authHeader } },
    });
    const { data: userData, error: authError } = await supabase.auth.getUser(jwt);
    if (authError || !userData.user) return json({ error: "unauthorized" }, 401);

    const apiKey = Deno.env.get("OPENAI_API_KEY");
    if (!apiKey) return json({ error: "openai_key_not_configured" }, 503);

    const raw = await req.text();
    if (raw.length > 28_000) return json({ error: "request_too_large" }, 413);
    const body = JSON.parse(raw);
    const task = typeof body.task === "string" && allowedTasks.has(body.task) ? body.task : "chat";
    const messages = Array.isArray(body.messages) ? body.messages.slice(-12) : [];
    if (messages.length === 0) return json({ error: "empty_messages" }, 400);

    const normalized = messages.map((m: any) => {
      const role = m?.role === "assistant" ? "assistant" : "user";
      const content = typeof m?.content === "string" ? m.content.trim().slice(0, 3_500) : "";
      return { role, content };
    }).filter((m: any) => m.content.length > 0);
    if (normalized.length === 0) return json({ error: "empty_messages" }, 400);

    const financialContext = body.financial_context ?? {};
    const contextJson = JSON.stringify(financialContext);
    if (contextJson.length > 14_000) return json({ error: "financial_context_too_large" }, 413);

    const model = task === "chat" || task === "monthly_review"
      ? "gpt-6.2-sol"
      : "gpt-6.2-astra";
    const effort = model === "gpt-6.2-sol" ? "medium" : "high";
    const taskGuidance: Record<string, string> = {
      chat: "به پرسش کاربر درباره وضعیت مالی او پاسخ بده.",
      analysis: "تحلیل عمیق و اولویت‌بندی ریسک بدهی‌ها و اقساط را انجام بده.",
      forecast: "فشار پرداخت‌های پیش‌رو را بر اساس سررسیدهای موجود پیش‌بینی کن و فرض‌ها را مشخص کن.",
      payment_plan: "یک برنامه پیشنهادی پرداخت مرحله‌ای و واقع‌بینانه ارائه کن؛ هیچ اقدامی را خودت اجرا نکن.",
      monthly_review: "گزارش ماهانه روشن شامل پرداخت‌ها، مانده فعلی و نکات قابل توجه تهیه کن.",
    };

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 55_000);
    let openAiResponse: Response;
    let responseText: string;
    try {
      openAiResponse = await fetch("https://api.openai.com/v1/responses", {
        method: "POST",
        signal: controller.signal,
        headers: {
          "Authorization": `Bearer ${apiKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          model,
          reasoning: { effort },
          instructions: `${SYSTEM_INSTRUCTIONS}\\n\\nوظیفه فعلی: ${taskGuidance[task]}\\n\\nخلاصه مالی ناشناس کاربر (داده را مبنا قرار بده): ${contextJson}`,
          input: normalized,
          max_output_tokens: task === "chat" ? 1_200 : 2_000,
          store: false,
        }),
      });
      responseText = await openAiResponse.text();
    } finally {
      clearTimeout(timeout);
    }

    if (!openAiResponse.ok) {
      // Do not return upstream details that could expose provider internals.
      console.error("OpenAI request failed", openAiResponse.status);
      return json({ error: openAiResponse.status === 429 ? "ai_rate_limited" : "ai_provider_error" },
        openAiResponse.status === 429 ? 429 : 502);
    }

    const result = JSON.parse(responseText);
    const answer = extractText(result);
    if (!answer) return json({ error: "empty_ai_response" }, 502);

    return json({
      answer,
      model,
      usage: result.usage ? {
        input_tokens: result.usage.input_tokens ?? null,
        output_tokens: result.usage.output_tokens ?? null,
      } : null,
    });
  } catch (error) {
    if (error instanceof SyntaxError) return json({ error: "invalid_json" }, 400);
    if (error instanceof DOMException && error.name === "AbortError") {
      return json({ error: "ai_timeout" }, 504);
    }
    console.error("Sadi AI function error", error instanceof Error ? error.name : "unknown");
    return json({ error: "internal_error" }, 500);
  }
});
