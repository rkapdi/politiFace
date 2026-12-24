#!/usr/bin/env python3
"""Checks that a built iOS app really carries its server settings.

    scripts/verify_release.py <Runner.xcarchive | Runner.app>

Reads the expected values from the environment: SUPABASE_URL,
SUPABASE_ANON_KEY and SENTRY_DSN. Exits 1 unless every value is compiled
into the app as a string of its own.

Finding the server address somewhere in the binary is not enough. Build
1.4.0 (42) reached the App Store with all three settings glued into one
string ("https://... --dart-define=SUPABASE_ANON_KEY=..."): the address was
there, the key was empty, and sign-in, classes, sync and crash reports were
all switched off.
"""
import os
import pathlib
import sys

NAMES = ("SUPABASE_URL", "SUPABASE_ANON_KEY", "SENTRY_DSN")


def stands_alone(blob: bytes, value: bytes) -> bool:
    """True if [value] appears as a whole string, not inside a longer one.

    A compiled Dart string follows its 8-byte length, whose last byte is 0.
    A value swallowed by a longer string has text before it, or a space
    after it. The byte after a real string can be anything else.
    """
    at = blob.find(value)
    while at != -1:
        end = at + len(value)
        if at > 0 and blob[at - 1] == 0 and blob[end:end + 1] != b" ":
            return True
        at = blob.find(value, at + 1)
    return False


def problems(blob: bytes, expected: dict) -> list:
    found = []
    if b"--dart-define" in blob:
        found.append("build flags were compiled in as text: the settings were glued together")
    for name in NAMES:
        value = expected.get(name, "")
        if not value or any(c.isspace() for c in value):
            found.append(f"{name}: the expected value is empty or contains a space")
        elif not stands_alone(blob, value.encode()):
            found.append(f"{name}: not set in the app")
    return found


def app_binary(path: pathlib.Path) -> pathlib.Path:
    if path.suffix == ".xcarchive":
        path = path / "Products/Applications/Runner.app"
    return path / "Frameworks/App.framework/App"


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    binary = app_binary(pathlib.Path(sys.argv[1]))
    if not binary.is_file():
        print(f"verify-release: no app binary at {binary}", file=sys.stderr)
        return 1
    found = problems(binary.read_bytes(), {n: os.environ.get(n, "") for n in NAMES})
    for p in found:
        print(f"verify-release: {p}", file=sys.stderr)
    if found:
        print("verify-release: DO NOT SHIP this build.", file=sys.stderr)
        return 1
    print("OK: server address, key and crash reporting are all set in the app")
    return 0


if __name__ == "__main__":
    sys.exit(main())
