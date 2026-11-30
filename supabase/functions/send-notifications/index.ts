// Sends queued caregiver alerts as push notifications through Firebase Cloud
// Messaging (HTTP v1).
//
// Two ways in:
//   * The database (trigger + pg_cron) POSTs with the x-memora-dispatch-secret
//     header. The function then claims due rows from notification_outbox,
//     sends them and records every attempt.
//   * A signed-in caregiver POSTs {"test": true} with their own access token.
//     The function sends one test notification to that person's phones only.
//
// Secrets (supabase secrets set ...):
//   FIREBASE_SERVICE_ACCOUNT     the service-account JSON from Firebase
//   PUSH_DISPATCH_SECRET         same value as the Vault secret
//                                memora_push_dispatch_secret
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.
//
// Deploy with --no-verify-jwt: database calls carry no user token, and test
// calls are checked here instead.

import { createClient } from "npm:@supabase/supabase-js@2";

type ServiceAccount = {
  project_id: string;
  client_email: string;
  private_key: string;
};

type ClaimedRow = {
  outbox_id: string;
  alert_id: string;
  attempt_count: number;
  alert_type: string;
  severity: string;
  title: string;
  message: string;
  patient_name: string;
  tokens: string[];
};

type SendResult =
  | { ok: true; messageId: string }
  | { ok: false; retryable: boolean; invalidToken: boolean; code: string };

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

// Android notification channels created by the app (MainActivity.kt).
const EMERGENCY_CHANNEL = "memora_emergency_alerts";
const CARE_CHANNEL = "memora_care_alerts";
const INFO_CHANNEL = "memora_info_alerts";

function channelFor(type: string, severity: string): string {
  if (type === "sos" || severity === "critical") return EMERGENCY_CHANNEL;
  if (severity === "info" || type === "low_battery") return INFO_CHANNEL;
  return CARE_CHANNEL;
}

// ---------- Google OAuth access token for FCM ----------

let cachedToken: { value: string; expiresAt: number } | null = null;

function serviceAccount(): ServiceAccount {
  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT");
  if (!raw) throw new Error("FIREBASE_SERVICE_ACCOUNT is not set");
  return JSON.parse(raw) as ServiceAccount;
}

