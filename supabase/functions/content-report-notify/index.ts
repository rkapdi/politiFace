// content-report-notify: email a student when their report is closed.
//
// Called by the database, never by the app: an AFTER UPDATE trigger on
// public.content_reports runs app.kick_content_report_notify when a report
// becomes fixed or not_an_error (migration 20261217000100), which POSTs
// {report_id} here with the X-Cron-Secret header, like content-report-alert.
//
// content_report_notify_claim decides once per report (notified_at) and
// enforces the daily cap, then hands back the outcome, the item's text when
// it is a question, the admin's message to the student, and the address,
// read from auth.users at send time. The address is never stored or logged.
// The internal resolution note never reaches this function.
//
// Secrets (function env): SMTP_HOST, SMTP_PORT (default 465), SMTP_USER,
// SMTP_PASS, SMTP_FROM (default noreply@politiface.app),
// SB_SECRET_KEY / SUPABASE_SERVICE_ROLE_KEY, SUPABASE_URL, CRON_SECRET.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { SMTPClient } from "https://deno.land/x/denomailer@1.6.0/mod.ts";
import {
  authorize,
  buildEmail,
  DAILY_CAP,
  parseNotifyClaim,
  reportIdFrom,
  smtpConfig,
} from "./logic.ts";

const SERVICE_KEY = Deno.env.get("SB_SECRET_KEY") ??
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const admin = createClient(SUPABASE_URL, SERVICE_KEY);

async function done(reportId: string, result: "sent" | "failed") {
  const { error } = await admin.rpc("content_report_notify_done", {
    p_report_id: reportId,
    p_result: result,
  });
  if (error) console.error(`content_report_notify_done: ${error.message}`);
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

  // Checked before claiming, so a missing secret does not use up the
  // report's one email.
  const smtp = smtpConfig((name) => Deno.env.get(name));
  if (!smtp) return new Response("SMTP is not configured", { status: 503 });

  const { data, error } = await admin.rpc("content_report_notify_claim", {
    p_report_id: reportId,
    p_daily_cap: DAILY_CAP,
  });
  if (error) {
    console.error(`content_report_notify_claim: ${error.message}`);
    return new Response("claim failed", { status: 500 });
  }
  const claim = parseNotifyClaim(data);
  if (!claim.send) return Response.json({ sent: false, reason: claim.reason });

  const mail = buildEmail({
    status: claim.status,
    contentType: claim.content_type,
    label: claim.label,
    publicReply: claim.public_reply,
  });
  if (!mail) {
    await done(reportId, "failed");
    return Response.json({ sent: false, reason: "no template" });
  }

  const client = new SMTPClient({
    connection: {
      hostname: smtp.host,
      port: smtp.port,
      tls: true,
      auth: { username: smtp.user, password: smtp.pass },
    },
  });
  try {
    await client.send({
      from: smtp.from,
      to: claim.email,
      subject: mail.subject,
      content: mail.text,
    });
    await done(reportId, "sent");
    return Response.json({ sent: true });
  } catch (e) {
    // The message only: an SMTP error can echo the recipient.
    console.error(`smtp send failed for report ${reportId}: ${(e as Error).name}`);
    await done(reportId, "failed");
    return Response.json({ sent: false, reason: "smtp failed" }, { status: 502 });
  } finally {
    try {
      await client.close();
    } catch (_) { /* already closed */ }
  }
}

Deno.serve(handle);
