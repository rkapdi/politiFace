// People events: things that happen to a PERSON in Washington, as opposed
// to a document. A nominee is confirmed or withdrawn; the House votes on an
// impeachment resolution.
//
// Pure: no network, no env, no database. pulse/index.ts feeds it what congress.gov
// returned and serves the result; push-washington alerts on it. Tested by
// people_test.ts (`deno test supabase/functions/_shared/people_test.ts`).
//
// The rule that matters most here is accuracy over speed. Every event is
// read off an official record, and the wording says exactly what the
// record says: a resolution that was only INTRODUCED is never reported as
// an impeachment, and a motion to table that was "agreed to" is reported
// as the resolution being set aside, not adopted.

export type PersonEvent = {
  /// Stable id: one per record and outcome, so it alerts at most once.
  guid: string;
  kind:
    | "confirmed"
    | "rejected"
    | "withdrawn"
    | "impeached"
    | "impeachment_tabled"
    | "impeachment_introduced"
    // Published by an editor at the breaking desk, not read off a record.
    | "removed"
    | "resigned"
    | "appointed"
    | "died"
    | "other";
  /// The headline, a full plain sentence.
  title: string;
  person: string;
  office: string;
  /// The official record.
  url: string;
  /// ISO timestamp of when the record changed.
  published_at: string;
  /// Whether this is worth a notification. Everything else only appears
  /// in the feed.
  major: boolean;
  /// True for an item an editor published at the breaking desk. Its url is
  /// the source the editor cited, not an official record.
  reported?: boolean;
  /// A sentence or two of context from the editor, when given.
  detail?: string;
};

const DESK_KINDS = new Set(["removed", "resigned", "appointed", "died", "other"]);

/// Reads the rows public.breaking_feed() returned. They are written by
/// admins through a checked RPC, but anything malformed is still dropped
/// rather than trusted.
export function deskEvents(raw: unknown): PersonEvent[] {
  if (!Array.isArray(raw)) return [];
  const out: PersonEvent[] = [];
  for (const r of raw) {
    if (!r || typeof r !== "object") continue;
    const o = r as Record<string, unknown>;
    const guid = typeof o.guid === "string" ? o.guid : "";
    const title = typeof o.title === "string" ? o.title.trim() : "";
    const kind = typeof o.kind === "string" ? o.kind : "";
    const url = typeof o.url === "string" ? o.url : "";
    if (!guid.startsWith("people:desk:") || !title || !DESK_KINDS.has(kind)) {
      continue;
    }
    if (!url.startsWith("https://")) continue;
    out.push({
      guid,
      kind: kind as PersonEvent["kind"],
      title,
      person: "",
      office: "",
      url,
      published_at: typeof o.published_at === "string" ? o.published_at : "",
      major: o.major === true,
      reported: true,
      ...(typeof o.detail === "string" && o.detail.trim()
        ? { detail: o.detail.trim() }
        : {}),
    });
  }
  return out;
}

// Offices whose holders a civics student is expected to know: the Cabinet,
// the heads of the main agencies, the Supreme Court, the Federal Reserve
// chair. A confirmation outside this list is real but not breaking.
const MAJOR_OFFICE = new RegExp(
  "^(" +
    "Secretary of (State|the Treasury|Defense|War|the Interior|Agriculture|" +
    "Commerce|Labor|Health and Human Services|" +
    "Housing and Urban Development|Transportation|Energy|Education|" +
    "Veterans Affairs|Homeland Security|the Army|the Navy|the Air Force)" +
    "|(Deputy )?Attorney General" +
    "|Solicitor General" +
    "|Director of National Intelligence" +
    "|Director of the Central Intelligence Agency" +
    "|Director of the Federal Bureau of Investigation" +
    "|Director of the Office of Management and Budget" +
    "|Administrator of the Environmental Protection Agency" +
    "|United States Trade Representative" +
    "|Chairman of the Board of Governors of the Federal Reserve System" +
    "|Chairman of the Joint Chiefs of Staff" +
    "|(Chief|Associate) Justice of the (Supreme Court of the )?United States" +
    "|(Representative|Ambassador)[^,]* to the United Nations" +
    ")\\b",
  "i",
);

export function isMajorOffice(office: string): boolean {
  return MAJOR_OFFICE.test(office.trim());
}

