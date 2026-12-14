-- The breaking desk: an admin publishes something that just happened to a
-- person in Washington and that no official record carries yet (someone
-- was removed from a post, resigned, died in office, was appointed).
--
-- Official records cover confirmations, withdrawn nominations and
-- impeachment votes on their own (see supabase/functions/_shared/people.ts).
-- A firing announced in a statement or a post is not in any of them for
-- hours or days, so a person has to say it. This migration is that
-- person's tool: a table, admin-only RPCs to publish, retract and list,
-- and a service-role read for the feed.
--
-- Accuracy rules, enforced here so no client can skip them:
--   * A source link is required, and it must be https.
--   * Unless the editor marks that source as an official statement, a
--     second, different source link is required.
--   * Every publish and retraction is written to the admin audit log with
--     who did it.
--   * A retracted item leaves the feed at once. It stays in the table.
--
-- Delivery: an item marked to notify is announced by the next
-- push-washington poll, through the same seen-list as everything else, so
-- it is announced once. Publishing also asks for a poll straight away
-- (app.kick_washington_poll), so the alert goes out in seconds instead of
-- waiting for the 5 minute schedule; if that is unavailable the schedule
-- still delivers it.

create table app.breaking_items (
  id                 uuid primary key default gen_random_uuid(),
  kind               text not null
                       check (kind in ('removed', 'resigned', 'appointed',
                                       'died', 'other')),
  -- One plain sentence, shown as the notification body and the headline.
  headline           text not null
                       check (length(btrim(headline)) between 12 and 160),
  -- Optional sentence or two of context, shown on the event's screen.
  detail             text check (detail is null or length(detail) <= 600),
  source_url         text not null
                       check (source_url ~ '^https://[^[:space:]]+$'
                              and length(source_url) <= 500),
  source_is_official boolean not null default false,
  second_source_url  text
                       check (second_source_url is null or
                              (second_source_url ~ '^https://[^[:space:]]+$'
                               and length(second_source_url) <= 500)),
  notify             boolean not null default true,
  published_by       uuid references public.profiles (id) on delete set null,
  published_at       timestamptz not null default now(),
  retracted_at       timestamptz,
  retracted_by       uuid references public.profiles (id) on delete set null,
  retraction_note    text
                       check (retraction_note is null or
                              length(retraction_note) <= 300),
  -- Two sources, or one official one.
  constraint breaking_items_sourced check (
    source_is_official or
    (second_source_url is not null and second_source_url <> source_url)
  )
);
create index breaking_items_published_idx
  on app.breaking_items (published_at desc);
-- Read and written only through the RPCs below.
alter table app.breaking_items enable row level security;

-- ── ask for a poll now ──────────────────────────────────────────────────────
-- The same request the cron job makes (20260726000100), sent once. Dynamic
-- SQL so this compiles where pg_net or Vault are not installed (local test
-- databases). Never raises: returns false when it could not ask, and the
-- 5 minute schedule delivers the item instead. pg_net sends after the
-- calling transaction commits, so the poll always sees the new row.
create function app.kick_washington_poll() returns boolean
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
    using 'https://sbjpiajjlufrhigmovnk.supabase.co/functions/v1/push-washington',
          jsonb_build_object('Content-Type', 'application/json',
                             'X-Cron-Secret', v_secret),
          '{}'::jsonb;
  return true;
exception when others then
  return false;
end;
$$;
revoke all on function app.kick_washington_poll()
  from public, anon, authenticated;

-- ── publish ─────────────────────────────────────────────────────────────────
-- Returns {"id", "published_at", "notify", "kicked", "duplicate"}.
--   kicked     a poll was asked for straight away
--   duplicate  the same headline was published in the last 10 minutes, so
--              this call changed nothing and returns that item (a double
--              press must not send two alerts)
create function public.admin_publish_breaking(
  p_kind text,
  p_headline text,
  p_source_url text,
  p_detail text default null,
  p_second_source_url text default null,
  p_source_is_official boolean default false,
  p_notify boolean default true
) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_headline text := btrim(coalesce(p_headline, ''));
  v_detail   text := nullif(btrim(coalesce(p_detail, '')), '');
  v_source   text := btrim(coalesce(p_source_url, ''));
  v_second   text := nullif(btrim(coalesce(p_second_source_url, '')), '');
  v_official boolean := coalesce(p_source_is_official, false);
  v_notify   boolean := coalesce(p_notify, true);
  v_row      app.breaking_items%rowtype;
  v_kicked   boolean := false;
