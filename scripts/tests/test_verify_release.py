#!/usr/bin/env python3
"""Inline-fixture checks for scripts/verify_release.py.

The "glued" fixture is what 1.4.0 (42) contained when it reached the App
Store with every online feature switched off.

Run: python3 scripts/tests/test_verify_release.py
"""

from __future__ import annotations

import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from verify_release import problems  # noqa: E402

WANT = {
    "SUPABASE_URL": "https://example.supabase.co",
    "SUPABASE_ANON_KEY": "sb_publishable_example",
    "SENTRY_DSN": "https://abc@o1.ingest.sentry.io/2",
}


def compiled(*strings: str) -> bytes:
    """Strings the way a compiled Dart app stores them: length, then text."""
    return b"".join(
        struct.pack("<q", len(s) << 1) + s.encode() + b"2\x05" for s in strings
    )


def check(name: str, blob: bytes, want_problems: int) -> None:
    got = problems(blob, WANT)
    assert len(got) == want_problems, f"{name}: {got}"
    print(f"ok  {name}")


good = compiled(*WANT.values())
glued = compiled(
    WANT["SUPABASE_URL"]
    + " --dart-define=SUPABASE_ANON_KEY=" + WANT["SUPABASE_ANON_KEY"]
    + " --dart-define=SENTRY_DSN=" + WANT["SENTRY_DSN"]
)

check("a correct build passes", good, 0)
check("settings glued into one string", glued, 4)
check("no settings at all", compiled("hello"), 3)
check("one setting missing", compiled(*list(WANT.values())[:2]), 1)
check("only a longer address that contains it",
      compiled(WANT["SUPABASE_ANON_KEY"], WANT["SENTRY_DSN"],
               "see " + WANT["SUPABASE_URL"]), 1)
