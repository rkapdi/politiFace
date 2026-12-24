-- Students sign up and enroll with a personal email. Domains that students
-- may not use live in app.student_email_blocks, which ships empty: the owner
-- adds domains from the SQL editor, so none are listed in this repository.
-- An entry covers the domain and its subdomains. Instructors are exempt.

create table app.student_email_blocks (
  domain     text primary key
             check (domain ~ '^[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}$'),
  created_at timestamptz not null default now()
);
-- Owner-only: RLS on, no policies, no grants.
alter table app.student_email_blocks enable row level security;

create function app.is_student_email_blocked(p_email text) returns boolean
language sql stable security definer set search_path = app, pg_temp as $$
  select exists (
    select from app.student_email_blocks b
     where '.' || rtrim(split_part(lower(trim(p_email)), '@', -1), '.')
           like '%.' || b.domain);
$$;
revoke all on function app.is_student_email_blocked(text) from public;

-- ── 1. sign-up ──────────────────────────────────────────────────────────────
-- Supabase Auth's "Before User Created" hook: the address is refused before
-- an account exists or a code is sent. It never runs for existing accounts,
-- so everyone already signed up keeps signing in. A new instructor passes with
-- an open invite: the welcome page sends its code, or the invite names them.
create function public.hook_before_user_created(event jsonb) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
declare
  v_email text := lower(trim(event #>> '{user,email}'));
  v_invite text := upper(trim(event #>> '{user,user_metadata,faculty_invite}'));
begin
  if app.is_student_email_blocked(v_email) and not exists (
    select from public.faculty_invites i
     where (i.code = v_invite or i.recipient_email = v_email)
       and i.revoked_at is null and i.expires_at > now() and i.uses < i.max_uses
  ) then
    return jsonb_build_object('error', jsonb_build_object(
      'http_code', 403,
      'message', 'use a personal email, not your college one'));
  end if;
  return '{}'::jsonb;
end;
$$;
revoke all on function public.hook_before_user_created(jsonb)
  from public, anon, authenticated;
grant usage on schema public to supabase_auth_admin;
grant execute on function public.hook_before_user_created(jsonb) to supabase_auth_admin;

-- ── 2. enrollment ───────────────────────────────────────────────────────────
-- Covers accounts that predate the rule, and holds if the hook is off. Every
-- way into a class inserts here. Current members keep their place, also when
-- they enter the class code again.
create function app.require_personal_student_email() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if app.is_student_email_blocked((select email from auth.users where id = new.user_id))
     and not app.is_verified_faculty(new.user_id)
     and not exists (select from public.cohort_members m
                      where m.cohort_id = new.cohort_id and m.user_id = new.user_id) then
    raise exception 'use a personal email, not your college one';
  end if;
  return new;
end;
$$;
revoke all on function app.require_personal_student_email() from public;
create trigger cohort_members_personal_email
  before insert on public.cohort_members
  for each row when (new.role = 'student')
  execute function app.require_personal_student_email();

-- ── 3. changing the sign-in email ───────────────────────────────────────────
-- Answers only for the caller, so it cannot be used to find instructors.
create function public.can_use_email(p_email text) returns boolean
language sql stable security definer set search_path = public, app, pg_temp as $$
  select not app.is_student_email_blocked(p_email)
      or app.is_verified_faculty(auth.uid());
$$;
revoke all on function public.can_use_email(text) from public, anon;
grant execute on function public.can_use_email(text) to authenticated;

-- ── 4. problem log ──────────────────────────────────────────────────────────
-- Released apps report the typed address when a code cannot be sent. A
-- refused address must not be kept there either.
create function app.forget_blocked_student_email() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if app.is_student_email_blocked(new.email) and not exists (
    select from auth.users u
     where lower(u.email) = new.email and app.is_verified_faculty(u.id)
  ) then
    if new.user_id is null then return null; end if;
    new.email := null;
  end if;
  return new;
end;
$$;
revoke all on function app.forget_blocked_student_email() from public;
create trigger ops_events_personal_email
  before insert on app.ops_events
  for each row when (new.email is not null)
  execute function app.forget_blocked_student_email();
