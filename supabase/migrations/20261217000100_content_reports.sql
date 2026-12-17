-- Report an inaccuracy: a student flags a fact they think is wrong, and the
-- report becomes a top-priority ticket for the editors.
--
-- What a report holds is deliberately small: which item (type, id, and the
-- version the app showed), where it was seen, one of seven reasons, an
-- optional note of at most 500 characters, and the app version. The
-- reporter's id is kept only to rate-limit and to count distinct reporters;
-- the console never shows who reported.
--
-- Everything goes through the RPCs below. No client role can read or write
-- the table directly.
--
--   submit_content_report        a signed-in student files a report
--   admin_content_reports        the console queue (admins)
--   admin_content_report_count   the nav badge (admins)
--   admin_set_content_report_status   resolve or reopen (admins, audited)
--   admin_set_content_hold       put an item on hold or release it (admins,
--                                audited)
--   content_holds                which items are held right now (anyone;
--                                no reporter data)
--   content_report_alert_claim   the alert function's throttle (service role)
--   content_report_notify_claim  the reporter email's once-only claim and
--   content_report_notify_done   daily cap (service role)
--
-- Holds: an item is held while open reports from at least 2 different
-- people, filed after the item was last released, point at it, or while an
-- admin has put it on hold. Releasing means "an admin checked this and it
-- stays in": it clears the admin hold and the current automatic hold, and
-- only fresh reports after the release can hold the item again. Today's 5
-- never picks a held question (app.daily_five_set is replaced below).
--
-- Reporter email: when a report is closed as fixed or not_an_error (a
-- duplicate close sends nothing), the reporter is emailed once with the
-- outcome and the admin's optional message to the student (public_reply).
-- The internal resolution note is never emailed. An AFTER UPDATE trigger
-- asks the content-report-notify function to send it; the function looks
-- the address up at send time and nothing here stores it. notified_at
-- makes it once only, and each person gets at most 5 such emails a day.
--
-- Owner alert: every new report asks the content-report-alert function to
-- push the admins' phones (app.kick_content_report_alert, the same pattern
-- as app.kick_washington_poll). The function throttles through
-- content_report_alert_claim: at most one push per item per 10 minutes and
-- 30 per hour overall.

-- ── the reports ─────────────────────────────────────────────────────────────
create table public.content_reports (
  id              uuid primary key default gen_random_uuid(),
  created_at      timestamptz not null default now(),
  -- Nullable only so that deleting an account keeps the report (the fact
  -- may still be wrong) without keeping who sent it.
  reporter        uuid default auth.uid()
                    references auth.users (id) on delete set null,
  content_type    text not null
                    check (content_type in ('question', 'explanation',
                      'pulse_story', 'executive_order', 'bill', 'member',
                      'vocabulary', 'daily_five', 'duel_card', 'other')),
  content_id      text not null
                    check (length(btrim(content_id)) between 1 and 200),
  -- Whatever the app had that pins the exact text it showed: a hash, an
  -- updated_at, a citation link.
  content_version text check (content_version is null or length(content_version) <= 200),
  -- The screen the report was sent from.
  surface         text check (surface is null or length(surface) <= 60),
  reason          text not null
                    check (reason in ('wrong_fact', 'outdated', 'wrong_answer',
                      'source_mismatch', 'unclear', 'one_sided', 'other')),
  note            text check (note is null or char_length(note) <= 500),
  app_version     text check (app_version is null or length(app_version) <= 40),
  -- Every report starts at the top. Kept as a column so triage can lower it.
  priority        text not null default 'p0'
                    check (priority in ('p0', 'p1', 'p2', 'p3')),
  status          text not null default 'new'
                    check (status in ('new', 'in_review', 'fixed',
                      'not_an_error', 'duplicate')),
  resolution_note text check (resolution_note is null or char_length(resolution_note) <= 500),
  resolved_by     uuid references public.profiles (id) on delete set null,
  resolved_at     timestamptz,
  -- Emailed to the reporter with the outcome. Never the resolution note.
  public_reply    text check (public_reply is null or char_length(public_reply) <= 500),
  -- Set once, when the outcome email was claimed or skipped. Never cleared,
  -- so a report is never emailed twice.
  notified_at     timestamptz,
  notify_result   text check (notify_result is null or notify_result in
                    ('sending', 'sent', 'failed', 'skipped_cap',
                     'skipped_no_email', 'skipped_no_reporter'))
);
create index content_reports_created_idx on public.content_reports (created_at desc);
create index content_reports_item_idx
  on public.content_reports (content_type, content_id);
