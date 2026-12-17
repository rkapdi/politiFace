// deno test supabase/functions/content-report-notify/logic_test.ts
//
// No network and no credentials: only the pure decisions in logic.ts.

import {
  buildEmail,
  DAILY_CAP,
  itemPhrase,
  outcomeFor,
  parseNotifyClaim,
  SITE_URL,
  smtpConfig,
  truncate,
} from "./logic.ts";

function eq<T>(actual: T, expected: T, what: string) {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`);
}

Deno.test("only fixed and not_an_error email the reporter", () => {
  eq(outcomeFor("fixed"), "fixed", "fixed");
  eq(outcomeFor("not_an_error"), "checked", "not an error");
  for (const s of ["duplicate", "new", "in_review", ""]) {
    eq(outcomeFor(s), null, s);
    eq(buildEmail({ status: s, contentType: "bill", label: null, publicReply: "x" }), null, s);
  }
});

Deno.test("five emails a day per person", () => {
  eq(DAILY_CAP, 5, "cap");
});

Deno.test("fixed: subject, the question, the verdict, the footer", () => {
  const m = buildEmail({
    status: "fixed",
    contentType: "question",
    label: "Which article of the Constitution creates Congress?",
    publicReply: null,
  })!;
  eq(m.subject, "Your Politiface report: fixed", "subject");
  if (!m.text.includes('the question "Which article of the Constitution creates Congress?"')) {
    throw new Error(m.text);
  }
  if (!m.text.includes("We fixed it. Thanks for helping keep Politiface accurate.")) {
    throw new Error(m.text);
  }
  if (!m.text.includes("because you reported a problem in the Politiface app")) {
    throw new Error(m.text);
  }
  if (m.text.includes("A note from the team")) throw new Error("no reply expected");
});

Deno.test("checked: the verdict and the message to the student", () => {
  const m = buildEmail({
    status: "not_an_error",
    contentType: "bill",
    label: null,
    publicReply: "  The House vote was on May 2, per the Clerk's record.  ",
  })!;
  eq(m.subject, "Your Politiface report: checked", "subject");
  if (!m.text.includes("You reported a problem with a bill.")) throw new Error(m.text);
  if (!m.text.includes("We checked it against the source and it is accurate as written.")) {
    throw new Error(m.text);
  }
  if (!m.text.includes("A note from the team:\nThe House vote was on May 2, per the Clerk's record.")) {
    throw new Error(m.text);
  }
});

Deno.test("no long dashes, and no link but the site", () => {
  for (const status of ["fixed", "not_an_error"]) {
    const m = buildEmail({ status, contentType: "member", label: null, publicReply: null })!;
    if (/[–—]/.test(m.subject + m.text)) throw new Error("dash");
    const links = m.text.match(/https?:\/\/\S+/g) ?? [];
    eq(links, [SITE_URL], "links");
    if (/<img|<html/i.test(m.text)) throw new Error("html in a plain email");
  }
});

Deno.test("items are named in plain words, long text cut near 100", () => {
  eq(itemPhrase("pulse_story", null), "a Pulse story", "pulse");
  eq(itemPhrase("daily_five", null), "a Today's 5 question", "five");
  eq(itemPhrase("mystery", null), "something in the app", "unknown");
  const long = "word ".repeat(60);
  const cut = truncate(long);
  eq(cut.length <= 100, true, "length");
  eq(cut.endsWith("..."), true, "ellipsis");
  eq(truncate("a\n  b"), "a b", "one line");
});

Deno.test("a claim that is not a clear yes never sends", () => {
  eq(parseNotifyClaim(null).send, false, "null");
  eq(parseNotifyClaim({ send: false, reason: "daily cap" }),
    { send: false, reason: "daily cap" }, "cap");
  eq(parseNotifyClaim({ send: true, email: "" }).send, false, "no address");
  const c = parseNotifyClaim({
    send: true, status: "fixed", content_type: "question",
    label: "Q?", public_reply: null, email: " s@example.edu ",
  });
  if (!c.send) throw new Error("expected send");
  eq(c.email, "s@example.edu", "trimmed");
});

Deno.test("SMTP settings: required secrets, safe defaults", () => {
  eq(smtpConfig(() => undefined), null, "nothing set");
  const env: Record<string, string> = {
    SMTP_HOST: "smtp.example.com", SMTP_USER: "u", SMTP_PASS: "p",
  };
  eq(smtpConfig((k) => env[k]), {
    host: "smtp.example.com", port: 465, user: "u", pass: "p",
    from: "noreply@politiface.app",
  }, "defaults");
  env.SMTP_PORT = "2465";
  env.SMTP_FROM = "reports@politiface.app";
  eq(smtpConfig((k) => env[k])?.port, 2465, "port");
  eq(smtpConfig((k) => env[k])?.from, "reports@politiface.app", "from");
});