/// "Kara Frederick, of California, to be Ambassador Extraordinary and
/// Plenipotentiary of the United States of America to the Plurinational
/// State of Bolivia." becomes a person and an office. Null when the text
/// is not one person's nomination (a list of officers, for example).
export function parseNominee(
  description: string,
): { person: string; office: string } | null {
  const text = description.replace(/\s+/g, " ").trim();
  const m = text.match(/^(.+?), of (?:the )?[A-Z][A-Za-z .]+?, to be (.+)$/);
  if (!m) return null;
  const person = m[1].trim();
  // A real name is short and has no digits; a list of officers does not
  // fit this shape.
  if (person.length > 60 || /\d/.test(person)) return null;
  let office = m[2]
    // What comes after the office itself: who is being replaced, the term,
    // a bracketed note.
    .replace(/,? vice .*$/i, "")
    .replace(/,? for (a|the) (term|remainder).*$/i, "")
    .replace(/\s*\((Re)?appointment\)\s*$/i, "")
    .replace(/[.\s]+$/, "")
    .trim();
  office = office
    .replace(
      /^Ambassador Extraordinary and Plenipotentiary of the United States of America to /i,
      "Ambassador to ",
    )
    .replace(/^an? /i, "");
  return office ? { person, office } : null;
}

type Nomination = {
  congress?: number;
  number?: number;
  partNumber?: string | number;
  citation?: string;
  description?: string;
  nominationType?: { isCivilian?: boolean; isMilitary?: boolean };
  latestAction?: { actionDate?: string; text?: string };
  updateDate?: string;
};

function nominationUrl(n: Nomination): string {
  const part = n.partNumber && `${n.partNumber}` !== "00"
    ? `/${n.partNumber}`
    : "";
  return `https://www.congress.gov/nomination/${n.congress}th-congress/` +
    `${n.number}${part}`;
}

/// What the Senate, or the President, did with a nomination. Null for
/// anything that is not an outcome (received, referred, reported, placed
/// on the calendar, returned at the end of a session).
export function nominationOutcome(
  action: string,
): "confirmed" | "rejected" | "withdrawn" | null {
  const a = action.trim().toLowerCase();
  if (a.startsWith("confirmed by the senate")) return "confirmed";
  if (a.startsWith("rejected by the senate")) return "rejected";
  if (a.includes("withdrawal of nomination")) return "withdrawn";
  return null;
}

/// People events from congress.gov's nominations list.
export function nominationEvents(raw: unknown): PersonEvent[] {
  if (!Array.isArray(raw)) return [];
  const out: PersonEvent[] = [];
  for (const r of raw) {
    if (!r || typeof r !== "object") continue;
    const n = r as Nomination;
    if (n.nominationType?.isMilitary) continue;
    if (!n.congress || !n.number) continue;
    const outcome = nominationOutcome(n.latestAction?.text ?? "");
    if (!outcome) continue;
    const who = parseNominee(n.description ?? "");
    if (!who) continue;
    const title = outcome === "confirmed"
      ? `The Senate confirmed ${who.person} as ${who.office}.`
      : outcome === "rejected"
      ? `The Senate rejected ${who.person} for ${who.office}.`
      : `The nomination of ${who.person} for ${who.office} was withdrawn.`;
    out.push({
      guid: `people:pn:${n.congress}:${n.citation ?? n.number}:${outcome}`,
      kind: outcome,
      title,
      person: who.person,
      office: who.office,
      url: nominationUrl(n),
      published_at: isoTime(n.updateDate, n.latestAction?.actionDate),
      major: isMajorOffice(who.office),
    });
  }
  return out;
}

type Bill = {
  bill?: string;
  title?: string;
  action?: string | null;
  action_date?: string | null;
  url?: string;
  congress?: number | null;
};

/// What stage an impeachment resolution's latest action shows.
export function impeachmentStage(
  action: string,
): "impeached" | "impeachment_tabled" | "impeachment_introduced" {
  const a = action.toLowerCase();
  // Tabling is decided by a vote that is itself "agreed to"; it kills the
  // resolution. Check it first.
  if (a.includes("table") && a.includes("agreed to")) {
    return "impeachment_tabled";
  }
  if (a.includes("on agreeing to the resolution") && a.includes("agreed to")) {
    return "impeached";
  }
  return "impeachment_introduced";
}

