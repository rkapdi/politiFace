// The Pulse proxy: near-real-time congress.gov data for the client feed.
//
// The congress.gov API key lives ONLY here (function secret). Responses
// are cached in app.pulse_cache for 5 minutes so the whole install base
// costs a few dozen upstream requests per hour, far under the rate
// limit. Public government data; requires only the anon key like any
// function call.
//
// GET -> { fetched_at, bills: [{bill, title, action_date, action, url,
//          congress, sponsor_bioguide?, sponsor_name?}] }
//   The sponsor is looked up only for bills whose latest action is more
//   than a routine step (at most SPONSOR_LOOKUPS new ones per refresh),
//   and is carried forward from the previous cache, so it costs a few
//   extra upstream requests per refresh at most.
// GET ?feed=people -> { fetched_at, people: [{guid, kind, title, person,
//          office, url, published_at, major}] }
//   Things that happened to a person: a nominee confirmed, rejected or
//   withdrawn (congress.gov nominations), House impeachment resolutions
//   (read off the bill list above), and items an admin published at the
//   breaking desk (reported: true, with an optional detail). Rules in
//   ../_shared/people.ts.
//   Cached under 'people_events' for PEOPLE_TTL_MS.
// GET ?bill=<congress>/<type>/<number> ->
//   { fetched_at, summary: {text, version, date, truncated} | null }
//   Per-bill CRS summary (public domain, Congressional Research
//   Service), cached 24h under key 'summary:<congress>/<type>/<number>'.

import { createClient, SupabaseClient } from "jsr:@supabase/supabase-js@2";
import {
  deskEvents,
  mergeEvents,
  peopleEvents,
  type PersonEvent,
} from "../_shared/people.ts";

// The alert poller runs every 5 minutes; the caches match it, so a poll
// always sees data at most one interval old.
const TTL_MS = 5 * 60 * 1000;
const PEOPLE_TTL_MS = 5 * 60 * 1000;
const PEOPLE_LIMIT = 40;
const SUMMARY_TTL_MS = 24 * 60 * 60 * 1000;
const SUMMARY_LIMIT = 2500;
const BILL_PARAM_RE = /^\d{2,3}\/[a-z]{1,7}\/\d{1,6}$/;

const SLUGS: Record<string, string> = {
  HR: "house-bill",
  S: "senate-bill",
  HJRES: "house-joint-resolution",
  SJRES: "senate-joint-resolution",
  HCONRES: "house-concurrent-resolution",
  SCONRES: "senate-concurrent-resolution",
  HRES: "house-resolution",
  SRES: "senate-resolution",
};

const SPONSOR_LOOKUPS = 12;

// Routine procedural steps. Mirrors _routineBillAction in the app's
// pulse_live_service.dart: only bills past these get a sponsor lookup,
// because only those can lead the app's Today screen.
const ROUTINE_ACTION_RE = new RegExp(
  "^introduced in " +
    "|referred to " +
    "|^sponsor introductory remarks" +
    "|^placed on " +
    "|hearings held" +
    "|mark-up session held" +
    "|^forwarded by subcommittee" +
    "|^received in the " +
    "|^held at the desk" +
    "|^message on " +
    "|^star print" +
    "|^cloture motion .* presented" +
    "|^motion to proceed",
);

function isMeaningfulAction(action: string): boolean {
  const text = action.trim().toLowerCase();
  return text.length > 0 && !ROUTINE_ACTION_RE.test(text);
}

type Sponsor = { sponsor_bioguide: string; sponsor_name: string };

