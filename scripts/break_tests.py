#!/usr/bin/env python3
"""Breaks the app on purpose, one small change at a time, and checks that a
test notices.

Passing tests only prove something if they fail when the app is wrong. Each
"break" here is a tiny wrong edit (== becomes !=, true becomes false, a call
is dropped) made in a throwaway copy of app/. A break that no test catches
is a hole in the tests.

    scripts/break_tests.py                     sample of every critical file
    scripts/break_tests.py --per-file 20       more breaks per file
    scripts/break_tests.py --only sync_engine  one area
    scripts/break_tests.py --changed origin/main   only lines this branch changed
    scripts/break_tests.py --min-caught 80     fail below 80 percent caught

The same --seed always picks the same breaks. Your working copy is never
edited.
"""
from __future__ import annotations

import argparse
import concurrent.futures as cf
import json
import os
import pathlib
import queue
import random
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = ROOT / "app"

# Code where a silent mistake would hurt a class: accounts, sync, joining,
# live sessions, exam scoring, the memory schedule, startup.
CRITICAL = [
    "lib/core/sync/sync_engine.dart",
    "lib/core/sync/auth_service.dart",
    "lib/core/sync/restore_service.dart",
    "lib/core/sync/app_state_sync.dart",
    "lib/core/sync/transient_error.dart",
    "lib/core/sync/sign_in_sheet.dart",
    "lib/core/sync/supabase_config.dart",
    "lib/features/live/application/live_session_controller.dart",
    "lib/features/live/data/live_session_api.dart",
    "lib/features/leaderboard/data/leaderboard_api.dart",
    "lib/features/leaderboard/presentation/leaderboard_screen.dart",
    "lib/features/session/domain/fsrs_algorithm.dart",
    "lib/app/startup.dart",
    "lib/app/leave_guard.dart",
]
CRITICAL_DIRS = ["lib/features/fcle/domain", "lib/features/fcle/application",
                 "lib/features/duel/domain"]

SWAPS = [
    (r"(?<![=!<>])==(?!=)", "!="), (r"!=(?!=)", "=="),
    (r"&&", "||"), (r"\|\|", "&&"),
    (r"<=", "<"), (r">=", ">"), (r" < ", " <= "), (r" > ", " >= "),
    (r"\btrue\b", "false"), (r"\bfalse\b", "true"),
    (r" \+ ", " - "), (r" - ", " + "), (r" \* ", " / "),
]
DROP = re.compile(r"^\s*(await [\w.]+\(.*\);|unawaited\(.*\);|[\w.]+\(.*\);|return;)\s*$")


def code_only(line: str) -> str:
    """The line with strings and comments blanked, same length."""
    line = re.sub(r"'(?:\\.|[^'\\])*'", lambda m: "'" + " " * (len(m[0]) - 2) + "'", line)
    return re.sub(r"//.*", lambda m: " " * len(m[0]), line)


def breaks_in(path: str) -> list:
    out, in_assert = [], False
    for n, line in enumerate((APP / path).read_text().split("\n")):
        code = code_only(line)
        if code.lstrip().startswith(("import ", "export ", "part ", "@", "assert(")):
            continue
        for pattern, new in SWAPS:
            for m in re.finditer(pattern, code):
                out.append({"file": path, "line": n + 1, "from": line.strip(),
                            "new_line": line[:m.start()] + new + line[m.end():]})
        if DROP.match(code):
            out.append({"file": path, "line": n + 1, "from": line.strip(),
                        "new_line": re.match(r"\s*", line)[0] + "// dropped"})
    return out


def every_test() -> list:
    return [t.relative_to(APP).as_posix() for t in sorted((APP / "test").rglob("*_test.dart"))]