/// People events from the bill feed: House resolutions titled
/// "Impeaching <person>, <office>, for ...".
export function impeachmentEvents(raw: unknown): PersonEvent[] {
  if (!Array.isArray(raw)) return [];
  const out: PersonEvent[] = [];
  for (const r of raw) {
    if (!r || typeof r !== "object") continue;
    const b = r as Bill;
    if (!/^HRES\b/i.test(b.bill ?? "")) continue;
    const m = (b.title ?? "").replace(/\s+/g, " ").match(
      /^Impeaching (.+?), (.+?),? for /i,
    );
    if (!m) continue;
    const person = m[1].trim();
    const office = m[2].trim();
    const stage = impeachmentStage(b.action ?? "");
    const title = stage === "impeached"
      ? `The House voted to impeach ${person}, ${office}.`
      : stage === "impeachment_tabled"
      ? `The House set aside a resolution to impeach ${person}, ${office}.`
      : `A resolution to impeach ${person}, ${office}, was introduced in ` +
        "the House. It has not been voted on.";
    out.push({
      guid: `people:impeach:${b.congress ?? 0}:${b.bill}:${stage}`,
      kind: stage,
      title,
      person,
      office,
      url: b.url ?? "",
      published_at: isoTime(undefined, b.action_date ?? undefined),
      // Only an actual vote to impeach is breaking. Resolutions are
      // introduced often and most go nowhere.
      major: stage === "impeached",
    });
  }
  return out;
}

/// A full ISO timestamp from an update time, else from a calendar date
/// (taken as noon UTC, so it lands on the right day everywhere in the US).
function isoTime(update?: string, day?: string): string {
  const t = update ? new Date(update) : null;
  if (t && !Number.isNaN(t.getTime())) return t.toISOString();
  if (day && /^\d{4}-\d{2}-\d{2}/.test(day)) {
    return `${day.slice(0, 10)}T12:00:00.000Z`;
  }
  return "";
}

/// Merges lists of people events: newest first, one per guid.
export function mergeEvents(...lists: PersonEvent[][]): PersonEvent[] {
  const seen = new Set<string>();
  return lists.flat()
    .filter((e) => {
      if (seen.has(e.guid)) return false;
      seen.add(e.guid);
      return true;
    })
    .sort((a, b) => b.published_at.localeCompare(a.published_at));
}

/// Every people event read off official records, newest first, one per
/// guid.
export function peopleEvents(
  nominations: unknown,
  bills: unknown,
): PersonEvent[] {
  const seen = new Set<string>();
  return [...nominationEvents(nominations), ...impeachmentEvents(bills)]
    .filter((e) => {
      if (seen.has(e.guid)) return false;
      seen.add(e.guid);
      return true;
    })
    .sort((a, b) => b.published_at.localeCompare(a.published_at));
}

/// One name on a White House "Nominations Sent to the Senate" notice.
export type Nominee = { person: string; office: string; withdrawn: boolean };

/// Reads a White House nominations notice (the HTML of its feed entry).
/// Each paragraph is one nominee, "Name, of State, to be Office, vice ...";
/// a "WITHDRAWAL(S) SENT TO THE SENATE" heading switches the rest of the
/// notice to withdrawals.
export function parseNominationNotice(html: string): Nominee[] {
  const out: Nominee[] = [];
  let withdrawn = false;
  for (const m of html.matchAll(/<p\b[^>]*>([\s\S]*?)<\/p>/gi)) {
    const text = m[1]
      .replace(/<[^>]+>/g, " ")
      .replace(/&nbsp;/g, " ")
      .replace(/&amp;/g, "&")
      .replace(/&#8217;|&rsquo;/g, "'")
      .replace(/\s+/g, " ")
      .trim();
    if (!text) continue;
    if (/^WITHDRAWALS? SENT TO THE SENATE/i.test(text)) {
      withdrawn = true;
      continue;
    }
    if (/^NOMINATIONS? SENT TO THE SENATE/i.test(text)) {
      withdrawn = false;
      continue;
    }
    // A withdrawal names the nomination and when it was first sent:
    // "..., which was sent to the Senate on January 13, 2031."
    const who = parseNominee(
      text.replace(/,? which was sent to the Senate on .*$/i, "."),
    );
    if (who) out.push({ ...who, withdrawn });
  }
  return out;
}

/// The headline for a nominations notice, and whether it is breaking.
/// The most senior office leads; the rest are counted. Null when the
/// notice names nobody the parser can read.
export function nominationNoticeHeadline(
  nominees: Nominee[],
): { title: string; major: boolean } | null {
  if (!nominees.length) return null;
  const lead = nominees.find((n) => isMajorOffice(n.office)) ?? nominees[0];
  const others = nominees.length - 1;
  const more = others === 0 ? "" : `, and ${others} more`;
  const title = lead.withdrawn
    ? `Nomination withdrawn: ${lead.person} for ${lead.office}${more}.`
    : `Nominated: ${lead.person} for ${lead.office}${more}.`;
  return { title, major: nominees.some((n) => isMajorOffice(n.office)) };
}