// One bill's first sponsor, or null. Never throws: a failed lookup only
// means the app shows that story without a portrait.
async function fetchSponsor(
  key: string,
  congress: number,
  type: string,
  number: string,
): Promise<Sponsor | null> {
  try {
    const res = await fetch(
      `https://api.congress.gov/v3/bill/${congress}/${type.toLowerCase()}` +
        `/${number}?api_key=${key}&format=json`,
    );
    if (!res.ok) return null;
    const data = await res.json();
    const first = (data?.bill?.sponsors ?? [])[0] as
      | Record<string, unknown>
      | undefined;
    const id = first?.bioguideId;
    if (typeof id !== "string" || id.length === 0) return null;
    const name = [first?.firstName, first?.lastName]
      .filter((p) => typeof p === "string" && p.length > 0)
      .join(" ");
    return { sponsor_bioguide: id, sponsor_name: name };
  } catch (_) {
    return null;
  }
}

function webUrl(congress: number, type: string, number: string): string {
  const slug = SLUGS[type?.toUpperCase()] ?? type?.toLowerCase();
  return `https://www.congress.gov/bill/${congress}th-congress/${slug}/${number}`;
}

// CRS summary HTML to plain text with paragraph breaks preserved.
function stripHtml(html: string): string {
  const text = html
    .replace(/<br\s*\/?\s*>/gi, "\n")
    .replace(/<\/(p|li|ul|ol)>/gi, "\n\n")
    .replace(/<[^>]+>/g, "")
    .replace(/&nbsp;/g, " ")
    .replace(/&amp;/g, "&")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&#39;/g, "'")
    .replace(/&quot;/g, '"');
  return text
    .replace(/[ \t]+/g, " ")
    .replace(/ ?\n ?/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
}

// Cap at a paragraph break (fallback: sentence) before `limit`. Mirrors
// cap_summary in scripts/fetch_recent_bills.py.
function capSummary(
  text: string,
  limit = SUMMARY_LIMIT,
): [string, boolean] {
  if (text.length <= limit) return [text, false];
  let cut = text.lastIndexOf("\n\n", limit);
  if (cut <= Math.floor(limit / 2)) {
    const sentence = text.slice(0, limit).lastIndexOf(". ");
    cut = sentence === -1 ? limit : sentence + 1;
  }
  return [text.slice(0, cut).trimEnd(), true];
}

type SummaryPayload = {
  text: string;
  version: string;
  date: string;
  truncated: boolean;
};

// pulse_cache.payload is NOT NULL, so a bill known to have no summary is
// cached as {} and normalized back to null here.
function toSummary(payload: unknown): SummaryPayload | null {
  if (
    payload && typeof payload === "object" &&
    typeof (payload as SummaryPayload).text === "string" &&
    (payload as SummaryPayload).text.length > 0
  ) {
    return payload as SummaryPayload;
  }
  return null;
}

async function serveSummary(
  admin: SupabaseClient,
  billParam: string,
): Promise<Response> {
  if (!BILL_PARAM_RE.test(billParam)) {
    return Response.json({ error: "bad bill" }, { status: 400 });
  }
  const cacheKey = `summary:${billParam}`;

  const { data: cached } = await admin
    .from("pulse_cache")
    .select("payload, fetched_at")
    .eq("key", cacheKey)
    .maybeSingle();

  if (
    cached &&
    Date.now() - new Date(cached.fetched_at).getTime() < SUMMARY_TTL_MS
  ) {
    return Response.json({
      fetched_at: cached.fetched_at,
      summary: toSummary(cached.payload),
    });
  }

  const key = Deno.env.get("CONGRESS_GOV_API_KEY");
  if (!key) {
    // Not configured: serve stale cache if any, else null.
    return Response.json({
      fetched_at: cached?.fetched_at ?? null,
      summary: toSummary(cached?.payload),
    });
  }

  try {
    const res = await fetch(
      `https://api.congress.gov/v3/bill/${billParam}/summaries` +
        `?api_key=${key}&format=json`,
    );
    if (!res.ok) throw new Error(`congress.gov ${res.status}`);
    const data = await res.json();
    const docs = (data.summaries ?? []) as Record<string, unknown>[];

    let payload: SummaryPayload | Record<string, never> = {};
    if (docs.length > 0) {
      const newest = docs.reduce((a, b) =>
        String(a.updateDate ?? a.actionDate ?? "") >=
            String(b.updateDate ?? b.actionDate ?? "")
          ? a
          : b
      );
      const [text, truncated] = capSummary(
        stripHtml(String(newest.text ?? "")),
      );
      if (text) {
        payload = {
          text,
          version: String(newest.actionDesc ?? ""),
          date: String(newest.actionDate ?? ""),
          truncated,
        };
      }
    }

    const fetchedAt = new Date().toISOString();
    await admin.from("pulse_cache").upsert({
      key: cacheKey,
      payload,
      fetched_at: fetchedAt,
    });
    // Housekeeping: drop summary rows nobody has refreshed in two weeks
    // so per-bill caching stays bounded.
    await admin
      .from("pulse_cache")
      .delete()
      .like("key", "summary:%")
      .lt(
        "fetched_at",
        new Date(Date.now() - 14 * 24 * 60 * 60 * 1000).toISOString(),
      );
    return Response.json({
      fetched_at: fetchedAt,
      summary: toSummary(payload),
    });
  } catch (e) {
    console.error("pulse summary refresh failed", e);
    // Upstream down: stale beats empty.
    return Response.json({
      fetched_at: cached?.fetched_at ?? null,
      summary: toSummary(cached?.payload),
    });
  }
}

// Privileged (bypass-RLS) key. Prefer the new secret key (SB_SECRET_KEY);
// fall back to the injected legacy service_role so this deploys safely in
// any order relative to disabling legacy keys.
const SERVICE_KEY = Deno.env.get("SB_SECRET_KEY") ??
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

// People events. Two sources:
//   * official records (congress.gov nominations, plus impeachment
//     resolutions from the cached bill list), cached for PEOPLE_TTL_MS;
//   * the breaking desk (public.breaking_feed()), read fresh on every
//     request so a published or retracted item shows at once.
// Never throws: with no key or an upstream failure it serves the last good
// official list, or an empty one, with whatever the desk has.
async function servePeople(admin: SupabaseClient): Promise<Response> {
  const desk = async (): Promise<PersonEvent[]> => {
    const { data, error } = await admin.rpc("breaking_feed");
    if (error) {
      console.error("breaking_feed failed", error.message);
      return [];
    }
    return deskEvents(data);
  };
  const respond = async (official: unknown, fetchedAt: string | null) =>
    Response.json({
      fetched_at: fetchedAt,
      people: mergeEvents(
        await desk(),
        Array.isArray(official) ? (official as PersonEvent[]) : [],
      ).slice(0, PEOPLE_LIMIT),
    });

  const { data: cached } = await admin
    .from("pulse_cache")
    .select("payload, fetched_at")
    .eq("key", "people_events")
    .maybeSingle();
  const stale = () => respond(cached?.payload ?? [], cached?.fetched_at ?? null);
  if (
    cached &&
    Date.now() - new Date(cached.fetched_at).getTime() < PEOPLE_TTL_MS
  ) {
    return stale();
  }
  const key = Deno.env.get("CONGRESS_GOV_API_KEY");
  if (!key) return stale();

  try {
    const res = await fetch(
      `https://api.congress.gov/v3/nomination?api_key=${key}` +
        "&format=json&limit=100",
    );
    if (!res.ok) throw new Error(`congress.gov nominations ${res.status}`);
    const data = await res.json();
    // Impeachment resolutions come from whatever bill list is cached; the
    // bills branch keeps that fresh on its own schedule.
    const { data: bills } = await admin
      .from("pulse_cache")
      .select("payload")
      .eq("key", "bills")
      .maybeSingle();
    const official = peopleEvents(data.nominations ?? [], bills?.payload ?? [])
      .slice(0, PEOPLE_LIMIT);
    const fetchedAt = new Date().toISOString();
    // Only the official part is cached: desk items must never be stale.
    await admin.from("pulse_cache").upsert({
      key: "people_events",
      payload: official,
      fetched_at: fetchedAt,
    });
    return respond(official, fetchedAt);
  } catch (e) {
    console.error("people refresh failed", e);
    return stale();
  }
}

Deno.serve(async (req) => {
  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    SERVICE_KEY,
  );

  const url = new URL(req.url);
  const billParam = url.searchParams.get("bill");
  if (billParam !== null) return serveSummary(admin, billParam);

  // Presidential actions lane: served straight from the cache, which the
  // push-washington poller refreshes every 15 minutes from the White
  // House feed. This function never fetches whitehouse.gov itself.
  if (url.searchParams.get("feed") === "actions") {
    const { data: acts } = await admin
      .from("pulse_cache")
      .select("payload, fetched_at")
      .eq("key", "presidential_actions")
      .maybeSingle();
    return Response.json({
      fetched_at: acts?.fetched_at ?? null,
      actions: acts?.payload ?? [],
    });
  }

  if (url.searchParams.get("feed") === "people") return servePeople(admin);

  const { data: cached } = await admin
    .from("pulse_cache")
    .select("payload, fetched_at")
    .eq("key", "bills")
    .maybeSingle();

  if (
    cached &&
    Date.now() - new Date(cached.fetched_at).getTime() < TTL_MS
  ) {
    return Response.json({
      fetched_at: cached.fetched_at,
      bills: cached.payload,
    });
  }

  const key = Deno.env.get("CONGRESS_GOV_API_KEY");
  if (!key) {
    // Not configured: serve stale cache if any, else empty.
    return Response.json({
      fetched_at: cached?.fetched_at ?? null,
      bills: cached?.payload ?? [],
    });
  }

  try {
    const res = await fetch(
      `https://api.congress.gov/v3/bill?api_key=${key}` +
        `&format=json&sort=updateDate+desc&limit=50`,
    );
    if (!res.ok) throw new Error(`congress.gov ${res.status}`);
    const data = await res.json();
    const bills = (data.bills ?? []).map((b: Record<string, unknown>) => {
      const action = (b.latestAction ?? {}) as Record<string, unknown>;
      return {
        bill: `${b.type} ${b.number}`,
        title: ((b.title as string) ?? "").trim(),
        action_date: action.actionDate ?? null,
        action: ((action.text as string) ?? "").trim(),
        url: webUrl(
          (b.congress as number) ?? 0,
          (b.type as string) ?? "",
          String(b.number ?? ""),
        ),
        congress: (b.congress as number) ?? null,
      };
    });

    // Sponsors: carried forward from the last cache, then looked up for
    // bills that have moved and do not have one yet.
    const known = new Map<string, Sponsor>();
    for (const old of (cached?.payload ?? []) as Record<string, unknown>[]) {
      if (typeof old.sponsor_bioguide === "string" && old.sponsor_bioguide) {
        known.set(`${old.congress}:${old.bill}`, {
          sponsor_bioguide: old.sponsor_bioguide,
          sponsor_name: (old.sponsor_name as string) ?? "",
        });
      }
    }
    let lookups = 0;
    await Promise.all(
      bills.map(async (b: Record<string, unknown>) => {
        const id = `${b.congress}:${b.bill}`;
        let sponsor = known.get(id) ?? null;
        if (
          sponsor === null &&
          b.congress !== null &&
          isMeaningfulAction((b.action as string) ?? "") &&
          lookups < SPONSOR_LOOKUPS
        ) {
          lookups++;
          const [type, number] = (b.bill as string).split(" ");
          sponsor = await fetchSponsor(key, b.congress as number, type, number);
        }
        if (sponsor !== null) Object.assign(b, sponsor);
      }),
    );

    const fetchedAt = new Date().toISOString();
    await admin.from("pulse_cache").upsert({
      key: "bills",
      payload: bills,
      fetched_at: fetchedAt,
    });
    return Response.json({ fetched_at: fetchedAt, bills });
  } catch (e) {
    console.error("pulse refresh failed", e);
    // Upstream down: stale beats empty.
    return Response.json({
      fetched_at: cached?.fetched_at ?? null,
      bills: cached?.payload ?? [],
    });
  }
});
