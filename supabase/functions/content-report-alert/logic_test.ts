// deno test supabase/functions/content-report-alert/logic_test.ts
//
// No network and no credentials: only the pure decisions in logic.ts.

import {
  ALERT_TITLE,
  alertBody,
  alertRequest,
  authorize,
  collapseIdFor,
  parseClaim,
  REASON_LABELS,
  reportIdFrom,
  TYPE_LABELS,
} from "./logic.ts";

function eq<T>(actual: T, expected: T, what: string) {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`);
}

Deno.test("the body names the type and the reason in plain words", () => {
  eq(alertBody("question", "wrong_answer"), "Question: wrong answer marked correct", "question");
  eq(alertBody("pulse_story", "outdated"), "Pulse story: out of date", "pulse");
  eq(alertBody("member", "wrong_fact", 3), "Member profile: wrong fact (3 people)", "count");
  eq(alertBody("mystery", "mystery"), "Content: something else", "unknown falls back");
});

Deno.test("every content type and reason the database allows has a label", () => {
  for (const t of ["question", "explanation", "pulse_story", "executive_order",
    "bill", "member", "vocabulary", "daily_five", "duel_card", "other"]) {
    if (!TYPE_LABELS[t]) throw new Error(`no label for ${t}`);
  }
  for (const r of ["wrong_fact", "outdated", "wrong_answer", "source_mismatch",
    "unclear", "one_sided", "other"]) {
    if (!REASON_LABELS[r]) throw new Error(`no label for ${r}`);
  }
});

Deno.test("no long dashes in anything a phone shows", () => {
  const all = [...Object.values(TYPE_LABELS), ...Object.values(REASON_LABELS), ALERT_TITLE];
  for (const s of all) {
    if (/[–—]/.test(s)) throw new Error(`dash in "${s}"`);
  }
});

Deno.test("the cron secret gate is the same as push-washington's", () => {
  eq(authorize(undefined, "x")?.status, 503, "unset");
  eq(authorize("s3cret", null)?.status, 403, "missing");
  eq(authorize("s3cret", "nope")?.status, 403, "wrong");
  eq(authorize("s3cret", "s3cret"), null, "right");
});

Deno.test("a claim that is not a clear yes never sends", () => {
  eq(parseClaim(null).send, false, "null");
  eq(parseClaim("yes").send, false, "string");
  eq(parseClaim({ send: false, reason: "item throttled" }),
    { send: false, reason: "item throttled" }, "throttled");
  eq(parseClaim({ send: "true" }).send, false, "truthy string is not true");
});

Deno.test("a yes claim keeps only real tokens", () => {
  const c = parseClaim({
    send: true, content_type: "bill", content_id: "hr-1", reason: "outdated",
    surface: "bill_detail", open_reporters: 2, tokens: ["a", "", 7, "b"],
  });
  if (!c.send) throw new Error("expected send");
  eq(c.tokens, ["a", "b"], "tokens");
  eq(c.open_reporters, 2, "reporters");
});

Deno.test("collapse id is stable per item and within 64 bytes", async () => {
  const a = await collapseIdFor("question", "q1");
  eq(a, await collapseIdFor("question", "q1"), "stable");
  eq(a === await collapseIdFor("explanation", "q1"), false, "type matters");
  eq(a.length <= 64, true, "length");
});

Deno.test("the APNs request is a visible alert with the title and body", () => {
  const req = alertRequest("io.example", "jwt", "Bill: out of date", "cr-1");
  eq(req.headers["apns-push-type"], "alert", "type");
  eq(req.headers["apns-collapse-id"], "cr-1", "collapse");
  const body = JSON.parse(req.body);
  eq(body.aps.alert, { title: "Content report", body: "Bill: out of date" }, "alert");
});

Deno.test("only a uuid report id is accepted", () => {
  eq(reportIdFrom({ report_id: "00000000-0000-0000-0000-0000000000ff" }),
    "00000000-0000-0000-0000-0000000000ff", "uuid");
  eq(reportIdFrom({ report_id: "1; drop table" }), null, "junk");
  eq(reportIdFrom({}), null, "missing");
  eq(reportIdFrom(null), null, "null");
});
