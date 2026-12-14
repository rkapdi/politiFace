// deno test supabase/functions/_shared/people_test.ts
//
// No network and no credentials: only the pure rules in people.ts. The
// names and numbers below are invented.

import {
  deskEvents,
  impeachmentEvents,
  impeachmentStage,
  isMajorOffice,
  mergeEvents,
  nominationEvents,
  nominationNoticeHeadline,
  nominationOutcome,
  parseNominationNotice,
  parseNominee,
  peopleEvents,
} from "./people.ts";

function eq<T>(actual: T, expected: T, what: string) {
  const a = JSON.stringify(actual);
  const e = JSON.stringify(expected);
  if (a !== e) throw new Error(`${what}: expected ${e}, got ${a}`);
}

const nomination = (over: Record<string, unknown> = {}) => ({
  congress: 122,
  number: 345,
  citation: "PN345",
  description: "Pat Example, of Ohio, to be Secretary of Labor, vice Sam " +
    "Sample, resigned.",
  nominationType: { isCivilian: true, isMilitary: false },
  latestAction: {
    actionDate: "2031-03-03",
    text: "Confirmed by the Senate by Yea-Nay Vote. 52 - 47. Record Vote " +
      "Number: 88.",
  },
  updateDate: "2031-03-03T21:14:00Z",
  ...over,
});

Deno.test("a nominee's name and office are read from the description", () => {
  eq(
    parseNominee(
      "Kara Example, of California, to be Ambassador Extraordinary and " +
        "Plenipotentiary of the United States of America to the Republic " +
        "of Somewhere.",
    ),
    { person: "Kara Example", office: "Ambassador to the Republic of Somewhere" },
    "ambassador",
  );
  eq(
    parseNominee(
      "Lee Example, of the District of Columbia, to be a Member of the " +
        "Securities and Exchange Commission for a term expiring June 5, " +
        "2030, vice Jo Sample, term expired.",
    ),
    {
      person: "Lee Example",
      office: "Member of the Securities and Exchange Commission",
    },
    "term and predecessor dropped",
  );
  eq(
    parseNominee(
      "Ray Example, of New York, to be a Member of the Board of Directors " +
        "of the Corporation for Community Service. (Reappointment)",
    ),
    {
      person: "Ray Example",
      office:
        "Member of the Board of Directors of the Corporation for Community Service",
    },
    "reappointment note dropped",
  );
});

Deno.test("a list of officers is not one person's nomination", () => {
  eq(
    parseNominee("The following named officers for appointment in the Navy"),
    null,
    "no name",
  );
  eq(
    parseNominee("2031 nominations beginning with A and ending with Z"),
    null,
    "range",
  );
});

Deno.test("only an outcome counts, not a procedural step", () => {
  eq(nominationOutcome("Confirmed by the Senate by Voice Vote."), "confirmed", "voice");
  eq(
    nominationOutcome("Rejected by the Senate by Yea-Nay Vote. 48 - 51."),
    "rejected",
    "rejected",
  );
  eq(
    nominationOutcome(
      "Received message of withdrawal of nomination from the President.",
    ),
    "withdrawn",
    "withdrawn",
  );
  for (
    const step of [
      "Received in the Senate and referred to the Committee on Finance.",
      "Placed on Senate Executive Calendar. Calendar No. 123.",
      "Reported by Senator Example, Committee on Finance, without printed report.",
      "Returned to the President under the provisions of Senate Rule XXXI, paragraph 6.",
      "",
    ]
  ) {
    eq(nominationOutcome(step), null, step);
  }
});

Deno.test("a Cabinet confirmation is a major event, said plainly", () => {
  const [e] = nominationEvents([nomination()]);
  eq(e.kind, "confirmed", "kind");
  eq(e.title, "The Senate confirmed Pat Example as Secretary of Labor.", "title");
  eq(e.major, true, "major");
  eq(e.guid, "people:pn:122:PN345:confirmed", "guid");
  eq(e.url, "https://www.congress.gov/nomination/122th-congress/345", "url");
  eq(e.published_at, "2031-03-03T21:14:00.000Z", "time");
});

