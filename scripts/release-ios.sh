#!/bin/bash
# Builds the App Store archive, and refuses to go on if the app came out
# without its server settings. This is the only supported way to make a
# release: a hand-typed build command is how 1.4.0 (42) shipped offline.
#
#   scripts/release-ios.sh            test, archive, verify
#   scripts/release-ios.sh --upload   verify that archive again, then send it
#                                     to App Store Connect
#
# --upload never builds. It sends the archive the first step made, so what
# was checked is what ships.
set -euo pipefail

cd "$(dirname "$0")/.."
root=$PWD
main="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"
team=H66L66AQK8

version=$(sed -n 's/^version: *//p' app/pubspec.yaml)
name=${version%+*}
build=${version#*+}
out="$root/app/build/ios/release-$build"
archive="$out/Politiface-$name-$build.xcarchive"

fail() { echo "release-ios: $*" >&2; exit 1; }

# The address and publishable key are public and live with the web console.
# The crash-report address is kept out of git, in the main checkout.
setting() { sed -n "s/^export const $1 = '\(.*\)'.*/\1/p" web/src/lib/config.ts; }
SUPABASE_URL=$(setting SUPABASE_URL)
SUPABASE_ANON_KEY=$(setting SUPABASE_ANON_KEY)
SENTRY_DSN=$(sed -n 's/^SENTRY_DSN=//p' "$main/release-builds/build-settings.env")
export SUPABASE_URL SUPABASE_ANON_KEY SENTRY_DSN

[[ $SUPABASE_URL =~ ^https://[a-z0-9]+\.supabase\.co$ ]] || fail "SUPABASE_URL in web/src/lib/config.ts looks wrong"
[[ $SUPABASE_ANON_KEY =~ ^sb_publishable_[A-Za-z0-9_-]+$ ]] || fail "SUPABASE_ANON_KEY in web/src/lib/config.ts looks wrong"
[[ $SENTRY_DSN =~ ^https://[^[:space:]]+$ ]] || fail "SENTRY_DSN in $main/release-builds/build-settings.env looks wrong"

verify() {
  local plist="$archive/Products/Applications/Runner.app/Info.plist"
  [ -f "$plist" ] || fail "no archive at $archive; run scripts/release-ios.sh first"
  local got
  got="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")+$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
  [ "$got" = "$version" ] || fail "the archive is $got but pubspec.yaml says $version"
  python3 scripts/verify_release.py "$archive"
}

if [ "${1:-}" = "--upload" ]; then
  [ -z "$(git status --porcelain)" ] || fail "commit the release first, so the shipped code is on record"
  verify
  cat > "$out/ExportOptions.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>$team</string>
<key>signingStyle</key><string>automatic</string>
</dict></plist>
P
  xcodebuild -exportArchive -archivePath "$archive" \
    -exportOptionsPlist "$out/ExportOptions.plist" -exportPath "$out/export"
  echo "Uploaded $version."
  exit 0
fi
[ $# -eq 0 ] || fail "unknown option $1"

[ -z "$(git status --porcelain)" ] || echo "release-ios: building with uncommitted changes; commit them before --upload" >&2
python3 scripts/tests/test_verify_release.py
curl -fsS -o /dev/null -H "apikey: $SUPABASE_ANON_KEY" "$SUPABASE_URL/auth/v1/settings" \
  || fail "the server does not accept the key"

scripts/check-app.sh

flutter="${FLUTTER:-$HOME/fvm/versions/3.22.0/bin/flutter}"
cd app
# Also runs pod install.
"$flutter" build ios --release --config-only --no-codesign \
  "--dart-define=SUPABASE_URL=$SUPABASE_URL" \
  "--dart-define=SUPABASE_ANON_KEY=$SUPABASE_ANON_KEY" \
  "--dart-define=SENTRY_DSN=$SENTRY_DSN"
cd ios
rm -rf "$archive"
mkdir -p "$out"
echo "== archive (log: $out/archive.log)"
xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -archivePath "$archive" \
  DEVELOPMENT_TEAM=$team -allowProvisioningUpdates archive > "$out/archive.log" 2>&1 \
  || { tail -30 "$out/archive.log" >&2; fail "archive failed"; }
cd "$root"
verify
echo "Ready: $archive"
echo "Send it with: scripts/release-ios.sh --upload"
