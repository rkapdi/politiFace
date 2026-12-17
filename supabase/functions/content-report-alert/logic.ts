// Pure logic for content-report-alert: no network, no env, no database.
// Tested by logic_test.ts with `deno test`.

export { authorize } from "../push-washington/logic.ts";

/// How each content type reads at the start of the push body.
export const TYPE_LABELS: Record<string, string> = {
  question: "Question",
  explanation: "Explanation",
  pulse_story: "Pulse story",
  executive_order: "Executive order",
  bill: "Bill",
  member: "Member profile",
  vocabulary: "Vocabulary",
  daily_five: "Today's 5",
  duel_card: "Duel card",
  other: "Content",
};

/// The reasons, in the words the student picked (lower case after the colon).
export const REASON_LABELS: Record<string, string> = {
  wrong_fact: "wrong fact",
  outdated: "out of date",
  wrong_answer: "wrong answer marked correct",
  source_mismatch: "source does not back it up",
  unclear: "typo or unclear",
  one_sided: "seems one-sided",
  other: "something else",
};

export const ALERT_TITLE = "Content report";
export const THREAD_ID = "content-reports";

/// What content_report_alert_claim returns.
export type Claim =
  | { send: false; reason: string }
  | {
    send: true;
    content_type: string;
    content_id: string;
    reason: string;
    surface: string | null;
    open_reporters: number;
    tokens: string[];
  };

/// Reads the RPC's answer defensively: anything unexpected means "do not send".
export function parseClaim(raw: unknown): Claim {
  if (!raw || typeof raw !== "object") return { send: false, reason: "bad claim" };
  const r = raw as Record<string, unknown>;
  if (r.send !== true) {
    return { send: false, reason: typeof r.reason === "string" ? r.reason : "not sent" };
  }
  const tokens = Array.isArray(r.tokens)
    ? r.tokens.filter((t): t is string => typeof t === "string" && t.length > 0)
    : [];
  return {
    send: true,
    content_type: String(r.content_type ?? "other"),
    content_id: String(r.content_id ?? ""),
    reason: String(r.reason ?? "other"),
    surface: typeof r.surface === "string" ? r.surface : null,
    open_reporters: Number(r.open_reporters ?? 1) || 1,
    tokens,
  };
}

/// "Question: wrong answer marked correct", plus how many people when more
/// than one has reported the item. Never the student's note: a push shows
/// on a lock screen.
export function alertBody(contentType: string, reason: string, reporters = 1): string {
  const type = TYPE_LABELS[contentType] ?? TYPE_LABELS.other;
  const why = REASON_LABELS[reason] ?? REASON_LABELS.other;
  const people = reporters > 1 ? ` (${reporters} people)` : "";
  return `${type}: ${why}${people}`;
}

/// A stable apns-collapse-id per item, so a later alert about the same item
/// replaces the earlier one on the phone. Within APNs' 64-byte limit.
export async function collapseIdFor(contentType: string, contentId: string): Promise<string> {
  const bytes = new TextEncoder().encode(`${contentType}\n${contentId}`);
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
  const hex = [...digest].map((b) => b.toString(16).padStart(2, "0")).join("");
  return `cr-${hex.slice(0, 40)}`;
}

/// The APNs request for one admin device.
export function alertRequest(
  topic: string,
  jwt: string,
  body: string,
  collapseId: string,
): { headers: Record<string, string>; body: string } {
  return {
    headers: {
      "authorization": `bearer ${jwt}`,
      "apns-topic": topic,
      "apns-push-type": "alert",
      "apns-priority": "10",
      "apns-collapse-id": collapseId,
    },
    body: JSON.stringify({
      aps: {
        alert: { title: ALERT_TITLE, body },
        sound: "default",
        "thread-id": THREAD_ID,
      },
      category: "content_report",
    }),
  };
}

/// The report id from the trigger's request body, or null.
export function reportIdFrom(body: unknown): string | null {
  if (!body || typeof body !== "object") return null;
  const id = (body as Record<string, unknown>).report_id;
  return typeof id === "string" &&
      /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id)
    ? id
    : null;
}
