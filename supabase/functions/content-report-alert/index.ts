// content-report-alert: push the admins' phones when a student reports a
// fact as wrong, so it gets fixed fast.
//
// Called by the database, never by the app: an AFTER INSERT trigger on
// public.content_reports runs app.kick_content_report_alert (migration
// 20261217000100), which POSTs {report_id} here with the X-Cron-Secret
// header, the same secret and pattern as push-washington.
//
// The throttle lives in the database so it holds across function
// instances: content_report_alert_claim answers whether to send (at most
// one push per item per 10 minutes, 30 an hour overall), records the send,
// and returns every admin's device tokens. The push names the content type
// and the reason, never the student or their note (it shows on a lock
// screen). Pure logic is in logic.ts, tested by logic_test.ts.
//
// Secrets (function env): APNS_KEY_P8, APNS_KEY_ID, APNS_TEAM_ID,
// APNS_TOPIC, APNS_ENV, SB_SECRET_KEY / SUPABASE_SERVICE_ROLE_KEY,
// SUPABASE_URL, CRON_SECRET (required; the function refuses every request
// when it is unset).

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  alertBody,
  alertRequest,
  authorize,
  collapseIdFor,
  parseClaim,
  reportIdFrom,
} from "./logic.ts";

const SERVICE_KEY = Deno.env.get("SB_SECRET_KEY") ??
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const admin = createClient(SUPABASE_URL, SERVICE_KEY);

const APNS_HOST = (Deno.env.get("APNS_ENV") ?? "production") === "sandbox"
  ? "https://api.sandbox.push.apple.com"
  : "https://api.push.apple.com";

// ── APNs provider JWT (ES256 over the .p8), cached ~50 min ──────────────────
let cachedJwt: { token: string; at: number } | null = null;

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const body = pem
    .replace(/-----BEGIN [^-]+-----/g, "")
    .replace(/-----END [^-]+-----/g, "")
    .replace(/\\n/g, "")
    .replace(/[^A-Za-z0-9+/=]/g, "");
  const raw = atob(body);
  const buf = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) buf[i] = raw.charCodeAt(i);
  return buf.buffer;
}

function b64url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function providerToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedJwt && now - cachedJwt.at < 3000) return cachedJwt.token;
  const header = b64url(new TextEncoder().encode(
    JSON.stringify({ alg: "ES256", kid: Deno.env.get("APNS_KEY_ID")! }),
  ));
  const claims = b64url(new TextEncoder().encode(
    JSON.stringify({ iss: Deno.env.get("APNS_TEAM_ID")!, iat: now }),
  ));
  const input = `${header}.${claims}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToArrayBuffer(Deno.env.get("APNS_KEY_P8")!),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(
    await crypto.subtle.sign(
      { name: "ECDSA", hash: "SHA-256" },
      key,
      new TextEncoder().encode(input),
    ),
  );
  const token = `${input}.${b64url(sig)}`;
  cachedJwt = { token, at: now };
  return token;
}

async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") {
    return new Response("method not allowed", { status: 405 });
  }
  const denied = authorize(
    Deno.env.get("CRON_SECRET"),
    req.headers.get("X-Cron-Secret"),
  );
  if (denied) return new Response(denied.message, { status: denied.status });

  const reportId = reportIdFrom(await req.json().catch(() => null));
  if (!reportId) return new Response("report_id required", { status: 400 });

  const { data, error } = await admin.rpc("content_report_alert_claim", {
    p_report_id: reportId,
  });
  if (error) {
    console.error(`content_report_alert_claim: ${error.message}`);
    return new Response("claim failed", { status: 500 });
  }
  const claim = parseClaim(data);
  if (!claim.send) return Response.json({ sent: 0, reason: claim.reason });
  if (!claim.tokens.length) {
    return Response.json({ sent: 0, reason: "no admin devices" });
  }

  const topic = Deno.env.get("APNS_TOPIC") ?? "io.politiface.politiface";
  const jwt = await providerToken();
  const body = alertBody(claim.content_type, claim.reason, claim.open_reporters);
  const collapseId = await collapseIdFor(claim.content_type, claim.content_id);

  let sent = 0;
  const dead: string[] = [];
  for (const token of claim.tokens) {
    const r = alertRequest(topic, jwt, body, collapseId);
    try {
      const res = await fetch(`${APNS_HOST}/3/device/${token}`, {
        method: "POST",
        headers: r.headers,
        body: r.body,
      });
      if (res.status === 200) sent++;
      else if (res.status === 410) dead.push(token);
    } catch (_) { /* transient */ }
  }
  if (dead.length) {
    await admin.from("push_tokens").delete().in("token", dead);
  }
  return Response.json({ sent, pruned: dead.length });
}

Deno.serve(handle);
