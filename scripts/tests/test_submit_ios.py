#!/usr/bin/env python3
"""Nothing may reach App Store review without the phone test."""
import contextlib
import io
import os
import pathlib
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
import submit_ios  # noqa: E402

DONE = {"signed_in": 2, "real_phone": 1, "in_class": 1, "answered_live": 1}
os.environ["ASC_APP_ID"] = "1"


class FakeApple:
    def __init__(self, state=None):
        self.sent, self.state = [], state

    def __call__(self, method, path, data=None):
        if method == "GET" and path.startswith("builds?"):
            return {"data": [{"id": "b", "attributes": {"processingState": "VALID"}}]}
        if method == "GET" and "appStoreVersions?" in path:
            return {"data": [{"id": "v", "attributes": {"appVersionState": self.state}}] if self.state else []}
        if method == "GET":
            return {"data": [{"id": "l"}]}
        self.sent.append((method, path.split("/")[0]))
        return {"data": {"id": "new"}}


def attempt(row, *extra, state=None):
    apple = FakeApple(state)
    with tempfile.NamedTemporaryFile("w", suffix=".txt") as notes, \
            contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
        notes.write("Fixes."); notes.flush()
        try:
            code = submit_ios.main(["--submit", notes.name, *extra], ask=lambda *_: row, apple=apple)
        except SystemExit:
            code = 1
    return code, apple.sent


def main() -> int:
    bad = 0

    def check(what, ok):
        nonlocal bad
        bad += not ok
        print(f"{'ok  ' if ok else 'FAIL'} {what}")

    for key, what in submit_ios.STEPS:
        code, sent = attempt({**DONE, key: 0})
        check(f"refused, and Apple not contacted, without: {what}", code == 1 and not sent)
    code, sent = attempt(DONE)
    check("sent once a phone has done everything", code == 0 and sent[-1] == ("PATCH", "reviewSubmissions"))
    check("not gradual unless asked", ("POST", "appStoreVersionPhasedReleases") not in sent)
    code, sent = attempt(DONE, "--gradual")
    check("gradual when asked", code == 0 and ("POST", "appStoreVersionPhasedReleases") in sent)
    code, sent = attempt(DONE, state="READY_FOR_DISTRIBUTION")
    check("refused when that version is already out", code == 1 and not sent)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
