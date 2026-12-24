#!/usr/bin/env python3
"""Fails when a change makes the tests weaker than they were.

    scripts/check_tests_kept.py <base commit> [<head commit>]

A failing test can be "fixed" by fixing the app, or by deleting, skipping or
softening the test. This stops the second kind from going in quietly. It
fails when, compared with the base:

  - a test is gone (renamed counts as gone, moved to another file does not)
  - a test file has fewer checks (expect, or raise exception in SQL)
  - something is newly skipped, or a run is limited to one test
  - a workflow step is newly allowed to fail
  - a file that decides what must pass was changed

When a change like that is right, the owner adds the label
"tests changed on purpose" to the pull request. Agents never add it.
"""
from __future__ import annotations

import collections
import re
import subprocess
import sys

TESTS = re.compile(r"^(app/(test|test_e2e|integration_test)/.*\.dart|supabase/tests/.*"
                   r"|web/.*\.(test|spec)\.[jt]sx?|scripts/tests/.*\.py)$")
NAME = re.compile(r"""\b(?:test|testWidgets|it)\(\s*(?:'((?:\\.|[^'\\])*)'|"((?:\\.|[^"\\])*)")""")
PY_NAME = re.compile(r"^\s*def (test\w*)\(", re.M)
CHECK = re.compile(r"\bexpect(?:Later)?\(|\bfail\(|raise exception|\bassert\b", re.I)
SKIPPED = re.compile(r"\bskip:|@Skip\(|\bmarkTestSkipped\(|\b(?:it|test|describe)\.(?:skip|only|todo)\b"
                     r"|\bx(?:it|describe)\(|\bsolo:\s*true|@unittest\.skip")
MAY_FAIL = re.compile(r"continue-on-error:\s*true|\|\|\s*true\b")
DECIDES = {".github/workflows/flutter-ci.yml", ".github/workflows/e2e.yml",
           ".github/workflows/test-strength.yml", "scripts/check_tests_kept.py",
           "scripts/break_tests.py", "scripts/e2e.sh", "scripts/check-app.sh",
           "scripts/no_test_profiler.sh", "scripts/tests/test_check_tests_kept.py"}


def git(*args: str) -> str:
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def read(commit: str, path: str) -> str:
    p = subprocess.run(["git", "show", f"{commit}:{path}"], capture_output=True)
    return p.stdout.decode("utf-8", "replace") if p.returncode == 0 else ""


def names(text: str) -> collections.Counter:
    return collections.Counter([a or b for a, b in NAME.findall(text)] + PY_NAME.findall(text))


def problems(base: str, head: str) -> list:
    start = git("merge-base", base, head).strip()
    out = []
    had, has, gone_from = collections.Counter(), collections.Counter(), {}
    # Renames are followed, so a moved file is compared with itself.
    for row in git("diff", "--name-status", "-M", start, head).splitlines():
        status, *paths = row.split("\t")
        old, new = paths[0], paths[-1]
        before = "" if status == "A" else read(start, old)
        after = "" if status == "D" else read(head, new)
        if old in DECIDES and before:
            out.append(f"{old}: this file decides what must pass, and it changed")
        if old.startswith(".github/workflows/") or new.startswith(".github/workflows/"):
            if len(MAY_FAIL.findall(after)) > len(MAY_FAIL.findall(before)):
                out.append(f"{new}: a step is newly allowed to fail")
        # This guard's own test is full of skipped tests, on purpose.
        if new in DECIDES or not (TESTS.match(old) or TESTS.match(new)):
            continue
        b, a = names(before), names(after)
        had += b
        has += a
        for n in b - a:
            gone_from.setdefault(n, old)
        if len(SKIPPED.findall(after)) > len(SKIPPED.findall(before)):
            out.append(f"{new}: something is newly skipped, or limited to one test")
        # A deleted file is reported through its tests, unless they moved.
        lost = len(CHECK.findall(before)) - len(CHECK.findall(after))
        if lost > 0 and (status != "D" or not b):
            moved = sum((b - a).values()) > 0
            if not moved:
                out.append(f"{new}: {lost} fewer check(s) than before")
    for n in had - has:
        out.append(f"{gone_from.get(n, '?')}: test is gone: {n}")
    return out


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 2
    found = problems(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "HEAD")
    for f in found:
        print(f"WEAKER  {f}")
    if found:
        print('\nFix the app, not the test. If this is right, the owner adds the label\n'
              '"tests changed on purpose" to the pull request.')
        return 1
    print("OK: no test was removed, skipped or softened")
    return 0


if __name__ == "__main__":
    sys.exit(main())