create index content_reports_reporter_idx
  on public.content_reports (reporter, created_at desc);
-- One open report per person per item. A repeat returns the first one.
create unique index content_reports_one_open_idx
  on public.content_reports (reporter, content_type, content_id)
  where status in ('new', 'in_review');
alter table public.content_reports enable row level security;
revoke all on public.content_reports from public, anon, authenticated;

-- ── what an admin decided about an item ─────────────────────────────────────
-- on_hold      an admin put it on hold
-- released_at  the last time an admin released it ("checked, it stays
--              in"); reports filed before this no longer count toward the
--              automatic hold
create table app.content_item_holds (
  content_type text not null,
  content_id   text not null,
  on_hold      boolean not null default false,
  held_by      uuid references public.profiles (id) on delete set null,
  held_at      timestamptz,
  released_by  uuid references public.profiles (id) on delete set null,
  released_at  timestamptz,
  note         text check (note is null or char_length(note) <= 500),
  primary key (content_type, content_id)
);
alter table app.content_item_holds enable row level security;

-- ── alerts sent, for the throttle ───────────────────────────────────────────
create table app.content_report_alerts (
  id           bigserial primary key,
  report_id    uuid,
  content_type text not null,
  content_id   text not null,
  sent_at      timestamptz not null default now()
);
create index content_report_alerts_sent_idx on app.content_report_alerts (sent_at desc);
create index content_report_alerts_item_idx
  on app.content_report_alerts (content_type, content_id, sent_at desc);
alter table app.content_report_alerts enable row level security;

-- ── what counts as held ─────────────────────────────────────────────────────
-- Open reports filed after the item's last release, from at least
-- [app.content_hold_threshold()] different people, or an admin hold.
-- Change the threshold here.
create function app.content_hold_threshold() returns integer
language sql immutable as $$ select 2 $$;

create function app.held_content()
returns table (content_type text, content_id text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select r.content_type, r.content_id
    from public.content_reports r
    left join app.content_item_holds h
      on h.content_type = r.content_type and h.content_id = r.content_id
   where r.status in ('new', 'in_review')
     and (h.released_at is null or r.created_at > h.released_at)
   group by r.content_type, r.content_id
  having count(distinct r.reporter) >= app.content_hold_threshold()
  union
  select h.content_type, h.content_id from app.content_item_holds h
   where h.on_hold;
$$;
revoke all on function app.held_content() from public, anon, authenticated;

-- Readable by the app (signed in or not): only which items, never who.
create function public.content_holds()
returns table (content_type text, content_id text)
language sql stable security definer set search_path = public, app, pg_temp as $$
  select h.content_type, h.content_id from app.held_content() h;
$$;
revoke all on function public.content_holds() from public;
grant execute on function public.content_holds() to anon, authenticated;

-- ── submit ──────────────────────────────────────────────────────────────────
-- Returns the report's id. A repeat for an item the caller already has an
-- open report on returns that report's id and changes nothing. At most
-- [10] new reports per person per rolling hour.
create function public.submit_content_report(
  p_content_type    text,
  p_content_id      text,
  p_reason          text,
  p_note            text default null,
  p_content_version text default null,
  p_surface         text default null,
  p_app_version     text default null
) returns uuid
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_user    uuid := auth.uid();
  v_id      text := btrim(coalesce(p_content_id, ''));
  v_note    text := nullif(btrim(coalesce(p_note, '')), '');
  v_version text := nullif(btrim(coalesce(p_content_version, '')), '');
  v_surface text := nullif(btrim(coalesce(p_surface, '')), '');
  v_app     text := nullif(btrim(coalesce(p_app_version, '')), '');
  v_report  uuid;
  v_recent  integer;
begin
  if v_user is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    raise exception 'sign in to report a problem';
  end if;
  if p_content_type is null or p_content_type not in ('question', 'explanation',
       'pulse_story', 'executive_order', 'bill', 'member', 'vocabulary',
       'daily_five', 'duel_card', 'other') then
    raise exception 'unknown content type';
  end if;
  if length(v_id) < 1 or length(v_id) > 200 then
    raise exception 'the content id must be 1 to 200 characters';
  end if;
  if p_reason is null or p_reason not in ('wrong_fact', 'outdated',
       'wrong_answer', 'source_mismatch', 'unclear', 'one_sided', 'other') then
    raise exception 'unknown reason';
  end if;
  if v_note is not null and char_length(v_note) > 500 then
    raise exception 'the note must be 500 characters or fewer';
  end if;
  -- Client metadata is trimmed to fit rather than refused: a long version
  -- string must never cost a real report.
  v_version := left(v_version, 200);
  v_surface := left(v_surface, 60);
  v_app     := left(v_app, 40);

  -- Already reported and still open: the same ticket.
  select r.id into v_report
    from public.content_reports r
   where r.reporter = v_user
     and r.content_type = p_content_type
     and r.content_id = v_id
     and r.status in ('new', 'in_review');
  if found then return v_report; end if;

  -- Serialize one person's reports so two at once cannot both slip under
  -- the limit.
  perform pg_advisory_xact_lock(hashtext('content_report:' || v_user::text));
  select count(*) into v_recent
    from public.content_reports r
   where r.reporter = v_user
     and r.created_at > now() - interval '1 hour';
  if v_recent >= 10 then
    raise exception 'too many reports in the last hour, please try again later';
  end if;

  insert into public.content_reports
    (reporter, content_type, content_id, content_version, surface, reason,
     note, app_version)
  values
    (v_user, p_content_type, v_id, v_version, v_surface, p_reason,
     v_note, v_app)
  on conflict (reporter, content_type, content_id)
    where status in ('new', 'in_review') do nothing
  returning id into v_report;

  if v_report is null then
    select r.id into v_report
      from public.content_reports r
     where r.reporter = v_user
       and r.content_type = p_content_type
       and r.content_id = v_id
       and r.status in ('new', 'in_review');
  end if;
  return v_report;
end;
$$;
revoke all on function public.submit_content_report(
  text, text, text, text, text, text, text) from public, anon;
grant execute on function public.submit_content_report(
  text, text, text, text, text, text, text) to authenticated;

-- ── the console queue ───────────────────────────────────────────────────────
-- Returns {"items": [...], "counts": {"new", "in_review", "fixed",
-- "not_an_error", "duplicate"}}. Items are newest first, filtered to
-- [p_status] when given. Each item:
--   id, created_at, content_type, content_id, content_version, surface,
--   reason, note, app_version, priority, status, resolution_note,
--   resolved_at, resolved_by (handle),
--   reporters       distinct people who ever reported this item
--   open_reporters  distinct people with an open report on it
--   on_hold         an admin put the item on hold
--   held            the item is held right now (admin hold or enough
--                   open reports)
--   released_at     when an admin last released the item, or null
--   public_reply    the message emailed to the reporter, or null
--   notified_at, notify_result   whether the outcome email went out
--   label           the question's text, when the item is a question
-- Never who reported, and never their email.
create function public.admin_content_reports(
  p_status text default null,
  p_limit  int  default 200
) returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not app.is_admin(auth.uid()) then raise exception 'admin only'; end if;
  if p_status is not null and p_status not in
       ('new', 'in_review', 'fixed', 'not_an_error', 'duplicate') then
    raise exception 'unknown status';
  end if;
  return jsonb_build_object(
    'items', coalesce((
      select jsonb_agg(x.item order by x.created_at desc)
        from (
          select r.created_at,
                 jsonb_build_object(
                   'id', r.id,
                   'created_at', r.created_at,
                   'content_type', r.content_type,
                   'content_id', r.content_id,
                   'content_version', r.content_version,
                   'surface', r.surface,
                   'reason', r.reason,
                   'note', r.note,
                   'app_version', r.app_version,
                   'priority', r.priority,
                   'status', r.status,
                   'resolution_note', r.resolution_note,
                   'resolved_at', r.resolved_at,
                   'resolved_by', p.handle,
                   'reporters', (
                     select count(distinct o.reporter)
                       from public.content_reports o
                      where o.content_type = r.content_type
                        and o.content_id = r.content_id),
                   'open_reporters', (
                     select count(distinct o.reporter)
                       from public.content_reports o
                      where o.content_type = r.content_type
                        and o.content_id = r.content_id
                        and o.status in ('new', 'in_review')),
                   'on_hold', coalesce(ih.on_hold, false),
                   'released_at', ih.released_at,
                   'public_reply', r.public_reply,
                   'notified_at', r.notified_at,
                   'notify_result', r.notify_result,
                   'held', exists (
                     select 1 from app.held_content() h
                      where h.content_type = r.content_type
                        and h.content_id = r.content_id),
                   'label', (
                     select left(q.stem, 200) from public.questions q
                      where r.content_type in ('question', 'explanation', 'daily_five')
                        and q.id::text = r.content_id)) as item
            from public.content_reports r
            left join public.profiles p on p.id = r.resolved_by
            left join app.content_item_holds ih
              on ih.content_type = r.content_type and ih.content_id = r.content_id
           where p_status is null or r.status = p_status
           order by r.created_at desc
           limit least(greatest(coalesce(p_limit, 200), 1), 500)
        ) x
    ), '[]'::jsonb),
    'counts', (
      select jsonb_build_object(
               'new',          count(*) filter (where status = 'new'),
               'in_review',    count(*) filter (where status = 'in_review'),
               'fixed',        count(*) filter (where status = 'fixed'),
               'not_an_error', count(*) filter (where status = 'not_an_error'),
               'duplicate',    count(*) filter (where status = 'duplicate'))
        from public.content_reports));
end;
$$;
revoke all on function public.admin_content_reports(text, int) from public, anon;
grant execute on function public.admin_content_reports(text, int) to authenticated;

-- The nav badge: reports nobody has looked at yet.
create function public.admin_content_report_count() returns integer
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not app.is_admin(auth.uid()) then raise exception 'admin only'; end if;
  return (select count(*)::int from public.content_reports where status = 'new');
end;
$$;
revoke all on function public.admin_content_report_count() from public, anon;
grant execute on function public.admin_content_report_count() to authenticated;

-- ── resolve or reopen ───────────────────────────────────────────────────────
-- Sets [p_status] on report [p_id], and with [p_all_open] on every other
-- open report of the same item too (fixing a fact closes every ticket about
-- it). Terminal statuses (fixed, not_an_error, duplicate) record who and
-- when; going back to new or in_review clears them. Audited.
-- [p_note] is internal and never leaves the console. [p_reply] is the
-- message to the student, emailed with a fixed or not_an_error outcome
-- (to every report this call closes); ignored for other statuses.
-- Returns {"id", "status", "resolved_at", "updated"} (updated = rows changed).
create function public.admin_set_content_report_status(
  p_id       uuid,
  p_status   text,
  p_note     text default null,
  p_all_open boolean default false,
  p_reply    text default null
) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_note     text := nullif(btrim(coalesce(p_note, '')), '');
  v_reply    text := nullif(btrim(coalesce(p_reply, '')), '');
  v_terminal boolean;
  v_row      public.content_reports%rowtype;
  v_from     text;
  v_count    integer;
begin
  if not app.is_admin(auth.uid()) then raise exception 'admin only'; end if;
  if p_status is null or p_status not in
       ('new', 'in_review', 'fixed', 'not_an_error', 'duplicate') then
    raise exception 'unknown status';
  end if;
  if v_note is not null and char_length(v_note) > 500 then
    raise exception 'the note must be 500 characters or fewer';
  end if;
  if v_reply is not null and char_length(v_reply) > 500 then
    raise exception 'the message to the student must be 500 characters or fewer';
  end if;
  -- House style for anything students read: no long dashes.
  if coalesce(v_reply, '') ~ '[–—]' then
    raise exception 'use a comma or a full stop instead of a dash';
  end if;
  if p_status not in ('fixed', 'not_an_error') then v_reply := null; end if;
  v_terminal := p_status in ('fixed', 'not_an_error', 'duplicate');

  select * into v_row from public.content_reports where id = p_id for update;
  if not found then raise exception 'no such report'; end if;
  v_from := v_row.status;

  -- Reopening must not break the one-open-report-per-person rule.
  if not v_terminal and v_from not in ('new', 'in_review') and exists (
       select 1 from public.content_reports o
        where o.id <> v_row.id
          and o.reporter = v_row.reporter
          and o.content_type = v_row.content_type
          and o.content_id = v_row.content_id
          and o.status in ('new', 'in_review')) then
    raise exception 'that person has a newer open report on this item';
  end if;

  update public.content_reports r
     set status = p_status,
         resolution_note = coalesce(v_note, case when v_terminal
                                                 then r.resolution_note end),
         resolved_by = case when v_terminal then auth.uid() end,
         resolved_at = case when v_terminal then now() end,
         public_reply = case when p_status in ('fixed', 'not_an_error')
                             then coalesce(v_reply, r.public_reply) end
   where r.id = v_row.id
      or (coalesce(p_all_open, false)
          and r.content_type = v_row.content_type
          and r.content_id = v_row.content_id
          and r.status in ('new', 'in_review'));
  get diagnostics v_count = row_count;

  perform app.audit('content_report_status', null, null, null,
    jsonb_build_object('id', v_row.id,
                       'content_type', v_row.content_type,
                       'content_id', v_row.content_id,
                       'from', v_from, 'to', p_status,
                       'note', v_note, 'reply', v_reply,
                       'updated', v_count));

  select * into v_row from public.content_reports where id = p_id;
  return jsonb_build_object('id', v_row.id, 'status', v_row.status,
                            'resolved_at', v_row.resolved_at,
                            'updated', v_count);
end;
$$;
revoke all on function public.admin_set_content_report_status(uuid, text, text, boolean, text)
  from public, anon;
grant execute on function public.admin_set_content_report_status(uuid, text, text, boolean, text)
  to authenticated;

-- ── hold or release ─────────────────────────────────────────────────────────
-- [p_on_hold] true puts an item on hold. False releases it: an admin
-- checked it and it stays in. Releasing clears the admin hold and the
-- current automatic hold (reports filed before the release stop counting);
-- fresh reports from 2 or more people after it can hold the item again.
-- Audited. Returns {"content_type", "content_id", "on_hold", "held",
-- "released_at"}.
create function public.admin_set_content_hold(
  p_content_type text,
  p_content_id   text,
  p_on_hold      boolean,
  p_note         text default null
) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_id   text := btrim(coalesce(p_content_id, ''));
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_hold boolean := coalesce(p_on_hold, false);
  v_row  app.content_item_holds%rowtype;
begin
  if not app.is_admin(auth.uid()) then raise exception 'admin only'; end if;
  if p_content_type is null or p_content_type not in ('question', 'explanation',
       'pulse_story', 'executive_order', 'bill', 'member', 'vocabulary',
       'daily_five', 'duel_card', 'other') then
    raise exception 'unknown content type';
  end if;
  if length(v_id) < 1 or length(v_id) > 200 then
    raise exception 'the content id must be 1 to 200 characters';
  end if;
  if v_note is not null and char_length(v_note) > 500 then
    raise exception 'the note must be 500 characters or fewer';
  end if;

  if v_hold then
    insert into app.content_item_holds
      (content_type, content_id, on_hold, held_by, held_at, note)
    values (p_content_type, v_id, true, auth.uid(), now(), v_note)
    on conflict (content_type, content_id) do update
      set on_hold = true,
          held_by = excluded.held_by,
          held_at = excluded.held_at,
          note = coalesce(excluded.note, app.content_item_holds.note)
    returning * into v_row;
  else
    insert into app.content_item_holds
      (content_type, content_id, on_hold, released_by, released_at, note)
    values (p_content_type, v_id, false, auth.uid(), now(), v_note)
    on conflict (content_type, content_id) do update
      set on_hold = false,
          released_by = excluded.released_by,
          released_at = excluded.released_at,
          note = coalesce(excluded.note, app.content_item_holds.note)
    returning * into v_row;
  end if;

  perform app.audit(case when v_hold then 'content_hold' else 'content_release' end,
    null, null, null,
    jsonb_build_object('content_type', p_content_type, 'content_id', v_id,
                       'note', v_note));

  return jsonb_build_object(
    'content_type', p_content_type,
    'content_id', v_id,
    'on_hold', v_row.on_hold,
    'released_at', v_row.released_at,
    'held', exists (select 1 from app.held_content() h
                     where h.content_type = p_content_type
                       and h.content_id = v_id));
end;
$$;
revoke all on function public.admin_set_content_hold(text, text, boolean, text)
  from public, anon;
grant execute on function public.admin_set_content_hold(text, text, boolean, text)
  to authenticated;

-- ── owner alert ─────────────────────────────────────────────────────────────
-- Asks the content-report-alert function to push the admins, once, right
-- after the report commits (pg_net sends after the calling transaction
-- commits, so the function always finds the row). Same secret and safety
-- rules as app.kick_washington_poll: dynamic SQL so this compiles where
-- pg_net or Vault are missing, and it never raises, so an alert problem can
-- never cost a student's report. Returns whether it could ask.
create function app.kick_content_report_alert(p_report_id uuid) returns boolean
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_secret text;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_net') then
    return false;
  end if;
  begin
    execute 'select decrypted_secret from vault.decrypted_secrets '
            'where name = $1' into v_secret using 'cron_secret';
  exception when others then
    return false;
  end;
  if v_secret is null then
    return false;
  end if;
  execute 'select net.http_post(url := $1, headers := $2, body := $3)'
    using 'https://sbjpiajjlufrhigmovnk.supabase.co/functions/v1/content-report-alert',
          jsonb_build_object('Content-Type', 'application/json',
                             'X-Cron-Secret', v_secret),
          jsonb_build_object('report_id', p_report_id);
  return true;
exception when others then
  return false;
end;
$$;
revoke all on function app.kick_content_report_alert(uuid)
  from public, anon, authenticated;

create function app.content_report_after_insert() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  perform app.kick_content_report_alert(new.id);
  return null;
end;
$$;
create trigger content_reports_alert
  after insert on public.content_reports
  for each row execute function app.content_report_after_insert();

-- The function's throttle and address book, in one atomic step. Returns
--   {"send": false, "reason": "no such report" | "item throttled" |
--                             "hourly cap"}
--   {"send": true, "content_type", "content_id", "reason", "surface",
--    "open_reporters", "tokens": [device tokens of every admin]}
-- A true answer is recorded as sent, so a retry for the same item inside
-- 10 minutes answers false. Service role only.
create function public.content_report_alert_claim(p_report_id uuid) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_row public.content_reports%rowtype;
begin
  select * into v_row from public.content_reports where id = p_report_id;
  if not found then
    return jsonb_build_object('send', false, 'reason', 'no such report');
  end if;

  -- One decision at a time, so two reports at once cannot both pass.
  perform pg_advisory_xact_lock(hashtext('content_report_alert'));

  if exists (select 1 from app.content_report_alerts a
              where a.content_type = v_row.content_type
                and a.content_id = v_row.content_id
                and a.sent_at > now() - interval '10 minutes') then
    return jsonb_build_object('send', false, 'reason', 'item throttled');
  end if;
  if (select count(*) from app.content_report_alerts a
       where a.sent_at > now() - interval '1 hour') >= 30 then
    return jsonb_build_object('send', false, 'reason', 'hourly cap');
  end if;

  insert into app.content_report_alerts (report_id, content_type, content_id)
  values (v_row.id, v_row.content_type, v_row.content_id);

  return jsonb_build_object(
    'send', true,
    'content_type', v_row.content_type,
    'content_id', v_row.content_id,
    'reason', v_row.reason,
    'surface', v_row.surface,
    'open_reporters', (
      select count(distinct o.reporter) from public.content_reports o
       where o.content_type = v_row.content_type
         and o.content_id = v_row.content_id
         and o.status in ('new', 'in_review')),
    'tokens', coalesce((
      select jsonb_agg(distinct t.token)
        from public.push_tokens t
        join app.admins a on a.user_id = t.user_id), '[]'::jsonb));
end;
$$;
revoke all on function public.content_report_alert_claim(uuid)
  from public, anon, authenticated;
grant execute on function public.content_report_alert_claim(uuid) to service_role;

-- ── reporter email ──────────────────────────────────────────────────────────
-- Asks the content-report-notify function to email the reporter, after the
-- closing update commits. Same secret and safety rules as
-- app.kick_content_report_alert: never raises, so a mail problem can never
-- undo an admin's status change.
create function app.kick_content_report_notify(p_report_id uuid) returns boolean
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_secret text;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_net') then
    return false;
  end if;
  begin
    execute 'select decrypted_secret from vault.decrypted_secrets '
            'where name = $1' into v_secret using 'cron_secret';
  exception when others then
    return false;
  end;
  if v_secret is null then
    return false;
  end if;
  execute 'select net.http_post(url := $1, headers := $2, body := $3)'
    using 'https://sbjpiajjlufrhigmovnk.supabase.co/functions/v1/content-report-notify',
          jsonb_build_object('Content-Type', 'application/json',
                             'X-Cron-Secret', v_secret),
          jsonb_build_object('report_id', p_report_id);
  return true;
exception when others then
  return false;
end;
$$;
revoke all on function app.kick_content_report_notify(uuid)
  from public, anon, authenticated;

create function app.content_report_after_close() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  perform app.kick_content_report_notify(new.id);
  return null;
end;
$$;
create trigger content_reports_notify
  after update of status on public.content_reports
  for each row
  when (new.status in ('fixed', 'not_an_error')
        and old.status is distinct from new.status
        and new.notified_at is null
        and new.reporter is not null)
  execute function app.content_report_after_close();

-- The email's once-only claim. Returns
--   {"send": false, "reason": "no such report" | "not closed" |
--      "already notified" | "no reporter" | "no email" | "daily cap"}
--   {"send": true, "status", "content_type", "label", "public_reply",
--    "email"}
-- Every answer except "no such report", "not closed" and "already
-- notified" sets notified_at, so a report is decided once and never
-- emailed twice. At most [p_daily_cap] emails go to one person in 24
-- hours; past that the report is marked skipped_cap. The address is read
-- from auth.users here, at send time, and stored nowhere. Service role
-- only.
create function public.content_report_notify_claim(
  p_report_id uuid,
  p_daily_cap int default 5
) returns jsonb
language plpgsql security definer set search_path = public, app, auth, pg_temp as $$
declare
  v_row   public.content_reports%rowtype;
  v_email text;
  v_sent  integer;
begin
  select * into v_row from public.content_reports
   where id = p_report_id for update;
  if not found then
    return jsonb_build_object('send', false, 'reason', 'no such report');
  end if;
  if v_row.status not in ('fixed', 'not_an_error') then
    return jsonb_build_object('send', false, 'reason', 'not closed');
  end if;
  if v_row.notified_at is not null then
    return jsonb_build_object('send', false, 'reason', 'already notified');
  end if;
  if v_row.reporter is null then
    update public.content_reports
       set notified_at = now(), notify_result = 'skipped_no_reporter'
     where id = v_row.id;
    return jsonb_build_object('send', false, 'reason', 'no reporter');
  end if;

  -- One decision per person at a time, so the cap holds.
  perform pg_advisory_xact_lock(hashtext('content_report_notify:' || v_row.reporter::text));
  select count(*) into v_sent
    from public.content_reports r
   where r.reporter = v_row.reporter
     and r.notify_result in ('sending', 'sent')
     and r.notified_at > now() - interval '24 hours';
  if v_sent >= greatest(coalesce(p_daily_cap, 5), 0) then
    update public.content_reports
       set notified_at = now(), notify_result = 'skipped_cap'
     where id = v_row.id;
    return jsonb_build_object('send', false, 'reason', 'daily cap');
  end if;

  select u.email into v_email from auth.users u where u.id = v_row.reporter;
  if coalesce(btrim(v_email), '') = '' then
    update public.content_reports
       set notified_at = now(), notify_result = 'skipped_no_email'
     where id = v_row.id;
    return jsonb_build_object('send', false, 'reason', 'no email');
  end if;

  update public.content_reports
     set notified_at = now(), notify_result = 'sending'
   where id = v_row.id;

  return jsonb_build_object(
    'send', true,
    'status', v_row.status,
    'content_type', v_row.content_type,
    'label', (
      select left(q.stem, 300) from public.questions q
       where v_row.content_type in ('question', 'explanation', 'daily_five')
         and q.id::text = v_row.content_id),
    'public_reply', v_row.public_reply,
    'email', v_email);
end;
$$;
revoke all on function public.content_report_notify_claim(uuid, int)
  from public, anon, authenticated;
grant execute on function public.content_report_notify_claim(uuid, int) to service_role;

-- How the send went: 'sent' or 'failed'. Only moves a report out of
-- 'sending'. Service role only.
create function public.content_report_notify_done(p_report_id uuid, p_result text)
returns void
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if p_result not in ('sent', 'failed') then
    raise exception 'result must be sent or failed';
  end if;
  update public.content_reports
     set notify_result = p_result
   where id = p_report_id and notify_result = 'sending';
end;
$$;
revoke all on function public.content_report_notify_done(uuid, text)
  from public, anon, authenticated;
grant execute on function public.content_report_notify_done(uuid, text) to service_role;

-- ── Today's 5 skips held questions ──────────────────────────────────────────
-- Same as 20261116000300 plus one rule: a question that is held right now
-- (as a question, its explanation, or a Today's 5 item) is not eligible.
-- A set already stored for a day is not changed.
create or replace function app.daily_five_set(p_day date) returns uuid[]
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_ids uuid[];
  v_recent boolean;
begin
  select question_ids into v_ids from app.daily_five_sets where day = p_day;
  if found then return v_ids; end if;

  foreach v_recent in array array[true, false] loop
    with held as (
      select h.content_id from app.held_content() h
       where h.content_type in ('question', 'explanation', 'daily_five')
    ),
    eligible as (
      select q.id, q.domain_id, md5(q.id::text || p_day::text) as h
        from public.questions q
        join app.question_keys k on k.question_id = q.id
       where q.review_status = 'published'
         and q.cohort_id is null
         and q.id::text not in (select content_id from held)
         and not exists (
           select 1
             from public.input_items ii
             join public.assessments a
               on a.input_id = ii.input_id
              and a.phase = case ii.slice
                              when 'holdout_7'  then 'check_7'
                              when 'holdout_21' then 'check_21'
                            end
            where ii.question_id = q.id
              and ii.slice <> 'session'
              and now() < a.closes_at)
         and (not v_recent or not exists (
           select 1 from app.daily_five_sets s
            where s.day >= p_day - 14 and s.day < p_day
              and q.id = any (s.question_ids)))
    ),
    per_domain as (
      select distinct on (domain_id) id, h
        from eligible
       order by domain_id, h
    ),
    picked as (
      select id from (
        select id, 0 as pri, h from per_domain
        union all
        select id, 1 as pri, h from eligible
         where id not in (select id from per_domain)
      ) x
      order by pri, h
      limit 5
    )
    -- The order students see them in: mixed, not grouped by domain.
    select array_agg(id order by md5(p_day::text || id::text))
      into v_ids
      from picked;
    exit when coalesce(cardinality(v_ids), 0) = 5;
  end loop;

  if coalesce(cardinality(v_ids), 0) <> 5 then
    raise exception 'not enough published questions for a daily five';
  end if;

  -- Two first requests at the same moment: one insert wins, both read it.
  insert into app.daily_five_sets (day, question_ids)
  values (p_day, v_ids)
  on conflict (day) do nothing;
  select question_ids into v_ids from app.daily_five_sets where day = p_day;
  return v_ids;
end;
$$;
revoke all on function app.daily_five_set(date)
  from public, anon, authenticated;