function base64url(data: Uint8Array | string): string {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : data;
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function accessToken(account: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.expiresAt - 60 > now) return cachedToken.value;

  const header = base64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = base64url(JSON.stringify({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const pem = account.private_key
    .replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = new Uint8Array(
    await crypto.subtle.sign(
      "RSASSA-PKCS1-v1_5",
      key,
      new TextEncoder().encode(`${header}.${claims}`),
    ),
  );
  const jwt = `${header}.${claims}.${base64url(signature)}`;

  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!response.ok) {
    throw new Error(`Google token request failed: ${response.status} ${await response.text()}`);
  }
  const body = await response.json();
  cachedToken = { value: body.access_token, expiresAt: now + (body.expires_in ?? 3600) };
  return cachedToken.value;
}

// ---------- Sending ----------

async function sendToToken(
  account: ServiceAccount,
  token: string,
  notification: {
    title: string;
    body: string;
    channel: string;
    data: Record<string, string>;
    tag: string;
  },
): Promise<SendResult> {
  const emergency = notification.channel === EMERGENCY_CHANNEL;
  let response: Response;
  try {
    response = await fetch(
      `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${await accessToken(account)}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token,
            notification: { title: notification.title, body: notification.body },
            data: notification.data,
            android: {
              priority: "HIGH",
              // An emergency that arrives an hour late is no longer useful.
              ttl: emergency ? "900s" : "3600s",
              notification: {
                channel_id: notification.channel,
                tag: notification.tag,
                notification_priority: emergency ? "PRIORITY_MAX" : "PRIORITY_HIGH",
                visibility: "PUBLIC",
                click_action: "FLUTTER_NOTIFICATION_CLICK",
              },
            },
          },
        }),
      },
    );
  } catch (error) {
    return { ok: false, retryable: true, invalidToken: false, code: `network: ${error}` };
  }

  if (response.ok) {
    const body = await response.json();
    return { ok: true, messageId: body.name ?? "" };
  }

  const text = await response.text();
  let fcmCode = "";
  try {
    const details = JSON.parse(text)?.error?.details ?? [];
    fcmCode = details.find((d: { errorCode?: string }) => d.errorCode)?.errorCode ?? "";
  } catch {
    // Keep the raw status below.
  }
  const code = `${response.status}${fcmCode ? ` ${fcmCode}` : ""}`;
  const invalidToken = fcmCode === "UNREGISTERED" ||
    (response.status === 400 && fcmCode === "INVALID_ARGUMENT" && /token/i.test(text)) ||
    response.status === 404;
  const retryable = !invalidToken &&
    (response.status === 429 || response.status >= 500 ||
      response.status === 401 || response.status === 403);
  return { ok: false, retryable, invalidToken, code };
}

async function dispatchQueued(account: ServiceAccount) {
  const startedAt = Date.now();
  let sent = 0;
  let failed = 0;

  // Keep going while there is work, but stay well inside the function's
  // time limit; pg_cron picks up anything left over a minute later.
  while (Date.now() - startedAt < 25_000) {
    const { data, error } = await supabase.rpc("push_claim_batch", { batch_size: 50 });
    if (error) throw new Error(`push_claim_batch failed: ${error.message}`);
    const rows = (data ?? []) as ClaimedRow[];
    if (rows.length === 0) break;

    await Promise.all(rows.map(async (row) => {
      if (row.tokens.length === 0) {
        // The caregiver has no phone registered yet. Try again later in
        // case they sign in soon.
        failed++;
        await supabase.rpc("push_record_result", {
          target_outbox_id: row.outbox_id,
          target_outcome: "no_device",
          target_error_code: "no_push_token",
          target_retryable: true,
        });
        return;
      }

      const notification = {
        title: row.title,
        body: `${row.patient_name}: ${row.message}`,
        channel: channelFor(row.alert_type, row.severity),
        tag: row.alert_id,
        data: {
          alert_id: row.alert_id,
          type: row.alert_type,
          severity: row.severity,
        },
      };
      const results = await Promise.all(
        row.tokens.map((token) => sendToToken(account, token, notification)),
      );
      const success = results.find((r) => r.ok) as { ok: true; messageId: string } | undefined;
      const failures = results.filter((r) => !r.ok) as Extract<SendResult, { ok: false }>[];
      const invalidTokens = row.tokens.filter((_, i) => {
        const r = results[i];
        return !r.ok && r.invalidToken;
      });

      if (success) sent++;
      else failed++;

      await supabase.rpc("push_record_result", {
        target_outbox_id: row.outbox_id,
        target_outcome: success ? "sent" : "failed",
        target_provider_message_id: success?.messageId ?? null,
        target_error_code: failures.map((f) => f.code).join("; ") || null,
        target_retryable: !success && failures.some((f) => f.retryable),
        target_invalid_tokens: invalidTokens,
      });
    }));
  }

  return { sent, failed };
}

async function sendTest(account: ServiceAccount, request: Request) {
  const jwt = (request.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: userData, error } = await supabase.auth.getUser(jwt);
  if (error || !userData.user) {
    return json({ error: "Sign in again, then retry." }, 401);
  }
  const { data: devices, error: deviceError } = await supabase
    .from("devices")
    .select("push_token")
    .eq("profile_id", userData.user.id)
    .eq("active", true)
    .not("push_token", "is", null);
  if (deviceError) throw new Error(deviceError.message);
  const tokens = (devices ?? []).map((d) => d.push_token as string);
  if (tokens.length === 0) {
    return json({ error: "This phone is not registered for notifications yet." }, 409);
  }
  const results = await Promise.all(tokens.map((token) =>
    sendToToken(account, token, {
      title: "Memora test alert",
      body: "Notifications are working. Emergency alerts will sound like this.",
      channel: EMERGENCY_CHANNEL,
      tag: "memora-test",
      data: { type: "test" },
    })
  ));
  const ok = results.some((r) => r.ok);
  return json(
    {
      sent: results.filter((r) => r.ok).length,
      failed: results.filter((r) => !r.ok).map((r) => (r as { code: string }).code),
    },
    ok ? 200 : 502,
  );
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function sameSecret(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

Deno.serve(async (request) => {
  if (request.method !== "POST") return json({ error: "POST only" }, 405);

  let account: ServiceAccount;
  try {
    account = serviceAccount();
  } catch (error) {
    console.error(error);
    return json({ error: "Push is not configured on the server." }, 500);
  }

  try {
    const expected = Deno.env.get("PUSH_DISPATCH_SECRET") ?? "";
    const provided = request.headers.get("x-memora-dispatch-secret") ?? "";
    if (expected && provided && sameSecret(provided, expected)) {
      return json(await dispatchQueued(account));
    }

    const body = await request.json().catch(() => ({}));
    if (body?.test === true) return await sendTest(account, request);

    return json({ error: "Not allowed" }, 403);
  } catch (error) {
    console.error(error);
    return json({ error: String(error) }, 500);
  }
});
