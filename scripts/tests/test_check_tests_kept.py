#!/usr/bin/env python3
"""Weakens a small repo in each way check_tests_kept.py must catch."""
import pathlib
import subprocess
import sys
import tempfile

TOOL = pathlib.Path(__file__).resolve().parent.parent / "check_tests_kept.py"
TEST = "app/test/a_test.dart"
GOOD = """void main() {
  test('adds', () { expect(1 + 1, 2); expect(2 + 2, 4); });
  testWidgets(
    'opens', (t) async { expect(find.text('Hi'), findsOneWidget); });
}
"""
FLOW = ".github/workflows/web-ci.yml"
RULES = "scripts/e2e.sh"
SQL = "supabase/tests/smoke.sql"

# what changes, whether it must be refused, {path: new text or None to delete}
CASES = [
    ("a new test", False, {TEST: GOOD.replace("void main() {", "void main() {\n  test('new', () { expect(1, 1); });")}),
    ("a fix in the app only", False, {"app/lib/a.dart": "int a = 2;\n"}),
    ("a test moved to another file", False, {TEST: None, "app/test/b_test.dart": GOOD}),
    ("a test deleted", True, {TEST: GOOD.replace("test('adds', () { expect(1 + 1, 2); expect(2 + 2, 4); });", "")}),
    ("a whole test file deleted", True, {TEST: None}),
    ("a check deleted", True, {TEST: GOOD.replace("expect(2 + 2, 4); ", "")}),
    ("a test skipped", True, {TEST: GOOD.replace("expect(2 + 2, 4); });", "expect(2 + 2, 4); }, skip: true);")}),
    ("a database check deleted", True, {SQL: "select 1;\n"}),
    ("a step allowed to fail", True, {FLOW: "steps:\n  - run: npm test || true\n"}),
    ("the rules themselves edited", True, {RULES: "exit 0\n"}),
]


def main() -> int:
    bad = 0
    for what, refused, change in CASES:
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)

            def git(*a):
                subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.test",
                                "-c", "core.hooksPath=/dev/null", *a], cwd=root, check=True, capture_output=True)

            def write(files):
                for path, text in files.items():
                    f = root / path
                    f.parent.mkdir(parents=True, exist_ok=True)
                    f.unlink() if text is None else f.write_text(text)

            git("init", "-q")
            write({TEST: GOOD, "app/lib/a.dart": "int a = 1;\n", FLOW: "steps:\n  - run: npm test\n",
                   RULES: "run tests\n", SQL: "raise exception 'no';\nselect 1;\n"})
            git("add", "."); git("commit", "-qm", "base"); git("tag", "base")
            write(change)
            git("add", "-A"); git("commit", "-qm", "change")
            p = subprocess.run([sys.executable, str(TOOL), "base"], cwd=root, capture_output=True, text=True)
            ok = p.returncode == (1 if refused else 0)
            bad += not ok
            print(f"{'ok  ' if ok else 'FAIL'} {what}: {'refused' if p.returncode else 'allowed'}")
            if not ok:
                print(p.stdout + p.stderr)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