begin
  if not app.is_admin(auth.uid()) then raise exception 'admin only'; end if;

  if p_kind is null or p_kind not in
       ('removed', 'resigned', 'appointed', 'died', 'other') then
    raise exception 'unknown kind';
  end if;
  if length(v_headline) < 12 or length(v_headline) > 160 then
    raise exception 'the headline must be 12 to 160 characters';
  end if;
  -- House style for anything students read: no long dashes.
  if v_headline ~ '[–—]' or coalesce(v_detail, '') ~ '[–—]' then
    raise exception 'use a comma or a full stop instead of a dash';
  end if;
  if v_detail is not null and length(v_detail) > 600 then
    raise exception 'the detail must be 600 characters or fewer';
  end if;
  if v_source !~ '^https://[^[:space:]]+$' or length(v_source) > 500 then
    raise exception 'the source must be an https link';
  end if;
  if v_second is not null and
     (v_second !~ '^https://[^[:space:]]+$' or length(v_second) > 500) then
    raise exception 'the second source must be an https link';
  end if;
  if not v_official and (v_second is null or v_second = v_source) then
    raise exception
      'a second, different source is required unless the first is an official statement';
  end if;

  -- A double press, or two admins publishing the same news.
  select * into v_row
    from app.breaking_items b
   where lower(b.headline) = lower(v_headline)
     and b.retracted_at is null
     and b.published_at > now() - interval '10 minutes'
   order by b.published_at desc
   limit 1;
  if found then
    return jsonb_build_object(
      'id', v_row.id, 'published_at', v_row.published_at,
      'notify', v_row.notify, 'kicked', false, 'duplicate', true);
  end if;

  insert into app.breaking_items
    (kind, headline, detail, source_url, source_is_official,
     second_source_url, notify, published_by)
  values
    (p_kind, v_headline, v_detail, v_source, v_official,
     v_second, v_notify, auth.uid())
  returning * into v_row;

  perform app.audit('breaking_publish', null, null, null,
    jsonb_build_object('id', v_row.id, 'kind', v_row.kind,
                       'headline', v_row.headline, 'notify', v_row.notify));

  if v_row.notify then
    v_kicked := app.kick_washington_poll();
  end if;

  return jsonb_build_object(
    'id', v_row.id, 'published_at', v_row.published_at,
    'notify', v_row.notify, 'kicked', v_kicked, 'duplicate', false);
end;
$$;
revoke all on function public.admin_publish_breaking(
  text, text, text, text, text, boolean, boolean) from public, anon;
grant execute on function public.admin_publish_breaking(
  text, text, text, text, text, boolean, boolean) to authenticated;

-- ── retract ─────────────────────────────────────────────────────────────────
-- Takes an item out of the feed. A notification already delivered cannot
-- be recalled; to correct one, publish a new item saying so.
create function public.admin_retract_breaking(p_id uuid, p_note text default null)
returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  v_row  app.breaking_items%rowtype;
begin
  if not app.is_admin(auth.uid()) then raise exception 'admin only'; end if;
  if v_note is not null and length(v_note) > 300 then
    raise exception 'the note must be 300 characters or fewer';
  end if;

  update app.breaking_items
     set retracted_at = coalesce(retracted_at, now()),
         retracted_by = coalesce(retracted_by, auth.uid()),
         retraction_note = coalesce(retraction_note, v_note)
   where id = p_id
  returning * into v_row;
  if not found then raise exception 'no such item'; end if;

  perform app.audit('breaking_retract', null, null, null,
    jsonb_build_object('id', v_row.id, 'headline', v_row.headline,
                       'note', v_row.retraction_note));

  return jsonb_build_object('id', v_row.id, 'retracted_at', v_row.retracted_at);
end;
$$;
revoke all on function public.admin_retract_breaking(uuid, text)
  from public, anon;
grant execute on function public.admin_retract_breaking(uuid, text)
  to authenticated;

-- ── list, for the console ───────────────────────────────────────────────────
-- The 50 newest items, retracted ones included, newest first.
create function public.admin_breaking_list() returns jsonb
language plpgsql stable security definer set search_path = public, app, pg_temp as $$
begin
  if not app.is_admin(auth.uid()) then raise exception 'admin only'; end if;
  return coalesce((
    select jsonb_agg(x.item order by x.published_at desc)
      from (
        select b.published_at,
               jsonb_build_object(
                 'id', b.id,
                 'kind', b.kind,
                 'headline', b.headline,
                 'detail', b.detail,
                 'source_url', b.source_url,
                 'source_is_official', b.source_is_official,
                 'second_source_url', b.second_source_url,
                 'notify', b.notify,
                 'published_at', b.published_at,
                 'published_by', p.handle,
                 'retracted_at', b.retracted_at,
                 'retraction_note', b.retraction_note) as item
          from app.breaking_items b
          left join public.profiles p on p.id = b.published_by
         order by b.published_at desc
         limit 50
      ) x
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_breaking_list() from public, anon;
grant execute on function public.admin_breaking_list() to authenticated;

-- ── feed, for the pulse function ────────────────────────────────────────────
-- What the app shows: items that are not retracted and are at most 14 days
-- old, newest first, in the shape of a people event (see
-- supabase/functions/_shared/people.ts). Service role only: the app reaches
-- it through the pulse function, never directly.
create function public.breaking_feed() returns jsonb
language sql stable security definer set search_path = public, app, pg_temp as $$
  select coalesce(jsonb_agg(x.item order by x.published_at desc), '[]'::jsonb)
    from (
      select b.published_at,
             jsonb_build_object(
               'guid', 'people:desk:' || b.id,
               'kind', b.kind,
               'title', b.headline,
               'detail', b.detail,
               'person', '',
               'office', '',
               'url', b.source_url,
               'published_at', to_char(b.published_at at time zone 'UTC',
                                       'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
               'major', b.notify,
               'reported', true) as item
        from app.breaking_items b
       where b.retracted_at is null
         and b.published_at > now() - interval '14 days'
       order by b.published_at desc
       limit 20
    ) x;
$$;
revoke all on function public.breaking_feed()
  from public, anon, authenticated;
grant execute on function public.breaking_feed() to service_role;