def tests_for(path: str) -> list:
    """The tests most likely to notice: those that import the file or a file
    that imports it, those beside it in test/, and the walk through every
    screen. They only save time; see [main] for what happens if they miss."""
    def importers(names: set) -> set:
        found = set()
        for f in (APP / "lib").rglob("*.dart"):
            for target in re.findall(r"^(?:import|export) '([^']+)'", f.read_text(), re.M):
                if target.startswith("package:politiface/"):
                    full = APP / "lib" / target.removeprefix("package:politiface/")
                else:
                    full = pathlib.Path(os.path.normpath(f.parent / target))
                if full.is_relative_to(APP) and full.relative_to(APP).as_posix() in names:
                    found.add(f.relative_to(APP).as_posix())
        return found

    names = {path} | importers({path})
    feature = "/".join(path.split("/")[1:3])
    found = []
    for rel in every_test():
        text = (APP / rel).read_text()
        if rel.startswith((f"test/{feature}/", "test/smoke/")) or any(
                f"package:politiface/{n.removeprefix('lib/')}" in text for n in names):
            found.append(rel)
    return found


def changed_lines(base: str) -> dict:
    """App code lines this branch added or edited since it left [base]."""
    diff = subprocess.run(["git", "diff", "-U0", f"{base}...HEAD", "--", "app/lib"],
                          cwd=ROOT, check=True, capture_output=True, text=True).stdout
    out, path = {}, None
    for line in diff.splitlines():
        if line.startswith("+++ "):
            path = line.removeprefix("+++ b/app/") if line.startswith("+++ b/") else None
        elif line.startswith("@@") and path and path.endswith(".dart") and not path.endswith(".g.dart"):
            start, _, count = re.search(r"\+(\d+)(,(\d+))?", line).groups()
            out.setdefault(path, set()).update(range(int(start), int(start) + int(count or 1)))
    return out


def flutter() -> str:
    pinned = pathlib.Path.home() / "fvm/versions/3.22.0/bin/flutter"
    return os.environ.get("FLUTTER") or (str(pinned) if pinned.exists() else "flutter")


BUNDLE = "test/break_bundle_test.dart"


def bundle(copy: pathlib.Path, tests: list) -> None:
    """One file that runs all of [tests], so they compile once, not N times."""
    lines = ["import 'package:flutter_test/flutter_test.dart';"]
    lines += [f"import '{t.removeprefix('test/')}' as t{i};" for i, t in enumerate(tests)]
    lines += ["void main() {"]
    lines += [f"  group('{t}', () => t{i}.main());" for i, t in enumerate(tests)]
    (copy / BUNDLE).write_text("\n".join([*lines, "}", ""]))