Deno.test("a lower office is recorded but is not breaking", () => {
  const [e] = nominationEvents([
    nomination({
      description:
        "Kim Example, of Texas, to be United States District Judge for the " +
        "Northern District of Texas, vice Alex Sample, retired.",
    }),
  ]);
  eq(e.major, false, "district judge");
  eq(isMajorOffice("Deputy Attorney General"), true, "deputy AG");
  eq(isMajorOffice("Associate Justice of the Supreme Court of the United States"), true, "justice");
  eq(isMajorOffice("Secretary of the Smithsonian Institution"), false, "not the Cabinet");
  eq(isMajorOffice("Under Secretary of State for Management"), false, "under secretary");
});

Deno.test("withdrawn and rejected nominations get their own wording", () => {
  const [w] = nominationEvents([
    nomination({
      latestAction: {
        actionDate: "2031-03-04",
        text: "Received message of withdrawal of nomination from the President.",
      },
    }),
  ]);
  eq(
    w.title,
    "The nomination of Pat Example for Secretary of Labor was withdrawn.",
    "withdrawn",
  );
  eq(w.guid, "people:pn:122:PN345:withdrawn", "a different id from confirmed");
  const [r] = nominationEvents([
    nomination({
      latestAction: { actionDate: "2031-03-04", text: "Rejected by the Senate by Yea-Nay Vote. 48 - 51." },
    }),
  ]);
  eq(r.title, "The Senate rejected Pat Example for Secretary of Labor.", "rejected");
});

Deno.test("military lists and procedural steps produce nothing", () => {
  eq(
    nominationEvents([
      nomination({ nominationType: { isCivilian: false, isMilitary: true } }),
      nomination({ latestAction: { text: "Placed on Senate Executive Calendar." } }),
      nomination({ description: "The following named officers" }),
      null,
      "junk",
    ]),
    [],
    "nothing",
  );
  eq(nominationEvents(undefined), [], "not a list");
});

const resolution = (action: string, over: Record<string, unknown> = {}) => ({
  bill: "HRES 77",
  title: "Impeaching Pat Example, Secretary of Labor, for high crimes and " +
    "misdemeanors.",
  action,
  action_date: "2031-03-05",
  url: "https://www.congress.gov/bill/122th-congress/house-resolution/77",
  congress: 122,
  ...over,
});

Deno.test("an introduced resolution is never reported as an impeachment", () => {
  const [e] = impeachmentEvents([
    resolution("Referred to the House Committee on the Judiciary."),
  ]);
  eq(e.kind, "impeachment_introduced", "kind");
  eq(e.major, false, "not breaking");
  eq(
    e.title,
    "A resolution to impeach Pat Example, Secretary of Labor, was " +
      "introduced in the House. It has not been voted on.",
    "says it has not been voted on",
  );
});

Deno.test("a motion to table that is agreed to is not an impeachment", () => {
  eq(
    impeachmentStage(
      "On motion to table the resolution Agreed to by the Yeas and Nays: 240 - 180.",
    ),
    "impeachment_tabled",
    "tabled",
  );
  const [e] = impeachmentEvents([
    resolution("On motion to table the resolution Agreed to by recorded vote: 240 - 180."),
  ]);
  eq(e.major, false, "not breaking");
  eq(
    e.title,
    "The House set aside a resolution to impeach Pat Example, Secretary of Labor.",
    "wording",
  );
});

Deno.test("a House vote to adopt the resolution is the impeachment", () => {
  const [e] = impeachmentEvents([
    resolution(
      "On agreeing to the resolution Agreed to by the Yeas and Nays: 220 - 210.",
    ),
  ]);
  eq(e.kind, "impeached", "kind");
  eq(e.major, true, "breaking");
  eq(e.title, "The House voted to impeach Pat Example, Secretary of Labor.", "title");
  eq(e.guid, "people:impeach:122:HRES 77:impeached", "guid");
  eq(e.published_at, "2031-03-05T12:00:00.000Z", "noon UTC on the action date");
});

Deno.test("only House resolutions titled Impeaching are read", () => {
  eq(
    impeachmentEvents([
      resolution("Referred.", { bill: "HR 77" }),
      resolution("Referred.", { title: "Condemning the impeachment of someone." }),
      resolution("Referred.", { title: "A bill about impeaching fruit, for flavor." }),
    ]).length,
    0,
    "nothing",
  );
});

Deno.test("events are merged newest first, one per id", () => {
  const events = peopleEvents(
    [nomination(), nomination()],
    [resolution("On agreeing to the resolution Agreed to by the Yeas and Nays: 220 - 210.")],
  );
  eq(events.map((e) => e.kind), ["impeached", "confirmed"], "order and dedupe");
});

