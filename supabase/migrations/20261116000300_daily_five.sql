-- Today's 5: the same five exam questions for everyone, one try a day.
--
-- A day runs from noon to noon, Eastern time, so a class that meets in the
-- afternoon and students who play in the evening share one set. The set
-- for a day is picked once, stored, and never changes; an attempt is one
-- row per student per day and cannot be replaced.
--
-- The server grades the attempt from app.question_keys, so a score is
-- never taken on a client's word. The app shows the questions from its
-- own bundled copy and tells the server only which option was chosen.
--
-- What a student can learn about others here is deliberately small: how
-- many classmates have played, the top three of their own class by handle
-- (the same handles the class leaderboard already shows them), and one
-- percentage. Nobody outside a class sees its names, and the percentage
-- is withheld until enough people have played for it to mean something.

-- ── the day ─────────────────────────────────────────────────────────────────
create function app.daily_five_day(p_now timestamptz default now())
returns date
language sql stable set search_path = public, pg_temp as $$
  select ((p_now at time zone 'America/New_York') - interval '12 hours')::date;
$$;

-- The moment a day's set closes: noon Eastern on the following date.
create function app.daily_five_closes(p_day date) returns timestamptz
language sql stable set search_path = public, pg_temp as $$
  select ((p_day + 1)::timestamp + interval '12 hours')
           at time zone 'America/New_York';
$$;

-- ── tables ──────────────────────────────────────────────────────────────────
create table app.daily_five_sets (
  day          date primary key,
  question_ids uuid[] not null check (cardinality(question_ids) = 5),
  created_at   timestamptz not null default now()
);
alter table app.daily_five_sets enable row level security;

create table app.daily_five_attempts (
  day          date not null references app.daily_five_sets (day),
  user_id      uuid not null references public.profiles (id) on delete cascade,
  score        smallint not null check (score between 0 and 5),
  -- How long the five took, as the app measured it. Only a tie-breaker.
  seconds      integer not null check (seconds between 0 and 86400),
  -- [{"question_id": uuid, "chosen_key": text, "correct": bool}] x 5
  answers      jsonb not null,
  submitted_at timestamptz not null default now(),
  primary key (day, user_id)
);
create index daily_five_attempts_rank_idx
  on app.daily_five_attempts (day, score desc, seconds asc);
-- Read and written only through the RPCs below.
alter table app.daily_five_attempts enable row level security;

-- ── the set for a day ───────────────────────────────────────────────────────
-- Picks and stores the five for [p_day] the first time they are asked for.
-- Eligible: published questions that belong to no class, have a key, are
-- not reserved for any class's scheduled check right now (the hold-out
-- rule, 20260806000100), and were not in a set in the previous 14 days.
-- One from each exam domain, then one more; the pick is a hash of the
-- question and the day, so it is stable but not predictable from the bank's
-- order. If the bank is too small for the 14-day rule it is dropped.
create function app.daily_five_set(p_day date) returns uuid[]
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_ids uuid[];
  v_recent boolean;
begin
  select question_ids into v_ids from app.daily_five_sets where day = p_day;
  if found then return v_ids; end if;

  foreach v_recent in array array[true, false] loop
    with eligible as (
      select q.id, q.domain_id, md5(q.id::text || p_day::text) as h
        from public.questions q
        join app.question_keys k on k.question_id = q.id
       where q.review_status = 'published'
         and q.cohort_id is null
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

-- ── read: today's five and how everyone is doing ────────────────────────────
-- Returns
--   {"day", "closes_at", "question_ids": [5 uuids],
--    "me": null | {"score", "seconds", "answers": [...]},
--    "class": null | {"cohort_id", "name", "members", "played",
--                     "rank": null | int,
--                     "top": [{"handle", "avatar_id", "score", "seconds",
--                              "you"}]},
--    "everyone": {"played", "scope": "campus" | "everyone",
--                 "beat_percent": null | 0..100}}
--
-- class      the caller's class ([p_cohort] when they belong to it, else
--            the one they joined most recently). Students only.
-- rank       the caller's place among classmates who have played, once
--            they have played.
-- beat_percent  the share of other players the caller did better than
--            (a higher score, or the same score in less time). Counted
--            within the class's organization when at least 5 others there
--            have played, otherwise among everyone; null until the caller
--            has played and at least 5 others have.
--
-- app.daily_five_state does the work for a given day; public.daily_five is
-- the entry point and always means today.
create function app.daily_five_state(p_day date, p_cohort uuid) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_user   uuid := auth.uid();
  v_day    date := p_day;
  v_ids    uuid[];
  v_me     app.daily_five_attempts%rowtype;
  v_played boolean;
  v_cohort uuid;
  v_org    uuid;
  v_class  jsonb := null;
  v_scope  text := 'everyone';
  v_others integer;
  v_beaten integer;
  v_total  integer;
