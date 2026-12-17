// Pure logic for content-report-notify: which outcomes email, the cap, the
// templates and the SMTP settings. No network, no env, no database.
// Tested by logic_test.ts with `deno test`.

export { authorize } from "../push-washington/logic.ts";
export { reportIdFrom } from "../content-report-alert/logic.ts";

/// At most this many outcome emails per person in 24 hours. Passed to
/// content_report_notify_claim, which enforces it atomically.
export const DAILY_CAP = 5;

/// The only link an email may carry.
export const SITE_URL = "https://politiface.app";

export type Outcome = "fixed" | "checked";

/// fixed and not_an_error email the reporter; every other status
/// (duplicate included) sends nothing.
export function outcomeFor(status: string): Outcome | null {
  if (status === "fixed") return "fixed";
  if (status === "not_an_error") return "checked";
  return null;
}

const ITEM_NOUNS: Record<string, string> = {
  question: "a question",
  explanation: "an explanation",
  pulse_story: "a Pulse story",
  executive_order: "an executive order",
  bill: "a bill",
  member: "a member profile",
  vocabulary: "a vocabulary term",
  daily_five: "a Today's 5 question",
  duel_card: "a Duel card",
  other: "something in the app",
};

/// One line, no runs of whitespace, at most [max] characters (cut at a word
/// where it can be, ending in "...").
export function truncate(text: string, max = 100): string {
  const flat = text.replace(/\s+/g, " ").trim();
  if (flat.length <= max) return flat;
  const cut = flat.slice(0, max - 3);
  const space = cut.lastIndexOf(" ");
  return `${(space > max / 2 ? cut.slice(0, space) : cut).trimEnd()}...`;
}

/// How the email names what was reported: the question itself when the
/// server knows its text, otherwise the kind of thing it was.
export function itemPhrase(contentType: string, label: string | null): string {
  if (label && label.trim()) return `the question "${truncate(label)}"`;
  return ITEM_NOUNS[contentType] ?? ITEM_NOUNS.other;
}

export type EmailInput = {
  status: string;
  contentType: string;
  label: string | null;
  publicReply: string | null;
};

/// The email for a closed report, or null when the status sends nothing.
/// Plain text only: no tracking, and no link but the site's address.
export function buildEmail(input: EmailInput): { subject: string; text: string } | null {
  const outcome = outcomeFor(input.status);
  if (!outcome) return null;
  const subject = outcome === "fixed"
    ? "Your Politiface report: fixed"
    : "Your Politiface report: checked";
  const verdict = outcome === "fixed"
    ? "We fixed it. Thanks for helping keep Politiface accurate."
    : "We checked it against the source and it is accurate as written.";
  const reply = (input.publicReply ?? "").trim();
  const lines = [
    "Hi,",
    "",
    `You reported a problem with ${itemPhrase(input.contentType, input.label)}.`,
    "",
    verdict,
  ];
  if (reply) lines.push("", "A note from the team:", reply);
  lines.push(
    "",
    "You got this email because you reported a problem in the Politiface app.",
    SITE_URL,
  );
  return { subject, text: lines.join("\n") };
}

export type NotifyClaim =
  | { send: false; reason: string }
  | {
    send: true;
    status: string;
    content_type: string;
    label: string | null;
    public_reply: string | null;
    email: string;
  };

/// Reads content_report_notify_claim's answer; anything unexpected means
/// "do not send".
export function parseNotifyClaim(raw: unknown): NotifyClaim {
  if (!raw || typeof raw !== "object") return { send: false, reason: "bad claim" };
  const r = raw as Record<string, unknown>;
  if (r.send !== true) {
    return { send: false, reason: typeof r.reason === "string" ? r.reason : "not sent" };
  }
  const email = typeof r.email === "string" ? r.email.trim() : "";
  if (!email.includes("@")) return { send: false, reason: "no email" };
  return {
    send: true,
    status: String(r.status ?? ""),
    content_type: String(r.content_type ?? "other"),
    label: typeof r.label === "string" ? r.label : null,
    public_reply: typeof r.public_reply === "string" ? r.public_reply : null,
    email,
  };
}

export type SmtpConfig = {
  host: string;
  port: number;
  user: string;
  pass: string;
  from: string;
};

/// SMTP settings from the function's secrets, or null when any required
/// one is missing. Port 465 (implicit TLS) by default: Supabase Edge
/// Functions cannot open outbound connections on ports 25 or 587.
export function smtpConfig(env: (name: string) => string | undefined): SmtpConfig | null {
  const host = env("SMTP_HOST")?.trim();
  const user = env("SMTP_USER")?.trim();
  const pass = env("SMTP_PASS");
  if (!host || !user || !pass) return null;
  const port = Number(env("SMTP_PORT") ?? "465") || 465;
  const from = env("SMTP_FROM")?.trim() || "noreply@politiface.app";
  return { host, port, user, pass, from };
}