const notice = `
<nav><p>Search</p></nav>
<p class="wp-block-paragraph">NOMINATIONS SENT TO THE SENATE:</p>
<p class="wp-block-paragraph">Kara Example, of California, to be Ambassador Extraordinary and Plenipotentiary of the United States of America to the Republic of Somewhere.</p>
<p class="wp-block-paragraph">Pat Example, of Ohio, to be Secretary of Labor, vice Sam Sample, resigned.</p>
<p class="wp-block-paragraph">WITHDRAWAL SENT TO THE SENATE:</p>
<p class="wp-block-paragraph">Lee Example, of Texas, to be United States Attorney for the District of Somewhere for the term of four years, vice Jo Sample, resigned, which was sent to the Senate on January 13, 2031.</p>
<p>The post Nominations and Withdrawals Sent to the Senate appeared first on The White House.</p>
`;

Deno.test("a nominations notice is read name by name", () => {
  eq(parseNominationNotice(notice), [
    {
      person: "Kara Example",
      office: "Ambassador to the Republic of Somewhere",
      withdrawn: false,
    },
    { person: "Pat Example", office: "Secretary of Labor", withdrawn: false },
    {
      person: "Lee Example",
      office: "United States Attorney for the District of Somewhere",
      withdrawn: true,
    },
  ], "nominees");
});

Deno.test("the most senior office leads the headline", () => {
  eq(
    nominationNoticeHeadline(parseNominationNotice(notice)),
    {
      title: "Nominated: Pat Example for Secretary of Labor, and 2 more.",
      major: true,
    },
    "cabinet first",
  );
  eq(
    nominationNoticeHeadline([
      { person: "Kim Example", office: "United States Marshal", withdrawn: false },
    ]),
    { title: "Nominated: Kim Example for United States Marshal.", major: false },
    "one, not major",
  );
  eq(
    nominationNoticeHeadline([
      { person: "Pat Example", office: "Secretary of Labor", withdrawn: true },
    ]),
    {
      title: "Nomination withdrawn: Pat Example for Secretary of Labor.",
      major: true,
    },
    "a withdrawn Cabinet pick is breaking",
  );
  eq(nominationNoticeHeadline([]), null, "nobody readable");
});

const deskRow = (over: Record<string, unknown> = {}) => ({
  guid: "people:desk:0b6f0a52-7c2e-4f58-9a55-1f3f3d2c9d10",
  kind: "resigned",
  title: "The Secretary of Examples resigned today.",
  detail: "She will leave at the end of the month.",
  person: "",
  office: "",
  url: "https://example.test/statement",
  published_at: "2031-03-06T15:02:11.000Z",
  major: true,
  reported: true,
  ...over,
});

Deno.test("an editor's item is read as a reported people event", () => {
  eq(deskEvents([deskRow()]), [{
    guid: "people:desk:0b6f0a52-7c2e-4f58-9a55-1f3f3d2c9d10",
    kind: "resigned",
    title: "The Secretary of Examples resigned today.",
    person: "",
    office: "",
    url: "https://example.test/statement",
    published_at: "2031-03-06T15:02:11.000Z",
    major: true,
    reported: true,
    detail: "She will leave at the end of the month.",
  }], "desk event");
  eq(deskEvents([deskRow({ major: false, detail: null })])[0].major, false, "feed only");
  eq("detail" in deskEvents([deskRow({ detail: " " })])[0], false, "blank detail dropped");
});

Deno.test("a malformed desk row is dropped, not trusted", () => {
  eq(
    deskEvents([
      deskRow({ guid: "people:pn:122:PN1:confirmed" }),
      deskRow({ kind: "confirmed" }),
      deskRow({ title: "  " }),
      deskRow({ url: "http://example.test/not-https" }),
      deskRow({ url: "javascript:alert(1)" }),
      null,
      "junk",
    ]),
    [],
    "nothing",
  );
  eq(deskEvents({ rows: [] }), [], "not a list");
});

Deno.test("desk items and record events merge newest first", () => {
  const merged = mergeEvents(
    nominationEvents([nomination()]),
    deskEvents([deskRow(), deskRow()]),
  );
  eq(merged.map((e) => e.kind), ["resigned", "confirmed"], "order and dedupe");
});