def run(copy: pathlib.Path, tests: list, timeout: float = 300) -> str:
    """Runs [tests] as one bundle, or the whole suite when there are none."""
    if tests:
        bundle(copy, tests)
        what = [BUNDLE]
    else:
        (copy / BUNDLE).unlink(missing_ok=True)
        what = ["-j", str(max(2, (os.cpu_count() or 4) // 2))]
    try:
        # Its own process group, so a hung test process can be stopped too.
        p = subprocess.Popen([flutter(), "test", "--no-pub", "-r", "compact", *what], cwd=copy,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                             start_new_session=True)
        text, _ = p.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        os.killpg(p.pid, signal.SIGKILL)
        p.communicate()
        return "hung"
    if p.returncode == 0:
        return "MISSED"
    # The bundle fails to load, with no test run, when a break is not valid Dart.
    return "invalid" if "Compilation failed" in text else "caught"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--per-file", type=int, default=5)
    ap.add_argument("--only", default="")
    ap.add_argument("--changed", metavar="BASE", default="")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 4) // 3))
    ap.add_argument("--min-caught", type=float, default=0)
    ap.add_argument("--json", type=pathlib.Path)
    args = ap.parse_args()

    lines = changed_lines(args.changed) if args.changed else {}
    files = sorted(lines) if args.changed else CRITICAL + [p.relative_to(APP).as_posix() for d in CRITICAL_DIRS
                        for p in sorted((APP / d).rglob("*.dart")) if not p.name.endswith(".g.dart")]
    files = [f for f in files if args.only in f]
    rng = random.Random(args.seed)
    todo = []
    for f in files:
        options = [b for b in breaks_in(f) if not args.changed or b["line"] in lines[f]]
        todo += rng.sample(options, min(args.per_file, len(options)))
    if not todo and args.changed:
        print("break-tests: this branch changed no app code that can be broken")
        return 0
    if not todo:
        print("break-tests: nothing to break; check --only", file=sys.stderr)
        return 2

    with tempfile.TemporaryDirectory(prefix="pf-break-") as tmp:
        copies: queue.Queue = queue.Queue()
        for i in range(args.jobs):
            c = pathlib.Path(tmp) / str(i) / "app"
            shutil.copytree(APP, c, symlinks=True,
                            ignore=shutil.ignore_patterns("build", "Pods", ".symlinks", "ephemeral"))
            copies.put(c)

        # The tests must pass before anything is broken, or a failure after
        # the break proves nothing.
        limit = {}

        def unbroken(tests: tuple) -> bool:
            c = copies.get()
            began = time.monotonic()
            try:
                return run(c, list(tests)) == "MISSED"
            finally:
                # A break that takes four times as long has hung the app.
                limit[tests] = max(60, 4 * (time.monotonic() - began))
                copies.put(c)

        near_sets = {f: tuple(tests_for(f)) for f in {b["file"] for b in todo}}
        checks = set(near_sets.values())
        with cf.ThreadPoolExecutor(args.jobs) as pool:
            for tests, ok in zip(list(checks), pool.map(unbroken, list(checks))):
                if not ok:
                    print(f"break-tests: tests already fail before any break: {tests[:3]}...", file=sys.stderr)
                    return 2
        print(f"unbroken app passes; now breaking it {len(todo)} times", flush=True)

        def attempt(b: dict) -> dict:
            c = copies.get()
            target = c / b["file"]
            original = target.read_text()
            try:
                lines = original.split("\n")
                lines[b["line"] - 1] = b["new_line"]
                target.write_text("\n".join(lines))
                near = near_sets[b["file"]]
                return {**b, "result": run(c, list(near), limit[near])}
            finally:
                target.write_text(original)
                copies.put(c)

        def confirm(missed: list) -> None:
            """Only the whole suite can say a break was missed. The breaks go
            in together: if every test still passes, all were missed. If not,
            halve them until the ones that were caught are found."""
            c = copies.get()
            originals = {b["file"]: (c / b["file"]).read_text() for b in missed}
            try:
                for f, text in originals.items():
                    lines = text.split("\n")
                    for b in missed:
                        if b["file"] == f:
                            lines[b["line"] - 1] = b["new_line"]
                    (c / f).write_text("\n".join(lines))
                result = run(c, [], 600)
            finally:
                for f, text in originals.items():
                    (c / f).write_text(text)
                copies.put(c)
            if result == "MISSED":
                return
            if len(missed) == 1:
                missed[0]["result"] = result
                return
            confirm(missed[:len(missed) // 2])
            confirm(missed[len(missed) // 2:])

        with cf.ThreadPoolExecutor(args.jobs) as pool:
            results = list(pool.map(attempt, todo))
        # Two breaks on one line would overwrite each other, so take turns.
        waiting = [r for r in results if r["result"] == "MISSED"]
        if waiting:
            print(f"{len(waiting)} got past the nearest tests; trying the whole suite", flush=True)
        while waiting:
            group = list({(r["file"], r["line"]): r for r in waiting}.values())
            waiting = [r for r in waiting if not any(r is g for g in group)]
            confirm(group)
        for r in results:
            print(f"{r['result']:8} {r['file']}:{r['line']}  {r['from'][:70]}  ->  {r['new_line'].strip()[:70]}", flush=True)

    real = [r for r in results if r["result"] != "invalid"]
    caught = [r for r in real if r["result"] in ("caught", "hung")]
    score = 100 * len(caught) / max(1, len(real))
    if args.json:
        args.json.write_text(json.dumps(results, indent=1))
    print(f"\n{len(caught)} of {len(real)} breaks caught ({score:.0f} percent); "
          f"{len(results) - len(real)} did not compile and were not counted")
    if score < args.min_caught:
        print(f"break-tests: below the {args.min_caught:.0f} percent floor", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
