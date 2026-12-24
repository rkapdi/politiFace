#!/bin/bash
# Runs the student journey (app/test_e2e) in the real app against a real,
# throwaway server built from this repo's migrations. Then breaks the build
# settings and the server on purpose, one thing at a time, and fails unless
# the journey notices every time.
#
#   scripts/e2e.sh             the journey, then every break
#   scripts/e2e.sh --no-break  the journey only
#
# Needs Docker, the Supabase CLI, psql and Flutter 3.22.0. GitHub runs it on
# every pull request (.github/workflows/e2e.yml).
set -euo pipefail

cd "$(dirname "$0")/.."
root=$PWD
flutter="${FLUTTER:-flutter}"
work=$(mktemp -d)
mkdir "$work/supabase"
cp -R supabase/migrations "$work/supabase/"
cp e2e/config.toml e2e/code.html "$work/supabase/"
stop() { supabase stop --no-backup --workdir "$work" >/dev/null 2>&1 || true; rm -rf "$work"; }
trap stop EXIT

echo "== starting a real server"
supabase start --workdir "$work" \
  -x studio,imgproxy,logflare,vector,edge-runtime,storage-api,postgres-meta,supavisor
eval "$(supabase status --workdir "$work" -o env | grep -E '^[A-Z_]+=')"
key="${PUBLISHABLE_KEY:-$ANON_KEY}"
mailbox="${MAILPIT_URL:-${INBUCKET_URL:-http://127.0.0.1:54324}}"
sql() { psql "$DB_URL" -v ON_ERROR_STOP=1 -qAt -c "$1"; }

teacher=professor@example.test
password=e2e-local-only
curl -fsS -o /dev/null -X POST "$API_URL/auth/v1/admin/users" \
  -H "apikey: $SERVICE_ROLE_KEY" -H "Authorization: Bearer $SERVICE_ROLE_KEY" \
  -H 'Content-Type: application/json' \
  -d "{\"email\":\"$teacher\",\"password\":\"$password\",\"email_confirm\":true}"
sql "insert into public.profiles (id, handle)
       select id, 'e2e_professor' from auth.users where email = '$teacher'
       on conflict (id) do nothing;
     insert into app.verified_faculty (user_id, note)
       select id, 'e2e' from auth.users where email = '$teacher';
     insert into app.admins (user_id, note)
       select id, 'e2e' from auth.users where email = '$teacher';"

app=$root/app
# journey <log> [define...]: the defines default to correct settings.
journey() {
  local log=$1; shift
  [ $# -gt 0 ] || set -- "--dart-define=SUPABASE_URL=$API_URL" "--dart-define=SUPABASE_ANON_KEY=$key"
  (cd "$app" && "$flutter" test --no-pub -r expanded test_e2e "$@" \
    "--dart-define=E2E_MAILBOX=$mailbox" \
    "--dart-define=E2E_TEACHER_EMAIL=$teacher" \
    "--dart-define=E2E_TEACHER_PASSWORD=$password") > "$log" 2>&1
}

echo "== the student journey"
if ! journey "$work/ok.log"; then
  cat "$work/ok.log"
  echo "e2e: the student journey FAILED" >&2
  exit 1
fi
echo "OK: signed in, joined a class, played a live session, scores agree"
[ "${1:-}" != "--no-break" ] || exit 0

missed=0
# must_notice <what is broken> <words the failure must contain> <log>
must_notice() {
  if grep -qF -- "$2" "$3" && ! grep -q 'All tests passed' "$3"; then
    echo "caught   $1"
  else
    echo "MISSED   $1"
    grep -vE '^\s*$' "$3" | tail -25
    missed=1
  fi
}
# break_server <what> <words> <sql that breaks it> <sql that repairs it>
break_server() {
  sql "$3"
  journey "$work/broken.log" || true
  sql "$4"
  must_notice "$1" "$2" "$work/broken.log"
}

# break_app <what> <words> <file> <old text> <new text>: in a copy of the app.
break_app() {
  cp "$root/app/$3" "$app/$3"
  python3 - "$app/$3" "$4" "$5" <<'P'
import pathlib, sys
f, old, new = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
text = f.read_text()
if text.count(old) != 1:
    sys.exit(f"e2e: expected once in {f}, found {text.count(old)} times: {old}")
f.write_text(text.replace(old, new))
P
  journey "$work/broken.log" || true
  cp "$root/app/$3" "$app/$3"
  must_notice "$1" "$2" "$work/broken.log"
}

echo "== now with something broken each time"
# How 1.4.0 (42) reached the App Store: both settings in one argument.
journey "$work/broken.log" \
  "--dart-define=SUPABASE_URL=$API_URL --dart-define=SUPABASE_ANON_KEY=$key" || true
must_notice "build settings glued together" "built without its server settings" "$work/broken.log"

break_server "students cannot join a class" 'never saw "E2E Civics"' \
  "revoke execute on function public.join_cohort(text, text) from public, anon, authenticated" \
  "grant execute on function public.join_cohort(text, text) to public, anon, authenticated"

break_server "live answers are refused" 'never saw "Locked in"' \
  "revoke execute on function public.submit_live_answer(uuid, uuid, text) from public, anon, authenticated" \
  "grant execute on function public.submit_live_answer(uuid, uuid, text) to public, anon, authenticated"

break_server "the server grades with the wrong answer" 'never saw "Correct"' \
  "create function app.e2e_wrong_key() returns trigger language plpgsql as
     \$\$ begin new.answer_key := 'a'; return new; end \$\$;
   create trigger e2e_wrong_key before insert on app.question_keys
     for each row execute function app.e2e_wrong_key()" \
  "drop trigger e2e_wrong_key on app.question_keys; drop function app.e2e_wrong_key()"

break_server "live sessions are switched off" 'live sessions are paused' \
  "update public.app_switches set enabled = false where key = 'live'" \
  "update public.app_switches set enabled = true where key = 'live'"

break_server "the app cannot read the off switches" 'the app did not see Duel switched off' \
  "revoke select on public.app_switches from anon, authenticated" \
  "grant select on public.app_switches to anon, authenticated"

cp -R app "$work/app"
app=$work/app
live=lib/features/live/data/live_session_api.dart
break_app "the app thinks signed in means signed out" 'never saw "' \
  lib/core/sync/auth_service.dart 'currentUser != null;' 'currentUser == null;'
break_app "the app sends the class code under the wrong name" 'never saw "' \
  lib/features/leaderboard/data/leaderboard_api.dart "'p_code':" "'p_kode':"
break_app "the app always answers A" "the professor's scores are not" \
  "$live" "'p_key': key," "'p_key': 'a',"
break_app "the standings do not know which row is you" 'never saw "You"' \
  "$live" "json['is_me'] == true" "json['is_me'] != true"
break_app "the app thinks its server failed to start" 'built without its server settings' \
  lib/core/sync/supabase_config.dart 'startupFailed = false' 'startupFailed = true'
app=$root/app

# The repairs must have worked, or the breaks above prove nothing.
if ! journey "$work/ok.log"; then
  cat "$work/ok.log"
  echo "e2e: the journey fails after every break was repaired" >&2
  exit 1
fi
[ "$missed" = 0 ] || { echo "e2e: a break went unnoticed" >&2; exit 1; }
echo "OK: every break was noticed, and the journey passes again once repaired"
