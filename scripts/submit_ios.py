#!/usr/bin/env python3
"""Sends the TestFlight build to App Store review, but only after a person
has used that exact build on a real phone.

Run it through scripts/release-ios.sh:

    scripts/release-ios.sh --phone-check
    scripts/release-ios.sh --submit notes.txt [--gradual]

The proof comes from the server, not from anyone's word. One person must
have, on this version and build: signed in, on a real phone (simulators and
debug builds register for test notifications only), as a member of a class,
and then answered a question in a live session. 1.4.0 (42) could do none of
these, and every automated test had passed.

--gradual releases to everyone over 7 days, and can be paused in App Store
Connect if something is wrong.
"""
from __future__ import annotations

import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
STEPS = [
    ("signed_in", "signed in on this build"),
    ("real_phone", "on a real phone, with notifications allowed"),
    ("in_class", "as a member of a class"),
    ("answered_live", "and answered a question in a live session"),
]
PROOF = """
with seen as (
  select user_id, min(created_at) as first_at from app.ops_events
   where kind = 'app_seen' and client = 'ios' and app_version = '{version}'
     and user_id is not null
   group by user_id
), person as (
  select
    exists (select 1 from public.push_tokens t where t.user_id = s.user_id
             and t.environment = 'production'
             and t.updated_at > s.first_at - interval '10 minutes') as phone,
    exists (select 1 from public.cohort_members m
             where m.user_id = s.user_id) as class,
    exists (select 1 from public.live_answers a where a.user_id = s.user_id
             and a.created_at > s.first_at) as live
  from seen s
)
select count(*)::int as signed_in,
       (count(*) filter (where phone))::int as real_phone,
       (count(*) filter (where phone and class))::int as in_class,
       (count(*) filter (where phone and class and live))::int as answered_live
  from person
"""


def version() -> tuple:
    text = (ROOT / "app/pubspec.yaml").read_text()
    return re.search(r"^version: *(\d+\.\d+\.\d+)\+(\d+)\s*$", text, re.M).groups()


def ask_server(name: str, build: str) -> dict:
    """Counts only, and the server is told to refuse anything but reading."""
    ref = re.match(r"https://([a-z0-9]+)\.supabase\.co$", os.environ["SUPABASE_URL"])[1]
    with tempfile.TemporaryDirectory() as d:
        base = pathlib.Path(d) / "supabase"
        (base / ".temp").mkdir(parents=True)
        (base / "config.toml").write_text('project_id = "phone-check"\n')
        (base / ".temp/project-ref").write_text(ref)
        sql = pathlib.Path(d) / "proof.sql"
        sql.write_text(PROOF.format(version=f"{name} ({build})"))
        p = subprocess.run(["supabase", "db", "query", "--remote", "--read-only", "--workdir", d,
                            "-o", "json", "-f", str(sql)], capture_output=True, text=True)
    found = re.search(r"\{.*\}", p.stdout, re.S)
    rows = json.loads(found[0]).get("rows") if found else None
    if p.returncode or not rows:
        sys.exit(f"submit-ios: could not ask the server:\n{p.stdout}{p.stderr}")
    return rows[0]


def phone_check(name: str, build: str, ask=ask_server) -> bool:
    row = ask(name, build)
    print(f"Has a person used {name} ({build}) on a real phone?")
    for key, what in STEPS:
        print(f"  {'yes' if row[key] else 'NO ':3}  {what}")
    return all(row[key] for key, _ in STEPS)


class Apple:
    def __init__(self):
        import jwt  # PyJWT
        key = pathlib.Path.home() / f".appstoreconnect/private_keys/AuthKey_{os.environ['ASC_KEY_ID']}.p8"
        now = int(time.time())
        self._token = jwt.encode(
            {"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
            key.read_text(), algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"]})

    def __call__(self, method: str, path: str, data=None) -> dict:
        request = urllib.request.Request(
            "https://api.appstoreconnect.apple.com/v1/" + path, method=method,
            data=json.dumps({"data": data}).encode() if data else None,
            headers={"Authorization": f"Bearer {self._token}", "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(request) as r:
                body = r.read()
        except urllib.error.HTTPError as e:
            sys.exit(f"submit-ios: Apple refused {method} {path}: {e.code}\n{e.read().decode()}")
        return json.loads(body) if body else {}


def link(kind: str, id_: str) -> dict:
    return {"data": {"type": kind, "id": id_}}


def submit(name: str, build: str, notes: str, gradual: bool, apple) -> None:
    app = os.environ["ASC_APP_ID"]
    builds = apple("GET", f"builds?filter[app]={app}&filter[version]={build}"
                          f"&filter[preReleaseVersion.version]={name}")["data"]
    if len(builds) != 1 or builds[0]["attributes"]["processingState"] != "VALID":
        sys.exit(f"submit-ios: {name} ({build}) is not ready in App Store Connect")
    found = apple("GET", f"apps/{app}/appStoreVersions?filter[versionString]={name}&filter[platform]=IOS")["data"]
    if found:
        state = found[0]["attributes"]["appVersionState"]
        if state not in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED"):
            sys.exit(f"submit-ios: version {name} is already {state}")
        page = found[0]["id"]
    else:
        page = apple("POST", "appStoreVersions", {
            "type": "appStoreVersions",
            "attributes": {"platform": "IOS", "versionString": name, "releaseType": "AFTER_APPROVAL"},
            "relationships": {"app": link("apps", app)}})["data"]["id"]
    apple("PATCH", f"appStoreVersions/{page}/relationships/build",
          link("builds", builds[0]["id"])["data"])
    for text in apple("GET", f"appStoreVersions/{page}/appStoreVersionLocalizations")["data"]:
        apple("PATCH", f"appStoreVersionLocalizations/{text['id']}", {
            "type": "appStoreVersionLocalizations", "id": text["id"], "attributes": {"whatsNew": notes}})
    if gradual:
        apple("POST", "appStoreVersionPhasedReleases", {
            "type": "appStoreVersionPhasedReleases", "attributes": {"phasedReleaseState": "INACTIVE"},
            "relationships": {"appStoreVersion": link("appStoreVersions", page)}})
    review = apple("POST", "reviewSubmissions", {
        "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
        "relationships": {"app": link("apps", app)}})["data"]["id"]
    apple("POST", "reviewSubmissionItems", {
        "type": "reviewSubmissionItems", "relationships": {
            "reviewSubmission": link("reviewSubmissions", review),
            "appStoreVersion": link("appStoreVersions", page)}})
    apple("PATCH", f"reviewSubmissions/{review}", {
        "type": "reviewSubmissions", "id": review, "attributes": {"submitted": True}})
    print(f"Sent {name} ({build}) to App Store review"
          + (", releasing over 7 days once approved." if gradual else "."))


def main(args: list, ask=ask_server, apple=None) -> int:
    name, build = version()
    if args == ["--phone-check"]:
        return 0 if phone_check(name, build, ask) else 1
    gradual = "--gradual" in args
    rest = [a for a in args if a != "--gradual"]
    if len(rest) != 2 or rest[0] != "--submit":
        print(__doc__, file=sys.stderr)
        return 2
    notes = pathlib.Path(rest[1]).read_text().strip()
    if not notes:
        sys.exit("submit-ios: the What's New text is empty")
    if not phone_check(name, build, ask):
        print("submit-ios: NOT sent. Do the missing steps on a phone with the TestFlight build, then try again.",
              file=sys.stderr)
        return 1
    submit(name, build, notes, gradual, apple or Apple())
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