begin
  if v_user is null then raise exception 'not authenticated'; end if;
  -- Only today's set is ever created on demand.
  if v_day = app.daily_five_day() then
    v_ids := app.daily_five_set(v_day);
  else
    select question_ids into v_ids from app.daily_five_sets where day = v_day;
    if not found then raise exception 'that day has closed'; end if;
  end if;

  select * into v_me from app.daily_five_attempts
   where day = v_day and user_id = v_user;
  v_played := found;

  -- The class: one the caller actually belongs to.
  select cm.cohort_id into v_cohort from public.cohort_members cm
   where cm.user_id = v_user and cm.cohort_id = p_cohort;
  if v_cohort is null then v_cohort := app.current_cohort(v_user); end if;

  if v_cohort is not null then
    select c.org_id into v_org from public.cohorts c where c.id = v_cohort;
    with students as (
      select cm.user_id from public.cohort_members cm
       where cm.cohort_id = v_cohort and cm.role = 'student'
    ),
    ranked as (
      select a.user_id, a.score, a.seconds,
             rank() over (order by a.score desc, a.seconds asc) as place
        from app.daily_five_attempts a
        join students s on s.user_id = a.user_id
       where a.day = v_day
    )
    select jsonb_build_object(
             'cohort_id', v_cohort,
             'name', (select name from public.cohorts where id = v_cohort),
             'members', (select count(*) from students),
             'played', (select count(*) from ranked),
             'rank', (select place from ranked where user_id = v_user),
             'top', coalesce((
               select jsonb_agg(jsonb_build_object(
                        'handle', p.handle,
                        'avatar_id', p.avatar_id,
                        'score', r.score,
                        'seconds', r.seconds,
                        'you', r.user_id = v_user)
                      order by r.place, p.handle)
                 from (select * from ranked order by place, user_id limit 3) r
                 join public.profiles p on p.id = r.user_id), '[]'::jsonb))
      into v_class;
  end if;

  select count(*) into v_total from app.daily_five_attempts where day = v_day;

  if v_played then
    -- Within the organization first, when enough of it has played.
    if v_org is not null then
      select count(*),
             count(*) filter (where a.score < v_me.score
                              or (a.score = v_me.score and a.seconds > v_me.seconds))
        into v_others, v_beaten
        from app.daily_five_attempts a
       where a.day = v_day and a.user_id <> v_user
         and exists (select 1 from public.cohort_members cm
                       join public.cohorts c on c.id = cm.cohort_id
                      where cm.user_id = a.user_id and c.org_id = v_org);
      if v_others >= 5 then v_scope := 'campus'; end if;
    end if;
    if v_scope = 'everyone' then
      select count(*),
             count(*) filter (where a.score < v_me.score
                              or (a.score = v_me.score and a.seconds > v_me.seconds))
        into v_others, v_beaten
        from app.daily_five_attempts a
       where a.day = v_day and a.user_id <> v_user;
    end if;
  end if;

  return jsonb_build_object(
    'day', v_day,
    'closes_at', to_char(app.daily_five_closes(v_day) at time zone 'UTC',
                         'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'question_ids', to_jsonb(v_ids),
    'me', case when v_played then jsonb_build_object(
            'score', v_me.score, 'seconds', v_me.seconds,
            'answers', v_me.answers) end,
    'class', v_class,
    'everyone', jsonb_build_object(
      'played', v_total,
      'scope', v_scope,
      'beat_percent', case when v_played and coalesce(v_others, 0) >= 5
                           then round(100.0 * v_beaten / v_others)::int end));
end;
$$;
revoke all on function app.daily_five_state(date, uuid)
  from public, anon, authenticated;

create function public.daily_five(p_cohort uuid default null) returns jsonb
language sql security definer set search_path = public, app, pg_temp as $$
  select app.daily_five_state(app.daily_five_day(), p_cohort);
$$;
revoke all on function public.daily_five(uuid) from public, anon;
grant execute on function public.daily_five(uuid) to authenticated;

-- ── write: one try ──────────────────────────────────────────────────────────
-- [p_answers] is [{"question_id": uuid, "chosen_key": text}] for exactly the
-- five questions of [p_day] (today when null), each once. The server
-- grades them. A second call for the same day changes nothing and returns
-- the first result, so a retry after a lost reply is safe and a second try
-- is impossible. A set that has closed still accepts an attempt for
-- 30 minutes, for someone who was mid-way through at noon.
-- Returns what daily_five() returns, for the day that was submitted.
create function public.submit_daily_five(
  p_answers jsonb,
  p_seconds integer default null,
  p_day date default null,
  p_cohort uuid default null
) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
declare
  v_user    uuid := auth.uid();
  v_today   date := app.daily_five_day();
  v_day     date := coalesce(p_day, app.daily_five_day());
  v_ids     uuid[];
  v_graded  jsonb;
  v_score   integer;
  v_count   integer;
begin
  if v_user is null then raise exception 'not authenticated'; end if;
  if v_day > v_today then raise exception 'that day has not started'; end if;
  if v_day < v_today
     and now() > app.daily_five_closes(v_day) + interval '30 minutes' then
    raise exception 'that day has closed';
  end if;

  -- Already played: the first result stands.
  if exists (select 1 from app.daily_five_attempts
              where day = v_day and user_id = v_user) then
    return app.daily_five_state(v_day, p_cohort);
  end if;

  if v_day = v_today then
    v_ids := app.daily_five_set(v_day);
  else
    select question_ids into v_ids from app.daily_five_sets where day = v_day;
    if not found then raise exception 'that day has closed'; end if;
  end if;

  if p_answers is null or jsonb_typeof(p_answers) <> 'array'
     or jsonb_array_length(p_answers) <> 5 then
    raise exception 'five answers are required';
  end if;

  -- Graded against the stored keys; a question outside the set, or one
  -- answered twice, fails the count below.
  select jsonb_agg(jsonb_build_object(
           'question_id', k.question_id,
           'chosen_key', left(a.item ->> 'chosen_key', 8),
           'correct', (a.item ->> 'chosen_key') = k.answer_key)
           order by array_position(v_ids, k.question_id)),
         count(distinct k.question_id),
         count(*) filter (where (a.item ->> 'chosen_key') = k.answer_key)
    into v_graded, v_count, v_score
    from jsonb_array_elements(p_answers) as a(item)
    join app.question_keys k
      on k.question_id::text = a.item ->> 'question_id'
   where k.question_id = any (v_ids)
     and coalesce(a.item ->> 'chosen_key', '') <> '';
  if coalesce(v_count, 0) <> 5 then
    raise exception 'the answers do not match the five questions of that day';
  end if;

  insert into app.daily_five_attempts (day, user_id, score, seconds, answers)
  values (v_day, v_user, v_score,
          least(greatest(coalesce(p_seconds, 0), 0), 86400), v_graded)
  on conflict (day, user_id) do nothing;

  return app.daily_five_state(v_day, p_cohort);
end;
$$;
revoke all on function public.submit_daily_five(jsonb, integer, date, uuid)
  from public, anon;
grant execute on function public.submit_daily_five(jsonb, integer, date, uuid)
  to authenticated;
