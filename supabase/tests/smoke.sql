-- Politiface Phase 0 schema smoke test.
-- Exercises the full student/faculty lifecycle through the RPCs, then the
-- RLS boundaries from each role. Every check raises on failure.
\set ON_ERROR_STOP on
\set QUIET on

-- Fixed identities.
\set f_uid  '''00000000-0000-0000-0000-00000000000f'''
\set s1_uid '''00000000-0000-0000-0000-000000000001'''
\set s2_uid '''00000000-0000-0000-0000-000000000002'''

insert into auth.users (id, email) values
  (:f_uid,  'rivera@example.edu'),
  (:s1_uid, 's1@example.edu'),
  (:s2_uid, 's2@example.edu');

-- ── Seed content (as service/CI: table owner bypasses RLS) ─────────────────
insert into public.content_versions (version, git_sha) values ('test-1', 'deadbeef');

do $$
declare
  d record; i int; qid uuid;
begin
  for d in select id from public.domains loop
    for i in 1..25 loop
      insert into public.questions (domain_id, stem, options, citation, review_status)
      values (d.id,
              format('Domain %s question %s?', d.id, i),
              '[{"key":"a","text":"A"},{"key":"b","text":"B"},{"key":"c","text":"C"},{"key":"d","text":"D"}]',
              'https://constitution.congress.gov/',
              'draft')
      returning id into qid;
      insert into app.question_keys (question_id, answer_key, explanation)
      values (qid, 'b', 'Because b.');
      update public.questions set review_status = 'published' where id = qid;
    end loop;
  end loop;
end $$;

-- ── Faculty creates profile + cohort ────────────────────────────────────────
set role authenticated;
set app.test_uid = :f_uid;

insert into public.profiles (id, handle, school)
values (:f_uid, 'prof_p', 'Example College');
-- Mirror production grandfathering: the professor is verified faculty.
-- (app schema is owner-only; flip roles for the seed row.)
reset role;
insert into app.verified_faculty (user_id, note)
values (:f_uid, 'smoke seed') on conflict do nothing;
set role authenticated;
set app.test_uid = :f_uid;
insert into public.cohorts (name, term, created_by)
values ('Civics Section A', '2026F', :f_uid);

select join_code as code from public.cohorts limit 1 \gset

do $$
begin
  if not exists (select 1 from public.cohort_members
                 where user_id = auth.uid() and role = 'faculty') then
    raise exception 'FAIL: creator did not become faculty';
  end if;
end $$;

-- ── Student 1 joins ─────────────────────────────────────────────────────────
set app.test_uid = :s1_uid;
insert into public.profiles (id, handle) values (:s1_uid, 'student_one');
select public.join_cohort(:'code') as joined \gset

-- ── Practice answers: grading, FSRS, streaks, leaderboard, readiness ────────
do $$
declare
  q1 uuid; q2 uuid; res jsonb; st record;
begin
  select id into q1 from public.questions where stem like 'Domain 1 question 1?%';
  select id into q2 from public.questions where stem like 'Domain 1 question 2?%';

  -- Correct answer.
  res := public.submit_answer(gen_random_uuid(), q1, 'b', now());
  if not (res ->> 'correct')::boolean then raise exception 'FAIL: b should be correct'; end if;
  if res ->> 'explanation' <> 'Because b.' then raise exception 'FAIL: no explanation'; end if;

  -- Wrong answer.
  res := public.submit_answer(gen_random_uuid(), q2, 'a', now());
  if (res ->> 'correct')::boolean then raise exception 'FAIL: a should be wrong'; end if;
  if res ->> 'answer_key' <> 'b' then raise exception 'FAIL: key not returned'; end if;

  -- Read models moved.
  select * into st from public.item_states where question_id = q1 and user_id = auth.uid();
  if st.reps <> 1 or st.stability is null then raise exception 'FAIL: item_states q1'; end if;
  select * into st from public.item_states where question_id = q2 and user_id = auth.uid();
  if st.lapses <> 1 then raise exception 'FAIL: lapse not recorded'; end if;

  if (select current from public.streaks where user_id = auth.uid()) <> 1 then
    raise exception 'FAIL: streak';
  end if;
  if (select score from public.leaderboard where user_id = auth.uid()) <> 1 then
    raise exception 'FAIL: leaderboard should be 1 (one correct)';
  end if;
  if abs((select accuracy from public.user_domain_readiness
          where user_id = auth.uid() and domain_id = 1) - 0.5) > 1e-6 then
    raise exception 'FAIL: readiness accuracy should be 0.5';
  end if;
end $$;

-- Idempotency: same event_id replays, nothing double-counts.
do $$
declare
  q3 uuid; eid uuid := gen_random_uuid(); res jsonb; before int; after int;
begin
  select id into q3 from public.questions where stem like 'Domain 1 question 3?%';
  res := public.submit_answer(eid, q3, 'b', now());
  select score into before from public.leaderboard where user_id = auth.uid();
  res := public.submit_answer(eid, q3, 'b', now());
  if not (res ->> 'replay')::boolean then raise exception 'FAIL: replay flag'; end if;
  select score into after from public.leaderboard where user_id = auth.uid();
  if before <> after then raise exception 'FAIL: replay double-counted'; end if;
end $$;

-- FSRS review path.
do $$
declare
  q1 uuid; res jsonb; st record; s0 real;
begin
  select id into q1 from public.questions where stem like 'Domain 1 question 1?%';
  select stability into s0 from public.item_states
    where question_id = q1 and user_id = auth.uid();
  res := public.submit_review(gen_random_uuid(), q1, 'good', now());
  select * into st from public.item_states where question_id = q1 and user_id = auth.uid();
  if st.reps <> 2 then raise exception 'FAIL: review did not bump reps'; end if;
  if st.stability <= 0 then raise exception 'FAIL: stability broken'; end if;
end $$;

-- ── Mock lifecycle: assemble, answer all 80, finalize ───────────────────────
do $$
declare
  mock jsonb; attempt uuid; q jsonb; i int := 0; res jsonb; fin jsonb;
begin
  mock := public.assemble_mock('baseline');
  attempt := (mock ->> 'attempt_id')::uuid;
  if jsonb_array_length(mock -> 'questions') <> 80 then
    raise exception 'FAIL: mock should have 80 questions, got %',
      jsonb_array_length(mock -> 'questions');
  end if;
  if mock -> 'questions' -> 0 ? 'answer_key' then
    raise exception 'FAIL: mock leaked answer keys';
  end if;

  -- Answer: first 56 correct, rest wrong -> 56/80, pass (needs 48).
  for q in select * from jsonb_array_elements(mock -> 'questions') loop
    i := i + 1;
    res := public.submit_answer(
      gen_random_uuid(), (q ->> 'id')::uuid,
      case when i <= 56 then 'b' else 'a' end, now(), null, attempt);
  end loop;

  fin := public.finalize_mock(attempt);
  if (fin ->> 'score')::int <> 56 then
    raise exception 'FAIL: score should be 56, got %', fin ->> 'score';
  end if;
  if not (fin ->> 'passed')::boolean then raise exception 'FAIL: 56/80 passes'; end if;
  if (fin -> 'per_domain' -> 'american_democracy' ->> 'total')::int <> 20 then
    raise exception 'FAIL: per_domain totals wrong: %', fin -> 'per_domain';
  end if;

  -- Finalize is idempotent.
  fin := public.finalize_mock(attempt);
  if not (fin ->> 'replay')::boolean then raise exception 'FAIL: finalize replay'; end if;

  -- Double-answering a mock question is blocked by the unique index.
  begin
    res := public.submit_answer(
      gen_random_uuid(), (mock -> 'questions' -> 0 ->> 'id')::uuid, 'b',
      now(), null, attempt);
    raise exception 'FAIL: completed attempt accepted another answer';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;  -- expected rejection
  end;
end $$;

-- ── RLS boundaries ──────────────────────────────────────────────────────────
-- Student cannot touch the protected key table.
do $$
begin
  begin
    perform * from app.question_keys limit 1;
    raise exception 'FAIL: student read app.question_keys';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Events are append-only: update is not even granted.
do $$
begin
  begin
    update public.events set correct = true where user_id = auth.uid();
    raise exception 'FAIL: student updated events';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Direct insert of a graded answer event is rejected by policy.
do $$
begin
  begin
    insert into public.events (event_id, user_id, type, question_id, chosen_key,
                               correct, client_ts)
    values (gen_random_uuid(), auth.uid(), 'answer',
            (select id from public.questions limit 1), 'b', true, now());
    raise exception 'FAIL: client forged a graded answer event';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- Session boundary events ARE directly insertable.
insert into public.events (event_id, user_id, type, client_ts)
values (gen_random_uuid(), :s1_uid, 'session_start', now());

-- Student 2: outsider sees nothing of the cohort.
set app.test_uid = :s2_uid;
insert into public.profiles (id, handle) values (:s2_uid, 'student_two');
do $$
begin
  if exists (select 1 from public.cohorts) then
    raise exception 'FAIL: outsider sees cohort';
  end if;
  if exists (select 1 from public.events) then
    raise exception 'FAIL: outsider sees other users events';
  end if;
  if exists (select 1 from public.leaderboard) then
    raise exception 'FAIL: outsider sees leaderboard';
  end if;
  if exists (select 1 from public.item_states) then
    raise exception 'FAIL: outsider sees item states';
  end if;
end $$;

-- Student (non-faculty) cannot author questions.
set app.test_uid = :s1_uid;
do $$
declare v uuid;
begin
  begin
    v := public.upsert_faculty_question(
      null, (select cohort_id from public.cohort_members where user_id = auth.uid() limit 1),
      'us_constitution', 'Sneaky?', '[{"key":"a","text":"A"},{"key":"b","text":"B"}]',
      'a', 'No.', 'https://example.gov', 3, null, 'published');
    raise exception 'FAIL: student authored a question';
  exception when others then
    if sqlerrm not like '%not faculty%' then raise; end if;
  end;
end $$;

-- ── Faculty authoring: draft -> published, cohort-scoped visibility ─────────
set app.test_uid = :f_uid;
do $$
declare
  v_cohort uuid; v_q uuid;
begin
  select cohort_id into v_cohort from public.cohort_members
    where user_id = auth.uid() and role = 'faculty' limit 1;
  v_q := public.upsert_faculty_question(
    null, v_cohort, 'us_constitution',
    'Which article establishes the judiciary?',
    '[{"key":"a","text":"Article I"},{"key":"b","text":"Article III"}]',
    'b', 'Article III vests the judicial power.',
    'https://constitution.congress.gov/constitution/article-3/',
    3, null, 'published');
  if v_q is null then raise exception 'FAIL: faculty upsert'; end if;
end $$;

-- Cohort member sees the faculty question; outsider does not.
set app.test_uid = :s1_uid;
do $$
begin
  if not exists (select 1 from public.questions where author = 'faculty') then
    raise exception 'FAIL: member cannot see faculty question';
  end if;
end $$;
set app.test_uid = :s2_uid;
do $$
begin
  if exists (select 1 from public.questions where author = 'faculty') then
    raise exception 'FAIL: outsider sees cohort question';
  end if;
end $$;

-- ── Redemption code: entitlement + auto-join ────────────────────────────────
reset role;
insert into public.redemption_codes (code, cohort_id, capability, max_uses)
select 'MDCFALL26', id, 'fcle', 100 from public.cohorts limit 1;

set role authenticated;
set app.test_uid = :s2_uid;
do $$
declare res jsonb;
begin
  res := public.redeem_code('MDCFALL26');
  if res ->> 'capability' <> 'fcle' then raise exception 'FAIL: redeem capability'; end if;
  if not exists (select 1 from public.entitlements
                 where user_id = auth.uid() and capability = 'fcle') then
    raise exception 'FAIL: entitlement not granted';
  end if;
  if not exists (select 1 from public.cohort_members where user_id = auth.uid()) then
    raise exception 'FAIL: code did not join cohort';
  end if;
end $$;

-- ── Efficacy rollup: faculty reads aggregate, student reads nothing ─────────
reset role;
select app.compute_cohort_rollup(id) from public.cohorts;

set role authenticated;
set app.test_uid = :f_uid;
do $$
declare r record;
begin
  select * into r from public.cohort_rollups order by computed_at desc limit 1;
  if r.cohort_id is null then raise exception 'FAIL: faculty cannot read rollup'; end if;
  if r.questions_answered < 80 then
    raise exception 'FAIL: rollup undercounts answers: %', r.questions_answered;
  end if;
  if (r.baseline_avg ->> 'score')::numeric <> 56.0 then
    raise exception 'FAIL: baseline avg wrong: %', r.baseline_avg;
  end if;
end $$;
set app.test_uid = :s1_uid;
do $$
begin
  if exists (select 1 from public.cohort_rollups) then
    raise exception 'FAIL: student reads rollups';
  end if;
end $$;

-- ── Anonymous read of published reference content ───────────────────────────
set role anon;
set app.test_uid = '';
do $$
begin
  if (select count(*) from public.questions) <> 100 then
    raise exception 'FAIL: anon should see exactly the 100 published system questions';
  end if;
  if (select count(*) from public.domains) <> 4 then
    raise exception 'FAIL: anon domains';
  end if;
end $$;

-- ── Faculty aggregates: weakness view + min-n floor ─────────────────────────
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare
  v_cohort uuid;
  v_created jsonb;
  n int;
begin
  select cohort_id into v_cohort from public.cohort_members
    where user_id = auth.uid() and role = 'faculty'
    order by joined_at asc limit 1;

  -- create_cohort RPC mints a class + join code.
  v_created := public.create_cohort('Civics Section B', '2027S');
  if length(v_created ->> 'join_code') <> 6 then
    raise exception 'FAIL: create_cohort join code';
  end if;

  -- Per-student-first (2026-08-26): on the default per_student policy the
  -- faculty already see individuals, so class statistics render at ANY
  -- size. Overview reports real activity even for a tiny class.
  perform 1 from public.cohort_overview(v_cohort)
    where students is not null and answers_total is not null;
  if not found then
    raise exception 'FAIL: per_student overview must report at any size';
  end if;

  -- Domain stats render for a tiny per_student cohort when asked.
  select count(*) into n from public.cohort_domain_stats(v_cohort, 1);
  if n = 0 then
    raise exception 'FAIL: per_student domain stats must render at any size';
  end if;

  -- The floor returns the moment the class goes aggregate_only: that is
  -- the one place where aggregates could be reversed into individuals.
  perform public.set_reporting_policy(v_cohort, 'aggregate_only', 'pseudonym');
  perform 1 from public.cohort_overview(v_cohort)
    where students is not null and answers_total is null
      and active_7d is null and mocks_completed is null;
  if not found then
    raise exception 'FAIL: aggregate_only keeps the small-class floor';
  end if;
  select count(*) into n from public.cohort_domain_stats(v_cohort, 1);
  if n <> 0 then
    raise exception 'FAIL: aggregate_only min_n clamp bypassed, got % rows', n;
  end if;
  select count(*) into n from public.cohort_top_misses(v_cohort, 1, 10);
  if n <> 0 then
    raise exception 'FAIL: aggregate_only top-misses clamp bypassed';
  end if;
  perform public.set_reporting_policy(v_cohort, 'per_student', 'roster');
end $$;

-- Students cannot call the faculty aggregates.
set app.test_uid = :s1_uid;
do $$
declare v_cohort uuid;
begin
  select cohort_id into v_cohort from public.cohort_members
    where user_id = auth.uid() limit 1;
  begin
    perform * from public.cohort_domain_stats(v_cohort, 1);
    raise exception 'FAIL: student read cohort stats';
  exception when others then
    if sqlerrm not like '%not faculty%' then raise; end if;
  end;
end $$;

-- ── Cohort attribution is scoped to STUDENT membership (regression) ─────────
-- Guards migration 20260710000100_cohort_attribution_student_scope.sql:
--   1. A student's graded activity is tagged to the cohort they joined as a
--      student (s1 joined exactly one class).
--   2. A faculty member's own practice is NOT attributed to the class they
--      teach -- it stays untagged (cohort_id null) so it can't pollute that
--      class's efficacy rollups.
set app.test_uid = :s1_uid;
do $$
declare v_student_cohort uuid; n_bad int;
begin
  select cohort_id into v_student_cohort from public.cohort_members
    where user_id = auth.uid() and role = 'student';
  -- Every graded answer event s1 produced must carry that student cohort.
  select count(*) into n_bad from public.events
    where user_id = auth.uid() and type = 'answer'
      and cohort_id is distinct from v_student_cohort;
  if n_bad <> 0 then
    raise exception 'FAIL: % student answer events not tagged to the student cohort', n_bad;
  end if;
  -- And the mock attempt itself.
  if exists (select 1 from public.mock_attempts
             where user_id = auth.uid()
               and cohort_id is distinct from v_student_cohort) then
    raise exception 'FAIL: mock_attempt not tagged to the student cohort';
  end if;
end $$;

set app.test_uid = :f_uid;
do $$
declare eid uuid := gen_random_uuid(); qid uuid; c uuid;
begin
  -- Faculty answers a published SYSTEM question (author is not 'faculty').
  select id into qid from public.questions
    where author is distinct from 'faculty' and stem like 'Domain 2 question 7?%';
  perform public.submit_answer(eid, qid, 'b', now());
  select cohort_id into c from public.events where event_id = eid;
  if c is not null then
    raise exception 'FAIL: faculty activity attributed to cohort % (must be null)', c;
  end if;
end $$;

-- ── Objective-level readiness (Tier 2, user_objective_readiness) ────────────
-- A question tagged to an objective feeds a per-objective rolling accuracy,
-- mirroring domain readiness one level deeper. Seed as owner (bypasses RLS),
-- then answer as the student and assert the derived accuracy.
reset role;
do $$
declare v_obj uuid; qa uuid; qb uuid;
begin
  insert into public.objectives (domain_id, code, description)
  values (1, 'test_obj_rolling', 'Objective readiness regression')
  returning id into v_obj;

  insert into public.questions (domain_id, objective_id, stem, options, citation, review_status)
  values (1, v_obj, 'Objective readiness A?',
          '[{"key":"a","text":"A"},{"key":"b","text":"B"}]',
          'https://constitution.congress.gov/', 'draft') returning id into qa;
  insert into app.question_keys (question_id, answer_key, explanation) values (qa, 'b', 'Because b.');
  update public.questions set review_status = 'published' where id = qa;

  insert into public.questions (domain_id, objective_id, stem, options, citation, review_status)
  values (1, v_obj, 'Objective readiness B?',
          '[{"key":"a","text":"A"},{"key":"b","text":"B"}]',
          'https://constitution.congress.gov/', 'draft') returning id into qb;
  insert into app.question_keys (question_id, answer_key, explanation) values (qb, 'b', 'Because b.');
  update public.questions set review_status = 'published' where id = qb;
end $$;

set role authenticated;
set app.test_uid = :s1_uid;
do $$
declare qa uuid; qb uuid; obj uuid; acc real; res jsonb;
begin
  select id, objective_id into qa, obj from public.questions where stem = 'Objective readiness A?';
  select id into qb from public.questions where stem = 'Objective readiness B?';

  res := public.submit_answer(gen_random_uuid(), qa, 'b', now());  -- correct
  res := public.submit_answer(gen_random_uuid(), qb, 'a', now());  -- wrong

  select accuracy into acc from public.user_objective_readiness
    where user_id = auth.uid() and objective_id = obj;
  if acc is null then
    raise exception 'FAIL: objective readiness row not written';
  end if;
  if abs(acc - 0.5) > 1e-6 then
    raise exception 'FAIL: objective accuracy should be 0.5 (1 of 2 correct), got %', acc;
  end if;
end $$;

-- An outsider cannot read another user's objective readiness.
set app.test_uid = :s2_uid;
do $$
begin
  if exists (select 1 from public.user_objective_readiness) then
    raise exception 'FAIL: outsider sees objective readiness';
  end if;
end $$;


-- ── Cross-device state: own-rows only (regression for 20260721000100) ───────
set app.test_uid = :s1_uid;
do $$
begin
  insert into public.card_states (user_id, card_id, stability, difficulty, reps, last_reviewed_at)
  values (auth.uid(), 'us-pres-washington', 3.2, 5.1, 4, now());
  insert into public.card_states (user_id, card_id, stability, difficulty, reps, last_reviewed_at)
  values (auth.uid(), 'us-pres-washington', 4.0, 5.0, 5, now())
  on conflict (user_id, card_id) do update
    set stability = excluded.stability, reps = excluded.reps,
        last_reviewed_at = excluded.last_reviewed_at, updated_at = now();
  if (select reps from public.card_states
      where user_id = auth.uid() and card_id = 'us-pres-washington') <> 5 then
    raise exception 'FAIL: card_states upsert did not apply';
  end if;
  insert into public.user_app_state (user_id, chapter_number, day_in_chapter, xp, deck_subscriptions)
  values (auth.uid(), 3, 2, 480, '{"us-delegation-fl": true}'::jsonb)
  on conflict (user_id) do update set xp = excluded.xp, updated_at = now();
end $$;

set app.test_uid = :s2_uid;
do $$
declare n int;
begin
  select count(*) into n from public.card_states;
  if n <> 0 then raise exception 'FAIL: outsider sees % card_states rows', n; end if;
  select count(*) into n from public.user_app_state;
  if n <> 0 then raise exception 'FAIL: outsider sees % user_app_state rows', n; end if;
  begin
    insert into public.card_states (user_id, card_id) values (gen_random_uuid(), 'evil');
    raise exception 'FAIL: outsider wrote another user''s card state';
  exception when insufficient_privilege or check_violation then null;
  end;
end $$;


-- ── Audit hardening regressions (20260722000100) ────────────────────────────
set app.test_uid = :s1_uid;
do $$
declare q1 uuid; s_before int; s_after int;
begin
  -- Leaderboard first-correct dedupe: re-answering an already-correct
  -- question with a fresh event id must not add another point.
  select id into q1 from public.questions where stem like 'Domain 1 question 1?%';
  select score into s_before from public.leaderboard where user_id = auth.uid();
  perform public.submit_answer(gen_random_uuid(), q1, 'b', now());
  select score into s_after from public.leaderboard where user_id = auth.uid();
  if s_after <> s_before then
    raise exception 'FAIL: repeat correct answer farmed the leaderboard (% -> %)', s_before, s_after;
  end if;
end $$;

-- Forged-cohort session events are rejected: s1 may not tag events with a
-- cohort they are not a student member of. Create the foreign cohort as
-- owner with a fixed id so the student block needs no RLS-blocked lookup.
reset role;
do $$
begin
  insert into public.cohorts (id, org_id, name, join_code)
  select '00000000-0000-4000-8000-00000000f0e1'::uuid, id,
         'Not My Class', 'ZZZZQ1'
  from public.orgs limit 1;
end $$;
set role authenticated;
set app.test_uid = :s1_uid;
do $$
begin
  begin
    insert into public.events (event_id, user_id, cohort_id, type, client_ts)
    values (gen_random_uuid(), auth.uid(),
            '00000000-0000-4000-8000-00000000f0e1'::uuid,
            'session_start', now());
    raise exception 'FAIL: forged-cohort session event accepted';
  exception when insufficient_privilege or check_violation then null;
  end;
end $$;


-- ── Live sessions: full lifecycle (20260723000100) ──────────────────────────
set app.test_uid = :f_uid;
do $$
declare
  v_cohort uuid; q1 uuid; q2 uuid; qc uuid; v_sess jsonb; v_id uuid;
  v_state jsonb; v_q jsonb; v_rev jsonb;
begin
  select cohort_id into v_cohort from public.cohort_members
   where user_id = auth.uid() and role = 'faculty' limit 1;

  -- Faculty authors a cohort question, immediately session-ready.
  qc := public.create_cohort_question(
    v_cohort, 1::smallint, 'Instructor question: which branch makes laws?',
    '[{"key":"a","text":"Legislative"},{"key":"b","text":"Executive"}]'::jsonb,
    'a', 'Article I.', null);

  select id into q1 from public.questions where stem like 'Domain 1 question 1?%';
  select id into q2 from public.questions where stem like 'Domain 1 question 2?%';

  v_sess := public.create_live_session(
    v_cohort, 'Smoke session',
    jsonb_build_array(q1::text, q2::text, qc::text), 10);
  v_id := (v_sess ->> 'id')::uuid;
  if (v_sess ->> 'question_count')::int <> 3 then
    raise exception 'FAIL: session question count';
  end if;

  -- lobby -> question 0
  v_state := public.advance_live_session(v_id);
  if v_state ->> 'status' <> 'question' or (v_state ->> 'index')::int <> 0 then
    raise exception 'FAIL: advance to first question, got %', v_state;
  end if;
  perform set_config('app.smoke_session', v_id::text, false);
  perform set_config('app.smoke_q1', q1::text, false);
end $$;

-- Student answers while the question is open.
set app.test_uid = :s1_uid;
do $$
declare v_id uuid; q1 uuid; v_q jsonb; v_res jsonb;
begin
  v_id := current_setting('app.smoke_session')::uuid;
  q1 := current_setting('app.smoke_q1')::uuid;
  v_q := public.get_live_question(v_id);
  if v_q ->> 'status' <> 'question' then
    raise exception 'FAIL: student should see an open question';
  end if;
  if (v_q -> 'question') ? 'answer_key' then
    raise exception 'FAIL: live question leaked a key field';
  end if;
  v_res := public.submit_live_answer(v_id, q1, 'b');  -- correct per seed
  if not (v_res ->> 'accepted')::boolean then
    raise exception 'FAIL: answer not accepted';
  end if;
  -- Second answer is silently ignored (first is final). Students no
  -- longer have direct SELECT on live_answers; the dedupe is asserted as
  -- owner just below.
  perform public.submit_live_answer(v_id, q1, 'a');
  -- Students cannot drive the session.
  begin
    perform public.advance_live_session(v_id);
    raise exception 'FAIL: student advanced the session';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  -- Standings are hidden while the question is open.
  begin
    perform * from public.live_scoreboard(v_id);
    raise exception 'FAIL: standings visible mid-question';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- Owner-role check: the double-submit stored exactly one answer.
reset role;
do $$
declare v_id uuid; q1 uuid; n int;
begin
  v_id := current_setting('app.smoke_session')::uuid;
  q1 := current_setting('app.smoke_q1')::uuid;
  select count(*) into n from public.live_answers
   where session_id = v_id and question_id = q1;
  if n <> 1 then raise exception 'FAIL: duplicate live answer stored (%)', n; end if;
end $$;
set role authenticated;
set app.test_uid = :s1_uid;

-- Reveal, standings, wrap-up.
set app.test_uid = :f_uid;
do $$
declare
  v_id uuid; v_state jsonb; v_rev jsonb; r record; n int := 0;
begin
  v_id := current_setting('app.smoke_session')::uuid;
  v_state := public.advance_live_session(v_id);  -- question -> reveal
  if v_state ->> 'status' <> 'reveal' then
    raise exception 'FAIL: expected reveal, got %', v_state;
  end if;
  v_rev := public.live_reveal(v_id);
  if v_rev ->> 'correct_key' is null then
    raise exception 'FAIL: reveal missing correct key';
  end if;
  for r in select * from public.live_scoreboard(v_id) loop
    n := n + 1;
    if r.rank = 1 and (r.score < 100 or r.correct_count <> 1) then
      raise exception 'FAIL: leader score wrong: % / %', r.score, r.correct_count;
    end if;
  end loop;
  if n < 1 then raise exception 'FAIL: empty scoreboard after reveal'; end if;

  -- reveal -> q2 -> reveal -> q3 -> reveal -> ended
  perform public.advance_live_session(v_id);
  perform public.advance_live_session(v_id);
  perform public.advance_live_session(v_id);
  perform public.advance_live_session(v_id);
  v_state := public.advance_live_session(v_id);
  if v_state ->> 'status' <> 'ended' then
    raise exception 'FAIL: session should have ended, got %', v_state;
  end if;
  if (select count(*) from public.live_session_stats(v_id)) <> 3 then
    raise exception 'FAIL: wrap-up stats question count';
  end if;
end $$;

-- A true outsider (s2 was auto-joined by the redemption test earlier)
-- can neither see nor join the session.
reset role;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-000000000003', 's3@example.edu')
  on conflict do nothing;
set role authenticated;
set app.test_uid = '00000000-0000-0000-0000-000000000003';
insert into public.profiles (id, handle)
  values ('00000000-0000-0000-0000-000000000003', 'outsider_three')
  on conflict do nothing;
do $$
declare v_id uuid;
begin
  v_id := current_setting('app.smoke_session')::uuid;
  if exists (select 1 from public.live_sessions where id = v_id) then
    raise exception 'FAIL: outsider sees the live session row';
  end if;
  begin
    perform public.get_live_question(v_id);
    raise exception 'FAIL: outsider fetched a live question';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;


-- ── Roster identity + faculty gating + presence (20260723000200) ────────────
-- s1 sets a roster name; only faculty see it in reports.
set app.test_uid = :s1_uid;
do $$
declare v_cohort uuid;
begin
  select cohort_id into v_cohort from public.cohort_members
   where user_id = auth.uid() and role = 'student' limit 1;
  perform public.set_roster_name(v_cohort, 'Jordan Alvarez');
end $$;

-- Presence: joining the smoke session recorded participants, and the
-- identified report resolves the roster name for faculty.
set app.test_uid = :f_uid;
do $$
declare v_id uuid; r record; found_name boolean := false;
begin
  v_id := current_setting('app.smoke_session')::uuid;
  perform public.enter_live_session(v_id);
exception when others then
  null; -- session is ended by now; presence came from live answers below
end $$;
do $$
declare v_id uuid; r record; found_name boolean := false;
begin
  v_id := current_setting('app.smoke_session')::uuid;
  for r in select * from public.live_session_report(v_id) loop
    if r.roster_name = 'Jordan Alvarez' then found_name := true; end if;
  end loop;
  if not found_name then
    raise exception 'FAIL: session report missing roster name';
  end if;
  perform 1 from public.cohort_student_progress(
    (select cohort_id from public.live_sessions where id = v_id))
    where roster_name = 'Jordan Alvarez' and answers_total >= 0;
  if not found then
    raise exception 'FAIL: student progress missing roster row';
  end if;
end $$;

-- Students cannot call the identified views.
set app.test_uid = :s1_uid;
do $$
declare v_id uuid;
begin
  v_id := current_setting('app.smoke_session')::uuid;
  begin
    perform * from public.live_session_report(v_id);
    raise exception 'FAIL: student read the identified session report';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform * from public.cohort_student_progress(
      (select cohort_id from public.cohort_members
        where user_id = auth.uid() limit 1));
    raise exception 'FAIL: student read identified progress';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- Faculty gating: the fresh outsider cannot create a cohort, then can
-- after redeeming an invite minted by grandfathered faculty.
set app.test_uid = :f_uid;
do $$
begin
  perform set_config('app.smoke_invite', public.mint_faculty_invite('smoke'), false);
end $$;
set app.test_uid = '00000000-0000-0000-0000-000000000003';
do $$
declare res jsonb;
begin
  begin
    res := public.create_cohort('Sneaky Class', null);
    raise exception 'FAIL: unverified user created a cohort';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  perform public.redeem_faculty_invite(current_setting('app.smoke_invite'));
  res := public.create_cohort('New Faculty Class', '2026F');
  if res ->> 'join_code' is null then
    raise exception 'FAIL: verified faculty could not create a cohort';
  end if;
  begin
    perform public.redeem_faculty_invite(current_setting('app.smoke_invite'));
    raise exception 'FAIL: exhausted invite redeemed twice';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;


-- ── Admin, history, rollups, live scoring (20260724000100) ──────────────────
reset role;
insert into app.admins (user_id, note)
values (:f_uid, 'smoke admin') on conflict do nothing;
set role authenticated;

-- Live scoring fold: the smoke session ended earlier (advance now calls the
-- finalizer). s1 answered q1 correctly live, but had ALREADY answered that
-- question correctly in practice, so the fold must create the event and
-- award nothing (first-correct-ever dedupe holds across contexts).
-- Faculty cannot read raw events (FERPA posture), so the existence check
-- runs as the student who owns the event, and counts run as owner.
set app.test_uid = :s1_uid;
do $$
declare v_id uuid; v_q uuid;
begin
  v_id := current_setting('app.smoke_session')::uuid;
  v_q := current_setting('app.smoke_q1')::uuid;
  -- event_id is now random (griefing fix), so match by content: this
  -- student's folded answer for the first live question exists as an event.
  if not exists (
    select 1 from public.events
     where user_id = auth.uid() and question_id = v_q and type = 'answer') then
    raise exception 'FAIL: live answer did not fold into events';
  end if;
end $$;

reset role;
do $$
declare n_before int;
begin
  select count(*) into n_before from public.events;
  perform set_config('app.smoke_evcount', n_before::text, false);
end $$;
set role authenticated;
set app.test_uid = :f_uid;
do $$
begin
  perform public.end_live_session(
    current_setting('app.smoke_session')::uuid);  -- replay: idempotent
end $$;
reset role;
do $$
declare n_after int;
begin
  select count(*) into n_after from public.events;
  if n_after <> current_setting('app.smoke_evcount')::int then
    raise exception 'FAIL: replaying session end duplicated events';
  end if;
end $$;
set role authenticated;
set app.test_uid = :f_uid;

-- Session history lists the ended session with participants + accuracy.
do $$
declare v_id uuid; r record; ok boolean := false;
begin
  v_id := current_setting('app.smoke_session')::uuid;
  for r in select * from public.cohort_live_sessions(
    (select cohort_id from public.live_sessions where id = v_id)) loop
    if r.session_id = v_id and r.status = 'ended' and r.participants >= 1 then
      ok := true;
    end if;
  end loop;
  if not ok then raise exception 'FAIL: session history missing ended session'; end if;
end $$;

-- Cross-class rollup: one row per taught cohort. Per-student-first
-- (2026-08-26): per_student classes report at any size; the floor lives
-- in the aggregate_only path, asserted in its own section below.
do $$
declare n int := 0; r record;
begin
  for r in select * from public.my_faculty_overview() loop
    n := n + 1;
  end loop;
  if n < 1 then raise exception 'FAIL: faculty overview empty'; end if;
end $$;

-- Admin surfaces: work for the admin, rejected for a student.
do $$
declare v jsonb; n int;
begin
  v := public.admin_overview();
  if (v ->> 'users')::int < 3 then
    raise exception 'FAIL: admin overview user count, got %', v;
  end if;
  select count(*) into n from public.admin_list_cohorts();
  if n < 2 then raise exception 'FAIL: admin cohort list, got %', n; end if;
  select count(*) into n from public.admin_search_users('student');
  if n < 1 then raise exception 'FAIL: admin user search'; end if;
  select count(*) into n from public.admin_list_invites();
  if n < 1 then raise exception 'FAIL: admin invite list'; end if;
  select count(*) into n from public.admin_list_live_sessions();
  if n < 1 then raise exception 'FAIL: admin session list'; end if;
end $$;

set app.test_uid = :s1_uid;
do $$
begin
  begin
    perform public.admin_overview();
    raise exception 'FAIL: student read the admin overview';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  if public.am_admin() then
    raise exception 'FAIL: student claims admin';
  end if;
end $$;


-- ── Push tokens (20260724000200) ────────────────────────────────────────────
set app.test_uid = :s1_uid;
do $$
begin
  perform public.register_push_token(repeat('a', 64), 'production');
  if (select count(*) from public.push_tokens where user_id = auth.uid()) <> 1 then
    raise exception 'FAIL: token not registered';
  end if;
  -- re-register updates, does not duplicate
  perform public.register_push_token(repeat('a', 64), 'sandbox');
  if (select count(*) from public.push_tokens where user_id = auth.uid()) <> 1 then
    raise exception 'FAIL: token duplicated on re-register';
  end if;
  if (select environment from public.push_tokens where user_id = auth.uid())
     <> 'sandbox' then
    raise exception 'FAIL: environment not updated';
  end if;
  begin
    perform public.register_push_token('short', 'production');
    raise exception 'FAIL: accepted a too-short token';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

set app.test_uid = :s2_uid;
do $$
begin
  if exists (select 1 from public.push_tokens) then
    raise exception 'FAIL: outsider sees another user token';
  end if;
end $$;


-- ── Class announcements (20260724000300) ────────────────────────────────────
set app.test_uid = :f_uid;
do $$
declare v_cohort uuid; res jsonb; i int;
begin
  select cohort_id into v_cohort from public.cohort_members
   where user_id = auth.uid() and role = 'faculty' limit 1;
  res := public.send_class_announcement(v_cohort, 'Quiz Friday, bring the study guide.');
  if res ->> 'id' is null then raise exception 'FAIL: announcement not created'; end if;
  -- empty body rejected
  begin
    perform public.send_class_announcement(v_cohort, '   ');
    raise exception 'FAIL: empty announcement accepted';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  -- hourly rate limit (5/hour): 4 more ok, 6th fails
  for i in 1..4 loop
    perform public.send_class_announcement(v_cohort, 'note ' || i);
  end loop;
  begin
    perform public.send_class_announcement(v_cohort, 'one too many');
    raise exception 'FAIL: hourly announcement limit not enforced';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- a student cannot send to their own cohort
set app.test_uid = :s1_uid;
do $$
declare v_cohort uuid;
begin
  select cohort_id into v_cohort from public.cohort_members
   where user_id = auth.uid() and role = 'student' limit 1;
  begin
    perform public.send_class_announcement(v_cohort, 'i am not the teacher');
    raise exception 'FAIL: student sent a class announcement';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  -- but a member CAN read the class inbox
  if (select count(*) from public.class_announcements where cohort_id = v_cohort) < 1 then
    raise exception 'FAIL: member cannot read class announcements';
  end if;
end $$;


-- ── Audit-2 hardening (20260724000400) ──────────────────────────────────────
-- A student cannot read roster_name off the table directly (column revoke),
-- but can read their own via the RPC.
set app.test_uid = :s1_uid;
do $$
declare v_cohort uuid; v_name text;
begin
  select cohort_id into v_cohort from public.cohort_members
   where user_id = auth.uid() and role = 'student' limit 1;
  begin
    perform roster_name from public.cohort_members
     where cohort_id = v_cohort;
    raise exception 'FAIL: student read roster_name column directly';
  exception
    when insufficient_privilege then null;
    when others then
      if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  v_name := public.my_roster_name(v_cohort);
  if v_name is null or v_name = '' then
    raise exception 'FAIL: my_roster_name returned nothing for own row';
  end if;
  -- other non-sensitive columns still selectable
  perform user_id, role from public.cohort_members where cohort_id = v_cohort;
end $$;

-- A student has no direct SELECT on live_answers at all now.
do $$
declare n int;
begin
  select count(*) into n from public.live_answers;
  if n <> 0 then
    raise exception 'FAIL: student still reads live_answers rows (got %)', n;
  end if;
end $$;

-- push token cap: registering 7 tokens leaves at most 5.
do $$
declare i int;
begin
  for i in 1..7 loop
    perform public.register_push_token('tok' || i || repeat('x', 40), 'production');
  end loop;
  if (select count(*) from public.push_tokens where user_id = auth.uid()) > 5 then
    raise exception 'FAIL: push token cap not enforced';
  end if;
end $$;


-- ── Account management (20260724000500) ─────────────────────────────────────
set app.test_uid = :s1_uid;
do $$
declare res jsonb;
begin
  res := public.update_my_profile('jordan_a', 'Example College', 3::smallint);
  if res ->> 'handle' <> 'jordan_a' then raise exception 'FAIL: handle not updated'; end if;
  if (res ->> 'avatar_id')::int <> 3 then raise exception 'FAIL: avatar not set'; end if;
  -- bad handle rejected
  begin
    perform public.update_my_profile('no', null, null);
    raise exception 'FAIL: accepted a too-short handle';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  -- avatar out of range rejected
  begin
    perform public.update_my_profile(null, null, 99::smallint);
    raise exception 'FAIL: accepted an out-of-range avatar';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- handle collision with another user is rejected
set app.test_uid = :s2_uid;
do $$
begin
  begin
    perform public.update_my_profile('jordan_a', null, null);
    raise exception 'FAIL: duplicate handle accepted';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- display names with spaces (20260927000100): real names save, whitespace
-- collapses, markup and doubled-up junk stay out, uniqueness ignores case.
do $$
declare res jsonb;
begin
  res := public.update_my_profile('  José   O''Brien-Díaz ', null, null);
  if res ->> 'handle' <> 'José O''Brien-Díaz' then
    raise exception 'FAIL: spaced name not saved and normalized (got %)', res ->> 'handle';
  end if;
  begin
    perform public.update_my_profile('<b>bold</b>', null, null);
    raise exception 'FAIL: accepted markup in a display name';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.update_my_profile(repeat('a', 31), null, null);
    raise exception 'FAIL: accepted a 31-character display name';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.update_my_profile('JORDAN_A', null, null);
    raise exception 'FAIL: case-variant duplicate accepted';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- account deletion cascades: create a throwaway user, give them a token +
-- membership, delete, assert everything is gone.
reset role;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000de', 'delete_me@example.edu')
  on conflict do nothing;
set role authenticated;
set app.test_uid = '00000000-0000-0000-0000-0000000000de';
insert into public.profiles (id, handle) values (auth.uid(), 'delete_me_now')
  on conflict do nothing;
do $$
begin
  perform public.register_push_token(repeat('d', 40), 'production');
  perform public.delete_my_account();
end $$;
reset role;
do $$
begin
  if exists (select 1 from public.profiles
             where id = '00000000-0000-0000-0000-0000000000de') then
    raise exception 'FAIL: profile survived account deletion';
  end if;
  if exists (select 1 from public.push_tokens
             where user_id = '00000000-0000-0000-0000-0000000000de') then
    raise exception 'FAIL: push token survived account deletion';
  end if;
  if exists (select 1 from auth.users
             where id = '00000000-0000-0000-0000-0000000000de') then
    raise exception 'FAIL: auth user survived account deletion';
  end if;
end $$;
set role authenticated;

-- ── TA role (20260821000100) ────────────────────────────────────────────────
\set ta_uid '''00000000-0000-0000-0000-0000000000a1'''
reset role;
insert into auth.users (id, email) values (:ta_uid, 'ta@example.edu');
set role authenticated;
set app.test_uid = :ta_uid;
insert into public.profiles (id, handle) values (:ta_uid, 'ta_person');

-- Faculty adds the TA by email.
set app.test_uid = :f_uid;
select public.add_cohort_ta(
  (select id from public.cohorts where name = 'Civics Section A'), 'ta@example.edu');

do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  if (select role from public.cohort_members
       where cohort_id = v_cohort
         and user_id = '00000000-0000-0000-0000-0000000000a1') <> 'ta' then
    raise exception 'FAIL: TA row not created';
  end if;
  if public.my_cohort_role(v_cohort) <> 'faculty' then
    raise exception 'FAIL: my_cohort_role wrong for faculty';
  end if;
end $$;

-- TA can drive a live session and read aggregates.
set app.test_uid = :ta_uid;
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  v_session jsonb;
begin
  if public.my_cohort_role(v_cohort) <> 'ta' then
    raise exception 'FAIL: my_cohort_role wrong for TA';
  end if;
  v_session := public.create_live_session(
    v_cohort, 'TA quiz',
    (select jsonb_agg(id) from (select id from public.questions
       where cohort_id is null and review_status = 'published'
       limit 3) q),
    20);
  perform public.advance_live_session((v_session ->> 'id')::uuid);
  perform public.end_live_session((v_session ->> 'id')::uuid);
  perform public.cohort_domain_stats(v_cohort, 1);
  perform public.cohort_overview(v_cohort);
  perform public.cohort_live_sessions(v_cohort);
  if not exists (select 1 from public.my_faculty_overview()) then
    raise exception 'FAIL: TA missing their class in my_faculty_overview';
  end if;
end $$;

-- TA is blocked from per-student surfaces, invites, and authoring.
do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  begin
    perform * from public.cohort_student_progress(v_cohort);
    raise exception 'FAIL: TA read per-student progress';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.mint_faculty_invite('nope');
    raise exception 'FAIL: TA minted an invite';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.create_cohort_question(
      v_cohort, (select id from public.domains order by id limit 1),
      'TA question that must fail?',
      '[{"key":"a","text":"A"},{"key":"b","text":"B"}]', 'a');
    raise exception 'FAIL: TA authored a question';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- Demote and confirm.
set app.test_uid = :f_uid;
select public.remove_cohort_ta(
  (select id from public.cohorts where name = 'Civics Section A'),
  '00000000-0000-0000-0000-0000000000a1');
do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  if (select role from public.cohort_members
       where cohort_id = v_cohort
         and user_id = '00000000-0000-0000-0000-0000000000a1') <> 'student' then
    raise exception 'FAIL: removed TA should become a student';
  end if;
end $$;

-- ── Reporting policy chokepoint (20260821000200) ────────────────────────────
set app.test_uid = :f_uid;

-- Default per_student: named rows with student_ref = user_id.
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  r record;
begin
  select * into r from public.cohort_student_progress(v_cohort) limit 1;
  if r.user_id is null or r.student_ref <> r.user_id::text then
    raise exception 'FAIL: per_student rows must carry user_id and matching ref';
  end if;
end $$;

-- Pseudonymous: stable pseudonym, no user_id, no roster name.
select public.set_reporting_policy(
  (select id from public.cohorts where name = 'Civics Section A'),
  'pseudonymous', 'pseudonym');
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  r record; r2 record;
begin
  select * into r from public.cohort_student_progress(v_cohort)
   order by student_ref limit 1;
  if r.user_id is not null then
    raise exception 'FAIL: pseudonymous rows must not expose user_id';
  end if;
  if r.roster_name not like 'Student %' then
    raise exception 'FAIL: pseudonymous rows must use pseudonyms, got %', r.roster_name;
  end if;
  select * into r2 from public.cohort_student_progress(v_cohort)
   order by student_ref limit 1;
  if r.student_ref <> r2.student_ref then
    raise exception 'FAIL: pseudonyms must be stable across calls';
  end if;
  if (public.get_reporting_policy(v_cohort) ->> 'effective') <> 'pseudonymous' then
    raise exception 'FAIL: get_reporting_policy effective mismatch';
  end if;
end $$;

-- Aggregate only: per-student RPCs refuse.
select public.set_reporting_policy(
  (select id from public.cohorts where name = 'Civics Section A'),
  'aggregate_only', 'pseudonym');
do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  begin
    perform * from public.cohort_student_progress(v_cohort);
    raise exception 'FAIL: aggregate_only cohort returned per-student rows';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- Students cannot set policy; exports are logged.
select public.set_reporting_policy(
  (select id from public.cohorts where name = 'Civics Section A'),
  'per_student', 'roster');
set app.test_uid = :s1_uid;
do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  begin
    perform public.set_reporting_policy(v_cohort, 'per_student', 'roster');
    raise exception 'FAIL: student set reporting policy';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
set app.test_uid = :f_uid;
select public.log_report_export(
  (select id from public.cohorts where name = 'Civics Section A'), 'csv_progress');
reset role;
do $$
begin
  if (select count(*) from app.export_log) < 1 then
    raise exception 'FAIL: export was not logged';
  end if;
end $$;
set role authenticated;

-- ── Analytics RPCs (20260821000300) ─────────────────────────────────────────
set app.test_uid = :f_uid;
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  v_trend int;
  r record;
  v_dd jsonb;
begin
  select count(*) into v_trend
    from public.cohort_engagement_trend(v_cohort, 14);
  if v_trend <> 14 then
    raise exception 'FAIL: trend must return one row per day, got %', v_trend;
  end if;

  -- With threshold 1.01 every student is at risk, so rows must come back
  -- with identity, readiness, and activity fields populated.
  select * into r from public.at_risk_students(v_cohort, 1.01) limit 1;
  if r.student_ref is null or r.display_name is null then
    raise exception 'FAIL: at_risk_students returned incomplete rows';
  end if;

  v_dd := public.student_drilldown(v_cohort, r.student_ref);
  if v_dd -> 'identity' is null or v_dd -> 'domains' is null
     or v_dd -> 'activity' is null or v_dd -> 'suggestions' is null
     or v_dd -> 'weak_objectives' is null or v_dd -> 'live_sessions' is null
     or v_dd -> 'mocks' is null then
    raise exception 'FAIL: student_drilldown missing keys: %', v_dd;
  end if;
end $$;

-- Policy applies: pseudonymous refs resolve, aggregate_only refuses.
select public.set_reporting_policy(
  (select id from public.cohorts where name = 'Civics Section A'),
  'pseudonymous', 'pseudonym');
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  r record;
  v_dd jsonb;
begin
  select * into r from public.at_risk_students(v_cohort, 1.01) limit 1;
  if r.student_ref not like 'Student %' then
    raise exception 'FAIL: pseudonymous at-risk rows must use pseudonyms';
  end if;
  v_dd := public.student_drilldown(v_cohort, r.student_ref);
  if v_dd -> 'identity' ->> 'display_name' <> r.student_ref then
    raise exception 'FAIL: drilldown must resolve pseudonym refs';
  end if;
end $$;
select public.set_reporting_policy(
  (select id from public.cohorts where name = 'Civics Section A'),
  'aggregate_only', 'pseudonym');
do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  begin
    perform * from public.at_risk_students(v_cohort, 1.01);
    raise exception 'FAIL: aggregate_only cohort listed at-risk students';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
select public.set_reporting_policy(
  (select id from public.cohorts where name = 'Civics Section A'),
  'per_student', 'roster');

-- ── Guest live join (20260821000400) ────────────────────────────────────────
-- A guest (anonymous auth) joins by code, answers, appears on the
-- scoreboard by display name, and is excluded from cohort analytics.
\set g_uid '''00000000-0000-0000-0000-0000000000b1'''
reset role;
insert into auth.users (id, email) values (:g_uid, null);
set role authenticated;

set app.test_uid = :f_uid;
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  v_session jsonb;
begin
  v_session := public.create_live_session(
    v_cohort, 'Guest-joinable quiz',
    (select jsonb_agg(id) from (select id from public.questions
       where cohort_id is null and review_status = 'published'
       limit 2) q), 20, true);
  perform set_config('app.test_session', v_session ->> 'id', false);
  perform set_config('app.test_join_code', v_session ->> 'join_code', false);
  perform public.advance_live_session((v_session ->> 'id')::uuid);
end $$;

set app.test_uid = :g_uid;
do $$
declare
  v_join jsonb;
  v_session uuid := current_setting('app.test_session')::uuid;
  v_q jsonb;
begin
  v_join := public.join_live_session_guest(
    current_setting('app.test_join_code'), 'Alex R');
  if (v_join ->> 'id')::uuid <> v_session then
    raise exception 'FAIL: guest join returned wrong session';
  end if;
  v_q := public.get_live_question(v_session);
  perform public.submit_live_answer(
    v_session, (v_q -> 'question' ->> 'id')::uuid, 'b');
end $$;

-- Guest is on the scoreboard by display name (faculty view during question).
set app.test_uid = :f_uid;
do $$
declare v_session uuid := current_setting('app.test_session')::uuid;
begin
  if not exists (select 1 from public.live_scoreboard(v_session)
                  where handle = 'Alex R') then
    raise exception 'FAIL: guest missing from scoreboard by display name';
  end if;
  perform public.advance_live_session(v_session); -- reveal
  perform public.advance_live_session(v_session); -- question 2
  perform public.advance_live_session(v_session); -- reveal
  perform public.advance_live_session(v_session); -- ended + finalize
end $$;

-- Finalize must NOT have folded the guest into cohort events/leaderboard.
reset role;
do $$
begin
  if exists (select 1 from public.events
              where user_id = '00000000-0000-0000-0000-0000000000b1') then
    raise exception 'FAIL: guest answers leaked into cohort events';
  end if;
  if exists (select 1 from public.leaderboard
              where user_id = '00000000-0000-0000-0000-0000000000b1') then
    raise exception 'FAIL: guest leaked into leaderboard';
  end if;
end $$;

-- Purge removes stale guest data.
update public.live_participants set joined_at = now() - interval '60 days'
 where is_guest;
update public.live_answers a set created_at = now() - interval '60 days'
  from public.live_participants lp
 where lp.session_id = a.session_id and lp.user_id = a.user_id and lp.is_guest;
select app.purge_live_guest_data();
do $$
begin
  if exists (select 1 from public.live_participants where is_guest) then
    raise exception 'FAIL: purge left guest participants behind';
  end if;
  if exists (select 1 from public.profiles
              where id = '00000000-0000-0000-0000-0000000000b1') then
    raise exception 'FAIL: purge left the guest profile behind';
  end if;
end $$;
set role authenticated;

-- ── Readiness v2: shrunk, windowed, versioned (20260824000100) ─────────────
reset role;
do $$
declare
  r record;
  v_rows int := 0;
begin
  if length(app.readiness_model_version()) < 3 then
    raise exception 'FAIL: readiness model version missing';
  end if;
  -- s1 has real graded history from earlier sections. Shrinkage bounds:
  -- readiness always in (0,1) and NEVER 1.0 even at perfect raw accuracy.
  for r in select * from app.readiness_v2('00000000-0000-0000-0000-000000000001') loop
    v_rows := v_rows + 1;
    if r.readiness <= 0.0 or r.readiness >= 0.95 then
      raise exception 'FAIL: readiness % out of shrunk bounds', r.readiness;
    end if;
    if r.answers > 0 and r.correct = r.answers and r.readiness >= 1.0 then
      raise exception 'FAIL: perfect raw accuracy must still shrink';
    end if;
  end loop;
  if v_rows <> 4 then
    raise exception 'FAIL: readiness_v2 must return one row per domain, got %', v_rows;
  end if;
  -- A student with no evidence sits at the 0.40 prior exactly.
  if exists (select 1 from app.readiness_v2('00000000-0000-0000-0000-0000000000a1')
              where abs(readiness - 0.40) > 0.01) then
    raise exception 'FAIL: zero-evidence readiness must equal the prior';
  end if;
end $$;

-- The at-risk list reads v2: the evidence-free student shows ~0.40 overall.
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  r record;
begin
  select * into r from public.at_risk_students(v_cohort, 1.01)
   where student_ref = '00000000-0000-0000-0000-0000000000a1';
  if r.student_ref is null then
    raise exception 'FAIL: evidence-free student missing from at-risk list';
  end if;
  if abs(r.overall_readiness - 0.40) > 0.01 then
    raise exception 'FAIL: evidence-free overall readiness was %', r.overall_readiness;
  end if;
  if r.weakest_domain_name is null then
    raise exception 'FAIL: weakest domain must always resolve under v2';
  end if;
end $$;

-- ── Canary, baselines, demo quarantine (20260824000200) ─────────────────────
reset role;

-- Canary passes on a clean database.
do $$
declare v_failures jsonb;
begin
  perform app.run_measurement_canary();
  select failures into v_failures from app.canary_runs
   order by id desc limit 1;
  if (select ok from app.canary_runs order by id desc limit 1) is not true then
    raise exception 'FAIL: canary must pass on a clean db: %', v_failures;
  end if;
end $$;

-- Canary catches a tampered grading row, then passes again after revert.
do $$
declare
  v_event uuid;
begin
  select event_id into v_event from public.events
   where type = 'answer' and correct is not null
   order by server_ts asc limit 1;
  update public.events set correct = not correct where event_id = v_event;
  perform app.run_measurement_canary();
  if (select ok from app.canary_runs order by id desc limit 1) then
    raise exception 'FAIL: canary missed a tampered grading row';
  end if;
  update public.events set correct = not correct where event_id = v_event;
  perform app.run_measurement_canary();
  if not (select ok from app.canary_runs order by id desc limit 1) then
    raise exception 'FAIL: canary must recover after revert';
  end if;
end $$;

-- Baselines refuse below the 5-student floor.
do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  begin
    perform app.capture_cohort_baseline(v_cohort);
    raise exception 'FAIL: baseline captured below the 5-student floor';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- With 5 students the baseline captures, aggregate-only.
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c1', 'c1@example.edu'),
  ('00000000-0000-0000-0000-0000000000c2', 'c2@example.edu');
insert into public.profiles (id, handle) values
  ('00000000-0000-0000-0000-0000000000c1', 'extra_one'),
  ('00000000-0000-0000-0000-0000000000c2', 'extra_two');
insert into public.cohort_members (cohort_id, user_id, role)
select c.id, u.uid, 'student'
  from public.cohorts c,
       (values ('00000000-0000-0000-0000-0000000000c1'::uuid),
               ('00000000-0000-0000-0000-0000000000c2'::uuid)) u(uid)
 where c.name = 'Civics Section A';
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  b record;
begin
  perform app.capture_cohort_baseline(v_cohort);
  select * into b from app.cohort_baselines where cohort_id = v_cohort;
  if b.cohort_id is null then raise exception 'FAIL: baseline missing'; end if;
  if b.students < 5 then raise exception 'FAIL: baseline student count wrong'; end if;
  if b.distribution::text ~ '[0-9a-f]{8}-[0-9a-f]{4}' then
    raise exception 'FAIL: baseline must not contain student identifiers';
  end if;
  -- Idempotent: a second capture must not overwrite the first.
  perform app.capture_cohort_baseline(v_cohort);
  if (select count(*) from app.cohort_baselines where cohort_id = v_cohort) <> 1 then
    raise exception 'FAIL: baseline must capture exactly once';
  end if;
end $$;

-- Students cannot trigger captures through the RPC.
set role authenticated;
set app.test_uid = :s1_uid;
do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  begin
    perform public.capture_cohort_baseline(v_cohort);
    raise exception 'FAIL: student captured a baseline';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
reset role;

-- Demo cohorts produce no rollups and no baselines.
do $$
declare
  v_demo uuid;
begin
  insert into public.cohorts (name, term, created_by, is_demo)
  values ('DEMO smoke cohort', 'DEMO', '00000000-0000-0000-0000-00000000000f', true)
  returning id into v_demo;
  perform app.compute_all_cohort_rollups();
  if exists (select 1 from public.cohort_rollups where cohort_id = v_demo) then
    raise exception 'FAIL: demo cohort leaked into rollups';
  end if;
  perform app.capture_due_baselines();
  if exists (select 1 from app.cohort_baselines where cohort_id = v_demo) then
    raise exception 'FAIL: demo cohort leaked into baselines';
  end if;
  begin
    perform app.capture_cohort_baseline(v_demo);
    raise exception 'FAIL: manual baseline captured for a demo cohort';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
set role authenticated;

-- ── Class pulse + distribution (20260826000100) ─────────────────────────────
-- Civics Section A has exactly 5 students by this point (s1, s2, the demoted
-- TA, c1, c2), so it clears the k-anonymity floor.
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  v_pulse jsonb;
  v_dist jsonb;
  v_sum int;
begin
  v_pulse := public.cohort_pulse(v_cohort);
  if coalesce((v_pulse ->> 'below_floor')::boolean, false) then
    raise exception 'FAIL: pulse below floor at 5 students';
  end if;
  if (v_pulse ->> 'students')::int <> 5 then
    raise exception 'FAIL: pulse students wrong: %', v_pulse ->> 'students';
  end if;
  if length(v_pulse ->> 'sentence') < 20 then
    raise exception 'FAIL: pulse sentence missing';
  end if;
  if jsonb_typeof(v_pulse -> 'cards') <> 'array'
     or jsonb_array_length(v_pulse -> 'cards') > 3 then
    raise exception 'FAIL: pulse cards must be an array of at most 3';
  end if;
  if v_pulse ->> 'sentence' like '%—%' then
    raise exception 'FAIL: no em-dashes in pulse copy';
  end if;

  v_dist := public.cohort_distribution(v_cohort);
  if (v_dist ->> 'pass_line')::int <> 48 then
    raise exception 'FAIL: distribution pass line missing';
  end if;
  select coalesce(sum(value::int), 0) into v_sum
    from jsonb_each_text(v_dist -> 'bins');
  if v_sum <> 5 then
    raise exception 'FAIL: distribution bins must sum to students, got %', v_sum;
  end if;
end $$;

-- Students are blocked from both.
set app.test_uid = :s1_uid;
do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  begin
    perform public.cohort_pulse(v_cohort);
    raise exception 'FAIL: student read the class pulse';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.cohort_distribution(v_cohort);
    raise exception 'FAIL: student read the distribution';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- Below the 5-student floor both answer honestly instead of leaking.
set app.test_uid = :f_uid;
do $$
declare
  v_tiny uuid;
  v_pulse jsonb;
begin
  v_tiny := (public.create_cohort('Tiny pulse class') ->> 'id')::uuid;
  v_pulse := public.cohort_pulse(v_tiny);
  if not (v_pulse ->> 'below_floor')::boolean then
    raise exception 'FAIL: pulse must report below_floor under 5 students';
  end if;
  if length(v_pulse ->> 'sentence') < 10 then
    raise exception 'FAIL: below-floor pulse still needs a sentence';
  end if;
  if not (public.cohort_distribution(v_tiny) ->> 'below_floor')::boolean then
    raise exception 'FAIL: distribution must report below_floor under 5 students';
  end if;
end $$;

-- ── Per-student first: no floors for per_student classes (20260826000200) ───
-- A 2-student class with the default per_student policy gets full
-- statistics; the floor only applies where aggregates are the ONLY view
-- (aggregate_only policy, TAs).
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare
  v_tiny uuid;
  v_pulse jsonb;
begin
  v_tiny := (public.create_cohort('Coaching pair') ->> 'id')::uuid;
  perform set_config('app.test_tiny', v_tiny::text, false);
end $$;
reset role;
insert into public.cohort_members (cohort_id, user_id, role)
values (current_setting('app.test_tiny')::uuid,
        '00000000-0000-0000-0000-000000000001', 'student'),
       (current_setting('app.test_tiny')::uuid,
        '00000000-0000-0000-0000-000000000002', 'student');
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare
  v_tiny uuid := current_setting('app.test_tiny')::uuid;
  v_pulse jsonb;
begin
  v_pulse := public.cohort_pulse(v_tiny);
  if coalesce((v_pulse ->> 'below_floor')::boolean, false) then
    raise exception 'FAIL: per_student class must get a pulse at any size';
  end if;
  if (v_pulse ->> 'students')::int <> 2 then
    raise exception 'FAIL: tiny pulse students wrong';
  end if;
  if coalesce((public.cohort_distribution(v_tiny) ->> 'below_floor')::boolean, false) then
    raise exception 'FAIL: per_student class must get a distribution at any size';
  end if;
  -- Aggregate RPCs answer too (rows may be empty; they must not refuse).
  perform public.cohort_overview(v_tiny);
  perform public.cohort_domain_stats(v_tiny, 1);
  -- Flip to aggregate_only: the floor comes back, because aggregates are
  -- now the only view and must not leak individuals.
  perform public.set_reporting_policy(v_tiny, 'aggregate_only', 'pseudonym');
  if not (public.cohort_pulse(v_tiny) ->> 'below_floor')::boolean then
    raise exception 'FAIL: aggregate_only keeps the small-class floor';
  end if;
end $$;

-- ── Student trend + one-click assignment (20260826000300) ───────────────────
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  v_t jsonb;
  v_res jsonb;
  v_input uuid;
begin
  -- Trend: 8 weekly points, each with a projected score; pass line named.
  v_t := public.student_trend(v_cohort, '00000000-0000-0000-0000-000000000001');
  if jsonb_typeof(v_t -> 'weeks') <> 'array'
     or jsonb_array_length(v_t -> 'weeks') <> 8 then
    raise exception 'FAIL: trend must return 8 weekly points, got %', v_t;
  end if;
  if (v_t -> 'weeks' -> 7 ->> 'projected') is null then
    raise exception 'FAIL: latest trend week missing a projection';
  end if;
  if (v_t ->> 'pass_line')::int <> 48 then
    raise exception 'FAIL: trend pass line missing';
  end if;

  -- Assignment: one call creates the measured practice set, opens the
  -- immediate phase as an async assessment TODAY, and announces it.
  v_res := public.assign_domain_practice(
    v_cohort, (select id from public.domains order by id limit 1), 10);
  v_input := (v_res ->> 'input_id')::uuid;
  if v_input is null then
    raise exception 'FAIL: assignment returned no input id';
  end if;
  if (select count(*) from public.assessments where input_id = v_input) <> 3 then
    raise exception 'FAIL: assignment must create all three assessment phases';
  end if;
  perform 1 from public.assessments a
   where a.input_id = v_input and a.phase = 'immediate'
     and a.mode = 'async' and a.opens_at <= now() and a.closes_at > now();
  if not found then
    raise exception 'FAIL: assignment immediate phase must be open async now';
  end if;
  if not exists (select 1 from public.class_announcements
                  where cohort_id = v_cohort
                    and body like 'New practice assigned%') then
    raise exception 'FAIL: assignment must announce itself to the class';
  end if;
end $$;

-- Students are blocked from both.
set app.test_uid = :s1_uid;
do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  begin
    perform public.student_trend(v_cohort, '00000000-0000-0000-0000-000000000002');
    raise exception 'FAIL: student read another student trend';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.assign_domain_practice(
      v_cohort, (select id from public.domains order by id limit 1), 10);
    raise exception 'FAIL: student assigned practice';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- ── Classes dashboard honors per-student-first too (20260826000400) ─────────
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare
  v_tiny uuid := current_setting('app.test_tiny')::uuid;
  r record;
begin
  perform public.set_reporting_policy(v_tiny, 'per_student', 'roster');
  select * into r from public.my_faculty_overview() o
   where o.cohort_id = v_tiny;
  if r.cohort_id is null then
    raise exception 'FAIL: tiny cohort missing from faculty overview';
  end if;
  if r.answers_total is null then
    raise exception 'FAIL: per_student class card must report stats at any size';
  end if;
  -- aggregate_only flips the card back to withheld.
  perform public.set_reporting_policy(v_tiny, 'aggregate_only', 'pseudonym');
  select * into r from public.my_faculty_overview() o
   where o.cohort_id = v_tiny;
  if r.answers_total is not null then
    raise exception 'FAIL: aggregate_only card must withhold small-class stats';
  end if;
  perform public.set_reporting_policy(v_tiny, 'per_student', 'roster');
end $$;

-- ── Washington watch: watermark RPCs + poller-alive canary (20260829000100) ─
reset role;
do $$
declare r jsonb;
begin
  -- First poll ever baselines silently: no push, watermarks written.
  r := public.washington_advance(
    14420, '2026-08-28', 'HR 1:2026-08-27', 'wh-guid-1', 'First action');
  if not (r ->> 'first_run')::boolean or (r ->> 'changed')::boolean then
    raise exception 'FAIL: first poll must baseline silently: %', r;
  end if;
  if (select last_wh from app.push_signal where id) <> 'wh-guid-1' then
    raise exception 'FAIL: baseline must persist the WH watermark';
  end if;

  -- Same values again: quiet.
  r := public.washington_advance(
    14420, '2026-08-28', 'HR 1:2026-08-27', 'wh-guid-1', 'First action');
  if (r ->> 'changed')::boolean then
    raise exception 'FAIL: unchanged poll must stay quiet: %', r;
  end if;

  -- New White House action: changed AND wh_new.
  r := public.washington_advance(
    14420, '2026-08-28', 'HR 1:2026-08-27', 'wh-guid-2', 'Lake America EO');
  if not (r ->> 'changed')::boolean or not (r ->> 'wh_new')::boolean then
    raise exception 'FAIL: new WH action must flag wh_new: %', r;
  end if;

  -- New EO number only: changed but NOT wh_new.
  r := public.washington_advance(
    14421, '2026-08-28', 'HR 1:2026-08-27', 'wh-guid-2', null);
  if not (r ->> 'changed')::boolean or (r ->> 'wh_new')::boolean then
    raise exception 'FAIL: EO bump must not flag wh_new: %', r;
  end if;

  -- Upstream hiccup (nulls) never regresses watermarks or fires.
  r := public.washington_advance(null, null, null, null, null);
  if (r ->> 'changed')::boolean then
    raise exception 'FAIL: null poll must stay quiet: %', r;
  end if;
  if (select last_eo_number from app.push_signal where id) <> 14421 then
    raise exception 'FAIL: null poll must preserve watermarks';
  end if;

  -- Push log records fan-outs.
  perform public.washington_log_push('washington_alert', 'Lake America EO', 6);
  if not exists (select 1 from app.push_log
                  where category = 'washington_alert'
                    and title = 'Lake America EO' and sent = 6) then
    raise exception 'FAIL: push log row missing';
  end if;
end $$;

-- The canary now watches the poller: a stale heartbeat is an alarm.
do $$
declare v jsonb;
begin
  update app.push_signal set updated_at = now() - interval '3 hours' where id;
  perform app.run_measurement_canary();
  select failures into v from app.canary_runs order by id desc limit 1;
  if (select ok from app.canary_runs order by id desc limit 1)
     or v::text not like '%push_poller_alive%' then
    raise exception 'FAIL: canary must flag a stale push poller: %', v;
  end if;
  update app.push_signal set updated_at = now() where id;
  perform app.run_measurement_canary();
  if not (select ok from app.canary_runs order by id desc limit 1) then
    raise exception 'FAIL: canary must recover once the poller is fresh';
  end if;
end $$;

-- Clients can never touch the watermark machinery.
set role authenticated;
set app.test_uid = :s1_uid;
do $$
begin
  begin
    perform public.washington_advance(null, null, null, null, null);
    raise exception 'FAIL: client called washington_advance';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.washington_log_push('washington_alert', 'x', 1);
    raise exception 'FAIL: client wrote the push log';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- ── Washington watch: White House seen-list (20261115000100) ───────────────
-- An action alerts once, the first time it is observed, and never again,
-- whatever the feed does afterwards. State on entry (from the block
-- above): wh-guid-1 and wh-guid-2 have both been observed.
reset role;
do $$
declare
  r jsonb;
  v_n int;
begin
  if (select count(*) from app.wh_seen
       where guid in ('wh-guid-1', 'wh-guid-2')) <> 2 then
    raise exception 'FAIL: observed White House entries must be remembered';
  end if;

  -- REORDER: an already-announced entry is on top of the feed again (the
  -- newer one moved or was withdrawn). Under the single-watermark design
  -- this re-alerted. It must stay quiet.
  r := public.washington_poll(14421, '2026-08-28', 'HR 1:2026-08-27',
    '[{"guid":"wh-guid-1","title":"First action"},
      {"guid":"wh-guid-2","title":"Lake America EO"}]'::jsonb);
  if (r ->> 'changed')::boolean or jsonb_array_length(r -> 'wh_new') <> 0 then
    raise exception 'FAIL: a reordered feed must not re-alert: %', r;
  end if;

  -- Same scenario through the entry point the deployed function uses.
  r := public.washington_advance(
    14421, '2026-08-28', 'HR 1:2026-08-27', 'wh-guid-1', 'First action');
  if (r ->> 'changed')::boolean or (r ->> 'wh_new')::boolean then
    raise exception 'FAIL: washington_advance re-alerted a seen entry: %', r;
  end if;

  -- EDIT: same entry, new title. Not news.
  r := public.washington_poll(null, null, null,
    '[{"guid":"wh-guid-2","title":"Lake America EO (corrected)"},
      {"guid":"wh-guid-1","title":"First action"}]'::jsonb);
  if jsonb_array_length(r -> 'wh_new') <> 0 then
    raise exception 'FAIL: an edited entry must not re-alert: %', r;
  end if;

  -- A genuinely new entry among old ones: exactly that one, echoed with
  -- the fields the function needs to build the alert.
  r := public.washington_poll(null, null, null, jsonb_build_array(
    jsonb_build_object('guid', 'wh-guid-3', 'title', 'Third action',
      'url', 'https://example.gov/3', 'kind', 'proclamation',
      'published_at', to_char(now() at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
    jsonb_build_object('guid', 'wh-guid-2', 'title', 'Lake America EO'),
    jsonb_build_object('guid', 'wh-guid-1', 'title', 'First action')));
  if not (r ->> 'changed')::boolean
     or jsonb_array_length(r -> 'wh_new') <> 1
     or r -> 'wh_new' -> 0 ->> 'guid' <> 'wh-guid-3'
     or r -> 'wh_new' -> 0 ->> 'title' <> 'Third action'
     or r -> 'wh_new' -> 0 ->> 'url' <> 'https://example.gov/3'
     or r -> 'wh_new' -> 0 ->> 'kind' <> 'proclamation' then
    raise exception 'FAIL: one new entry must be reported exactly: %', r;
  end if;
  if (select last_wh from app.push_signal where id) <> 'wh-guid-3' then
    raise exception 'FAIL: last_wh must track the newest observed entry';
  end if;

  -- The very next poll sees the same window: nothing.
  r := public.washington_poll(null, null, null,
    '[{"guid":"wh-guid-3","title":"Third action"},
      {"guid":"wh-guid-2","title":"Lake America EO"}]'::jsonb);
  if (r ->> 'changed')::boolean or jsonb_array_length(r -> 'wh_new') <> 0 then
    raise exception 'FAIL: a repeated poll must stay quiet: %', r;
  end if;

  -- Two new entries between polls: both reported, newest first, and a
  -- guid listed twice in one window counts once.
  r := public.washington_poll(null, null, null,
    '[{"guid":"wh-guid-5","title":"Fifth"},
      {"guid":"wh-guid-4","title":"Fourth"},
      {"guid":"wh-guid-5","title":"Fifth again"},
      {"guid":"wh-guid-3","title":"Third action"}]'::jsonb);
  if jsonb_array_length(r -> 'wh_new') <> 2
     or r -> 'wh_new' -> 0 ->> 'guid' <> 'wh-guid-5'
     or r -> 'wh_new' -> 0 ->> 'title' <> 'Fifth'
     or r -> 'wh_new' -> 1 ->> 'guid' <> 'wh-guid-4' then
    raise exception 'FAIL: two new entries, newest first: %', r;
  end if;

  -- STALE: an unseen entry published long ago (the window slid back over
  -- old history) is recorded, never alerted, now or later.
  r := public.washington_poll(null, null, null, jsonb_build_array(
    jsonb_build_object('guid', 'wh-old-1', 'title', 'Old action',
      'published_at', to_char((now() - interval '30 days') at time zone 'utc',
                              'YYYY-MM-DD"T"HH24:MI:SS"Z"'))));
  if (r ->> 'changed')::boolean or jsonb_array_length(r -> 'wh_new') <> 0 then
    raise exception 'FAIL: a stale unseen entry must not alert: %', r;
  end if;
  if not exists (select 1 from app.wh_seen where guid = 'wh-old-1') then
    raise exception 'FAIL: a stale entry must still be recorded';
  end if;

  -- A publish time we cannot read is treated as fresh, and never aborts
  -- the poll. Entries with no guid are ignored.
  r := public.washington_poll(null, null, null,
    '[{"guid":"wh-guid-6","title":"Sixth","published_at":"not a date"},
      {"guid":"","title":"No id"},
      {"title":"No id at all"}]'::jsonb);
  if jsonb_array_length(r -> 'wh_new') <> 1
     or r -> 'wh_new' -> 0 ->> 'guid' <> 'wh-guid-6' then
    raise exception 'FAIL: unreadable publish time must read as fresh: %', r;
  end if;
  if app.safe_timestamptz('not a date') is not null
     or app.safe_timestamptz('') is not null
     or app.safe_timestamptz('2026-11-15T14:00:00Z') is null then
    raise exception 'FAIL: safe_timestamptz contract';
  end if;

  -- Upstream hiccup: a null or malformed window changes nothing.
  select count(*) into v_n from app.wh_seen;
  r := public.washington_poll(null, null, null, null);
  if (r ->> 'changed')::boolean then
    raise exception 'FAIL: null window must stay quiet: %', r;
  end if;
  r := public.washington_poll(null, null, null, '{"oops": true}'::jsonb);
  if (r ->> 'changed')::boolean
     or (select count(*) from app.wh_seen) <> v_n
     or (select last_wh from app.push_signal where id) <> 'wh-guid-6' then
    raise exception 'FAIL: malformed window must change nothing: %', r;
  end if;

  -- A White House entry and a watermark move in one poll: both flagged.
  r := public.washington_poll(14422, null, null,
    '[{"guid":"wh-guid-7","title":"Seventh"}]'::jsonb);
  if not (r ->> 'changed')::boolean or not (r ->> 'eo_new')::boolean
     or jsonb_array_length(r -> 'wh_new') <> 1 then
    raise exception 'FAIL: EO bump plus new WH entry: %', r;
  end if;

  -- BASELINE: with an empty seen-list (a fresh project, or the tier's
  -- first ever observation) the whole window is recorded silently.
  delete from app.wh_seen;
  r := public.washington_poll(null, null, null,
    '[{"guid":"wh-b-3","title":"B3"},{"guid":"wh-b-2","title":"B2"},
      {"guid":"wh-b-1","title":"B1"}]'::jsonb);
  if (r ->> 'changed')::boolean or jsonb_array_length(r -> 'wh_new') <> 0 then
    raise exception 'FAIL: an empty seen-list must baseline silently: %', r;
  end if;
  if (select count(*) from app.wh_seen) <> 3 then
    raise exception 'FAIL: baseline must record the whole window';
  end if;
  -- ...and the next new entry alerts normally.
  r := public.washington_poll(null, null, null,
    '[{"guid":"wh-b-4","title":"B4"},{"guid":"wh-b-3","title":"B3"}]'::jsonb);
  if jsonb_array_length(r -> 'wh_new') <> 1
     or r -> 'wh_new' -> 0 ->> 'guid' <> 'wh-b-4' then
    raise exception 'FAIL: first new entry after baseline: %', r;
  end if;
end $$;

-- Clients can never call the poll or read the seen-list.
set role authenticated;
set app.test_uid = :s1_uid;
do $$
begin
  begin
    perform public.washington_poll(null, null, null, null);
    raise exception 'FAIL: client called washington_poll';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform 1 from app.wh_seen;
    raise exception 'FAIL: client read the seen-list';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
reset role;

-- ── Onboarding phase 1 (20260928000100) ────────────────────────────────────
-- Note: p1_prof uses the 'd1' suffix (not 'a1') because 'a1' already names
-- ta_uid earlier in this file; reusing it would collide on auth.users' PK.
\set p1_prof    '''00000000-0000-0000-0000-0000000000d1'''
\set p1_asker   '''00000000-0000-0000-0000-0000000000a2'''
\set p1_student '''00000000-0000-0000-0000-0000000000a3'''
\set p1_anon    '''00000000-0000-0000-0000-0000000000a4'''
reset role;
insert into auth.users (id, email) values
  (:p1_prof, 'newprof@example.edu'),
  (:p1_asker, 'asker@example.edu'),
  (:p1_student, 'webstudent@example.edu'),
  (:p1_anon, null);
set role authenticated;

-- Invites: faculty mint with a recipient hint; one revoked, one expired.
set app.test_uid = :f_uid;
do $$
begin
  perform set_config('app.p1_invite',
    public.mint_faculty_invite('For Prof. New', 'newprof@example.edu'), false);
  perform set_config('app.p1_dead', public.mint_faculty_invite('to revoke'), false);
  perform public.revoke_faculty_invite(current_setting('app.p1_dead'));
  perform set_config('app.p1_expired', public.mint_faculty_invite('smoke expiry'), false);
end $$;
reset role;
update public.faculty_invites set expires_at = now() - interval '1 minute'
 where code = current_setting('app.p1_expired');

-- Preview works signed out and never calls a dead code valid.
set role anon;
set app.test_uid = '';
do $$
declare p jsonb;
begin
  p := public.invite_preview(current_setting('app.p1_invite'));
  if not (p ->> 'valid')::boolean or p ->> 'inviter' is null then
    raise exception 'FAIL: live invite preview wrong: %', p;
  end if;
  if (public.invite_preview(current_setting('app.p1_dead')) ->> 'valid')::boolean then
    raise exception 'FAIL: revoked invite previewed as valid';
  end if;
  if (public.invite_preview(current_setting('app.p1_expired')) ->> 'valid')::boolean then
    raise exception 'FAIL: expired invite previewed as valid';
  end if;
  if (public.invite_preview('NOPE00') ->> 'valid')::boolean then
    raise exception 'FAIL: unknown invite previewed as valid';
  end if;
end $$;
set role authenticated;

-- Revoked and expired codes refuse; the live one verifies.
set app.test_uid = :p1_prof;
insert into public.profiles (id, handle) values (:p1_prof, 'new_prof');
do $$
begin
  begin
    perform public.redeem_faculty_invite(current_setting('app.p1_dead'));
    raise exception 'FAIL: revoked invite redeemed';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.redeem_faculty_invite(current_setting('app.p1_expired'));
    raise exception 'FAIL: expired invite redeemed';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  perform public.redeem_faculty_invite(current_setting('app.p1_invite'));
  if not public.am_verified_faculty() then
    raise exception 'FAIL: live invite did not verify the professor';
  end if;
end $$;

-- A student cannot revoke someone else's invite.
set app.test_uid = :s2_uid;
do $$
begin
  begin
    perform public.revoke_faculty_invite(current_setting('app.p1_invite'));
    raise exception 'FAIL: student revoked an invite';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- Access requests: an unknown user asks, can revise, cannot self-approve.
set app.test_uid = :p1_asker;
insert into public.profiles (id, handle) values (:p1_asker, 'asker');
do $$
declare r jsonb;
begin
  if public.my_console_role() <> 'none' then
    raise exception 'FAIL: fresh user console role %', public.my_console_role();
  end if;
  r := public.request_faculty_access('Example College', 'POS 2041', 'Three sections');
  if r ->> 'status' <> 'pending' then raise exception 'FAIL: request not pending'; end if;
  r := public.request_faculty_access('Example College', 'POS 2041, INR 2002', null);
  if public.my_faculty_access_request() ->> 'courses' <> 'POS 2041, INR 2002' then
    raise exception 'FAIL: resubmitting did not update the open request';
  end if;
  perform set_config('app.p1_request', r ->> 'id', false);
  begin
    perform * from public.admin_list_faculty_requests();
    raise exception 'FAIL: non-staff listed faculty requests';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.admin_decide_faculty_request(
      current_setting('app.p1_request')::uuid, true);
    raise exception 'FAIL: requester approved their own request';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- Staff (f_uid is an admin earlier in this file) sees it and approves.
set app.test_uid = :f_uid;
do $$
begin
  if public.my_console_role() <> 'staff' then
    raise exception 'FAIL: admin console role %', public.my_console_role();
  end if;
  if not exists (select 1 from public.admin_list_faculty_requests()
                  where id = current_setting('app.p1_request')::uuid
                    and email = 'asker@example.edu') then
    raise exception 'FAIL: pending request missing from the staff list';
  end if;
  perform public.admin_decide_faculty_request(
    current_setting('app.p1_request')::uuid, true);
end $$;

set app.test_uid = :p1_asker;
do $$
begin
  if public.my_faculty_access_request() ->> 'status' <> 'approved' then
    raise exception 'FAIL: request not approved';
  end if;
  if public.my_console_role() <> 'faculty' then
    raise exception 'FAIL: approved requester console role %', public.my_console_role();
  end if;
  begin
    perform public.request_faculty_access('Example College', 'POS 2041', null);
    raise exception 'FAIL: verified instructor filed a request';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- A class member with no teaching role gets the student home.
set app.test_uid = :s1_uid;
do $$
begin
  if public.my_console_role() <> 'student' then
    raise exception 'FAIL: student console role %', public.my_console_role();
  end if;
  if not exists (select 1 from public.my_student_classes()
                  where name = 'Civics Section A') then
    raise exception 'FAIL: my_student_classes missing the joined class';
  end if;
end $$;

-- Live: create_live_session rejects a hold-out (retention-check) question.
-- Regression coverage: 20260821000100 silently dropped the 20260806000100
-- guard when it rebuilt this function for the ta-or-above gate; restored
-- above. Domain 4 is used here (never touched by the domain-1 practice
-- assignment above) so this probe cannot collide with that earlier,
-- randomly-selected hold-out. Seeds the minimum rows as table owner, then
-- cleans them up so later assertions are unaffected.
set app.test_uid = :f_uid;
do $$
begin
  perform set_config('app.p1_holdout_q',
    (select id::text from public.questions
      where domain_id = 4 and cohort_id is null and review_status = 'published'
      order by id limit 1), false);
end $$;
reset role;
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  v_prof   uuid := (select created_by from public.cohorts where name = 'Civics Section A');
  v_q      uuid := current_setting('app.p1_holdout_q')::uuid;
  v_input  uuid;
begin
  insert into public.teaching_inputs (cohort_id, created_by, title, kind, taught_on)
  values (v_cohort, v_prof, 'Smoke hold-out probe', 'bank_set', current_date)
  returning id into v_input;
  insert into public.input_items (input_id, question_id, slice)
  values (v_input, v_q, 'holdout_7');
  insert into public.assessments
    (input_id, cohort_id, phase, mode, question_ids, opens_at, closes_at)
  values (v_input, v_cohort, 'check_7', 'async', jsonb_build_array(v_q),
          now() - interval '1 day', now() + interval '3 days');
  perform set_config('app.p1_holdout_input', v_input::text, false);
end $$;
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  begin
    perform public.create_live_session(
      v_cohort, 'Should be blocked',
      jsonb_build_array(current_setting('app.p1_holdout_q')::uuid), 20);
    raise exception 'FAIL: live session admitted a hold-out question';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
reset role;
delete from public.teaching_inputs
 where id = current_setting('app.p1_holdout_input')::uuid;
set role authenticated;

-- Live: new sessions default to no guests.
set app.test_uid = :f_uid;
do $$
declare v jsonb;
begin
  v := public.create_live_session(
    (select id from public.cohorts where name = 'Civics Section A'),
    'Members only quiz',
    (select jsonb_agg(id) from (select id from public.questions
       where cohort_id is null and review_status = 'published'
         and domain_id <> 1
       limit 2) q),
    20);
  perform set_config('app.p1_code', v ->> 'join_code', false);
  perform set_config('app.p1_session', v ->> 'id', false);
  if (select allow_guests from public.live_sessions where id = (v ->> 'id')::uuid) then
    raise exception 'FAIL: new sessions must default to no guests';
  end if;
  begin
    perform public.join_live_session_as_student(v ->> 'join_code', 'Prof');
    raise exception 'FAIL: faculty joined their own session as a student';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- Signed out: preview shows the class, never member data.
set role anon;
set app.test_uid = '';
do $$
declare p jsonb;
begin
  p := public.live_session_preview(current_setting('app.p1_code'));
  if p ->> 'class_name' <> 'Civics Section A' or (p ->> 'allow_guests')::boolean
     or (p ->> 'is_member')::boolean or p ->> 'roster_name' is not null then
    raise exception 'FAIL: signed-out preview wrong: %', p;
  end if;
  begin
    perform public.live_session_preview('ZZZZZZ');
    raise exception 'FAIL: preview of an unknown code succeeded';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
set role authenticated;

-- Anonymous sessions can neither guest-join a no-guest session nor join as
-- a student.
set app.test_uid = :p1_anon;
set app.test_jwt = '{"is_anonymous": true}';
do $$
begin
  begin
    perform public.join_live_session_guest(current_setting('app.p1_code'), 'Guest Person');
    raise exception 'FAIL: guest joined a no-guest session';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.join_live_session_as_student(current_setting('app.p1_code'), 'Guest Person');
    raise exception 'FAIL: anonymous user joined as a student';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
set app.test_jwt = '';

-- A signed-in web student with no profile yet: first join enrolls with a
-- roster name; later joins reuse it.
set app.test_uid = :p1_student;
do $$
declare v jsonb;
begin
  begin
    perform public.join_live_session_as_student(current_setting('app.p1_code'), 'x');
    raise exception 'FAIL: one-character roster name accepted';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  v := public.join_live_session_as_student(current_setting('app.p1_code'), '  Maria   Lopez ');
  if (v ->> 'id')::uuid <> current_setting('app.p1_session')::uuid then
    raise exception 'FAIL: student join returned the wrong session';
  end if;
  if public.my_console_role() <> 'student' then
    raise exception 'FAIL: web student console role %', public.my_console_role();
  end if;
  if public.live_session_preview(current_setting('app.p1_code')) ->> 'roster_name'
     <> 'Maria Lopez' then
    raise exception 'FAIL: roster name not stored normalized';
  end if;
  v := public.join_live_session_as_student(current_setting('app.p1_code'), null);
  if not (public.live_session_preview(current_setting('app.p1_code')) ->> 'is_member')::boolean then
    raise exception 'FAIL: rejoin lost membership';
  end if;
end $$;

-- ── Instructors watch their own sessions (20260928000200) ───────────────────
-- Faculty answers are refused; a teacher answer that predates the rule is
-- never folded into class analytics; student answers still fold.
set app.test_uid = :f_uid;
do $$
declare v_q jsonb;
begin
  perform public.advance_live_session(current_setting('app.p1_session')::uuid);
  v_q := public.get_live_question(current_setting('app.p1_session')::uuid);
  perform set_config('app.p1_q1', v_q -> 'question' ->> 'id', false);
  begin
    perform public.submit_live_answer(
      current_setting('app.p1_session')::uuid,
      (v_q -> 'question' ->> 'id')::uuid, 'b');
    raise exception 'FAIL: faculty answered in their own session';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

set app.test_uid = :p1_student;
do $$
begin
  perform public.submit_live_answer(
    current_setting('app.p1_session')::uuid,
    current_setting('app.p1_q1')::uuid, 'b');
end $$;

-- A teacher answer recorded before the rule (inserted as owner).
reset role;
insert into public.live_answers
  (session_id, question_id, user_id, chosen_key, correct, answer_ms)
values (current_setting('app.p1_session')::uuid,
        current_setting('app.p1_q1')::uuid, :f_uid, 'b', true, 1000);
set role authenticated;

set app.test_uid = :f_uid;
do $$
declare v_s uuid := current_setting('app.p1_session')::uuid;
begin
  perform public.advance_live_session(v_s); -- reveal
  perform public.advance_live_session(v_s); -- question 2
  perform public.advance_live_session(v_s); -- reveal
  perform public.advance_live_session(v_s); -- ended + finalize
end $$;

reset role;
do $$
declare
  v_s uuid := current_setting('app.p1_session')::uuid;
  v_q uuid := current_setting('app.p1_q1')::uuid;
begin
  if exists (select 1 from public.events
              where event_id = md5('live:' || v_s || ':' || v_q || ':'
                                   || '00000000-0000-0000-0000-00000000000f')::uuid) then
    raise exception 'FAIL: a teacher live answer was folded into class events';
  end if;
  if not exists (select 1 from public.events
                  where event_id = md5('live:' || v_s || ':' || v_q || ':'
                                       || '00000000-0000-0000-0000-0000000000a3')::uuid) then
    raise exception 'FAIL: the student live answer was not folded';
  end if;
end $$;
set role authenticated;

-- ── No course identifiers in names (20261004000100) ────────────────────────
set app.test_uid = :f_uid;
do $$
declare
  v_bad text;
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
begin
  foreach v_bad in array array['POS 2041 Fall', 'POS2041', 'inr_2002 review',
                               'BSC 1010C', 'Section 8334', 'Fall 2026'] loop
    begin
      perform public.create_cohort(v_bad, '2026F');
      raise exception 'FAIL: class name with a course identifier accepted: %', v_bad;
    exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
    end;
  end loop;
  -- Neutral names are fine, short numbers included.
  perform public.create_cohort('Rivera · Section 2', '2026F');
  -- A direct rename by the class's faculty is held to the same rule.
  begin
    update public.cohorts set name = 'POS 2041-67' where id = v_cohort;
    raise exception 'FAIL: direct rename to a course code accepted';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  -- Session titles too.
  begin
    perform public.create_live_session(v_cohort, 'POS 2041 week 3',
      (select jsonb_agg(id) from (select id from public.questions
         where cohort_id is null and review_status = 'published'
           and domain_id <> 1 limit 1) q), 20);
    raise exception 'FAIL: session title with a course code accepted';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- ── Admin console 2a (20261004000200) ──────────────────────────────────────
-- Problem log: validation, email only on sign-in kinds, user_id from the
-- session, per-minute cap, app_seen deduped per day.
-- (The app schema is owner-only; RPC calls below run as authenticated/anon,
-- but assertions that read app.ops_events run after `reset role`, as the
-- table owner, with literal uuids since psql variables do not interpolate
-- inside do $$ bodies.)
set app.test_uid = :s1_uid;
do $$
declare n int;
begin
  perform public.log_ops_event('join_refused', 'web', 'invalid or ended session code',
    '{"route": "#/join"}', 'web-2026-10-04', 'leak@example.edu');
  begin
    perform public.log_ops_event('made_up_kind', 'web');
    raise exception 'FAIL: unknown kind accepted';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.log_ops_event('client_error', 'android');
    raise exception 'FAIL: unknown client accepted';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.log_ops_event('client_error', 'web', null,
      jsonb_build_object('m', repeat('x', 3000)));
    raise exception 'FAIL: oversized detail accepted';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  for n in 1..40 loop
    perform public.log_ops_event('client_error', 'web', 'boom');
  end loop;
  perform public.log_ops_event('app_seen', 'ios', null, null, '1.3.2 (33)');
  perform public.log_ops_event('app_seen', 'ios', null, null, '1.3.2 (33)');
end $$;

-- A signed-out failed sign-in keeps the typed email, lowercased.
set role anon;
set app.test_uid = '';
do $$
begin
  perform public.log_ops_event('signin_send_failed', 'web', '429',
    '{"status": 429}', null, '  Maria.Lopez@Students.Example.edu ');
end $$;

-- Assertions against app.ops_events run as table owner (app schema is
-- owner-only); literal uuids, no auth.uid().
reset role;
do $$
declare
  n int;
  s1_uid uuid := '00000000-0000-0000-0000-000000000001';
begin
  if exists (select 1 from app.ops_events where kind = 'join_refused' and email is not null) then
    raise exception 'FAIL: email stored on a non-sign-in event';
  end if;
  if not exists (select 1 from app.ops_events where kind = 'join_refused'
                  and user_id = s1_uid) then
    raise exception 'FAIL: join_refused not attributed to the caller';
  end if;
  select count(*) into n from app.ops_events
   where kind = 'client_error' and user_id = s1_uid;
  if n <> 10 then raise exception 'FAIL: per-minute cap not 10 (got %)', n; end if;
  select count(*) into n from app.ops_events
   where kind = 'app_seen' and user_id = s1_uid;
  if n <> 1 then raise exception 'FAIL: app_seen not deduped per day (got %)', n; end if;

  if not exists (select 1 from app.ops_events
                  where kind = 'signin_send_failed' and email = 'maria.lopez@students.example.edu'
                    and user_id is null) then
    raise exception 'FAIL: failed sign-in email not stored lowercased';
  end if;
  -- Purge: rows older than 90 days go, newer stay.
  insert into app.ops_events (kind, client, created_at)
  values ('client_error', 'web', now() - interval '91 days');
  perform app.purge_ops_events();
  if exists (select 1 from app.ops_events where created_at < now() - interval '90 days') then
    raise exception 'FAIL: purge left rows older than 90 days';
  end if;
  if not exists (select 1 from app.ops_events where email = 'maria.lopez@students.example.edu') then
    raise exception 'FAIL: purge removed a fresh row';
  end if;
end $$;
set role authenticated;

-- Admin read RPCs: refused for students and plain faculty, allowed for an
-- admin (f_uid is in app.admins earlier in this file).
set app.test_uid = :s1_uid;
do $$
begin
  begin
    perform public.admin_home();
    raise exception 'FAIL: student read admin_home';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform * from public.admin_search('Civics');
    raise exception 'FAIL: student searched as admin';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
set app.test_uid = :p1_prof;   -- verified faculty, not an admin
do $$
begin
  begin
    perform * from public.admin_activity(now() - interval '1 day');
    raise exception 'FAIL: non-admin faculty read the activity stream';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- Seed two people for the search ranking check below: one whose handle
-- exactly matches the query, one that merely contains it.
reset role;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000b4', 'zzzrank@example.edu'),
  ('00000000-0000-0000-0000-0000000000b5', 'zzzrank2@example.edu')
  on conflict do nothing;
set role authenticated;
set app.test_uid = '00000000-0000-0000-0000-0000000000b4';
insert into public.profiles (id, handle) values (auth.uid(), 'zzzrank')
  on conflict do nothing;
set app.test_uid = '00000000-0000-0000-0000-0000000000b5';
insert into public.profiles (id, handle) values (auth.uid(), 'zzzrankish')
  on conflict do nothing;

-- A fresh guest join for the admin_activity check below: the earlier guest
-- fixture ("Alex R") was already purged by app.purge_live_guest_data() long
-- before this point in the file.
\set g2_uid '''00000000-0000-0000-0000-0000000000b6'''
reset role;
insert into auth.users (id, email) values (:g2_uid, null) on conflict do nothing;
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  v_sess jsonb;
begin
  v_sess := public.create_live_session(
    v_cohort, 'Guest activity check',
    (select jsonb_agg(id) from (select id from public.questions
       where cohort_id is null and review_status = 'published'
         and domain_id <> 1 limit 1) q),
    20, true);
  perform set_config('app.g2_code', v_sess ->> 'join_code', false);
end $$;
set app.test_uid = :g2_uid;
do $$
begin
  perform public.join_live_session_guest(current_setting('app.g2_code'), 'Riley Quinn');
end $$;

set app.test_uid = :f_uid;
do $$
declare h jsonb;
begin
  h := public.admin_home();
  if (h -> 'totals' ->> 'classes')::int < 1 then
    raise exception 'FAIL: admin_home totals missing classes: %', h -> 'totals';
  end if;
  if jsonb_typeof(h -> 'funnel') <> 'array' or jsonb_typeof(h -> 'live_now') <> 'array'
     or jsonb_typeof(h -> 'attention') <> 'array' then
    raise exception 'FAIL: admin_home shape wrong: %', h;
  end if;
  if not exists (select 1 from jsonb_array_elements(h -> 'funnel') f
                  where f ->> 'name' = 'Civics Section A') then
    raise exception 'FAIL: funnel missing the smoke class';
  end if;
  if not exists (select 1 from public.admin_activity(now() - interval '1 day')
                  where kind = 'class_join') then
    raise exception 'FAIL: activity stream missing class joins';
  end if;
  if not exists (select 1 from public.admin_activity(now() - interval '1 day')
                  where kind = 'problem' and severity = 'fail') then
    raise exception 'FAIL: activity stream missing problem-log rows';
  end if;
  -- The guest who just joined "Guest activity check" (display name Riley
  -- Quinn) must show up in the activity stream unlinked: there is no
  -- person record to link to.
  if not exists (select 1 from public.admin_activity(now() - interval '1 day')
                  where kind = 'live_join' and title like '%Riley Quinn%'
                    and user_id is null) then
    raise exception 'FAIL: guest live_join activity missing or wrongly linked';
  end if;
  if not exists (select 1 from public.admin_search('webstudent@') where kind = 'person') then
    raise exception 'FAIL: search by email found no person';
  end if;
  if not exists (select 1 from public.admin_search('Maria') where kind = 'person') then
    raise exception 'FAIL: search by roster name found no person';
  end if;
  if not exists (select 1 from public.admin_search('Civics Section') where kind = 'class') then
    raise exception 'FAIL: search found no class';
  end if;
  if exists (select 1 from public.admin_search('x')) then
    raise exception 'FAIL: one-character search returned results';
  end if;
  -- Ranking: an exact handle match ('zzzrank') outranks a mere contains
  -- match ('zzzrankish') within the same kind, so it comes back first.
  if (select title from public.admin_search('zzzrank')
       where kind = 'person' limit 1) <> 'zzzrank' then
    raise exception 'FAIL: admin_search did not rank the exact match first';
  end if;
end $$;

-- Records: refused for non-admins; shapes; view_person audited; timelines
-- carry the problem log.
set app.test_uid = :s1_uid;
do $$
begin
  begin
    perform public.admin_person(auth.uid());
    raise exception 'FAIL: student opened a person record';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

set app.test_uid = :f_uid;
do $$
declare
  r jsonb;
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  v_session uuid := current_setting('app.p1_session')::uuid;
begin
  r := public.admin_person('00000000-0000-0000-0000-000000000001'::uuid);
  if r -> 'identity' ->> 'email' <> 's1@example.edu' then
    raise exception 'FAIL: person identity wrong: %', r -> 'identity';
  end if;
  if jsonb_array_length(r -> 'memberships') < 1 then
    raise exception 'FAIL: person memberships missing';
  end if;
  if not exists (select 1 from jsonb_array_elements(r -> 'timeline') t
                  where t ->> 'kind' = 'problem' and t ->> 'severity' = 'fail') then
    raise exception 'FAIL: person timeline missing the problem log';
  end if;
  -- s1 has exactly one session_start event (seeded near the top of this
  -- file), grouped per day like practice: singular wording, not "1 sessions".
  if not exists (select 1 from jsonb_array_elements(r -> 'timeline') t
                  where t ->> 'kind' = 'session_start'
                    and t ->> 'title' = 'Started a study session') then
    raise exception 'FAIL: person timeline missing the session_start entry';
  end if;
  r := public.admin_class(v_cohort);
  if r -> 'facts' ->> 'name' <> 'Civics Section A'
     or jsonb_array_length(r -> 'members') < 2 then
    raise exception 'FAIL: class record wrong: %', r -> 'facts';
  end if;
  r := public.admin_session(v_session);
  if r -> 'facts' ->> 'title' <> 'Members only quiz'
     or jsonb_array_length(r -> 'participants') < 1
     or jsonb_array_length(r -> 'questions') < 1 then
    raise exception 'FAIL: session record wrong: %', r -> 'facts';
  end if;
  perform public.admin_console_open();
  perform public.admin_console_open();
end $$;
reset role;
do $$
begin
  if not exists (select 1 from app.admin_audit
                  where action = 'view_person'
                    and target_user = '00000000-0000-0000-0000-000000000001') then
    raise exception 'FAIL: view_person not audited';
  end if;
  if (select count(*) from app.admin_audit where action = 'console_open') <> 1 then
    raise exception 'FAIL: console_open not throttled to once per 10 minutes';
  end if;
end $$;
set role authenticated;

-- Admin writes: refused for non-admins; audited for admins.
set app.test_uid = :p1_prof;
do $$
begin
  begin
    perform public.admin_set_faculty_audited(
      '00000000-0000-0000-0000-000000000002'::uuid, true);
    raise exception 'FAIL: non-admin granted instructor access';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.admin_mint_invite('x', null);
    raise exception 'FAIL: non-admin used the admin mint';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

-- app.verified_faculty is owner-only; grant/revoke calls run as authenticated,
-- the before/after checks run after `reset role`, as the table owner.
set app.test_uid = :f_uid;
do $$
begin
  perform public.admin_set_faculty_audited(
    '00000000-0000-0000-0000-000000000002'::uuid, true);
end $$;
reset role;
do $$
begin
  if not exists (select 1 from app.verified_faculty
                  where user_id = '00000000-0000-0000-0000-000000000002') then
    raise exception 'FAIL: grant did not verify';
  end if;
end $$;
set role authenticated;
set app.test_uid = :f_uid;
do $$
begin
  perform public.admin_set_faculty_audited(
    '00000000-0000-0000-0000-000000000002'::uuid, false);
end $$;
reset role;
do $$
begin
  if exists (select 1 from app.verified_faculty
              where user_id = '00000000-0000-0000-0000-000000000002') then
    raise exception 'FAIL: revoke did not unverify';
  end if;
end $$;
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare v_code text;
begin
  v_code := public.admin_mint_invite('For a smoke prof', '  Prof@EXAMPLE.edu ');
  if not exists (select 1 from public.admin_list_invites_v2()
                  where code = v_code and status = 'active') then
    raise exception 'FAIL: minted invite not listed active';
  end if;
  -- The audit detail mirrors the lowercased/trimmed form the invite itself
  -- was stored under, not whatever casing the caller typed.
  if not exists (select 1 from public.admin_audit_list('invite_minted', 50)
                  where details ->> 'code' = v_code
                    and details ->> 'recipient' = 'prof@example.edu') then
    raise exception 'FAIL: invite_minted audit recipient not lowercased/trimmed';
  end if;
  perform public.admin_revoke_invite(v_code);
  if not exists (select 1 from public.admin_list_invites_v2()
                  where code = v_code and status = 'revoked') then
    raise exception 'FAIL: revoked invite not listed revoked';
  end if;
  if (select count(*) from public.admin_audit_list(null, 50)
       where action in ('faculty_granted', 'faculty_revoked',
                        'invite_minted', 'invite_revoked')) <> 4 then
    raise exception 'FAIL: admin writes not all audited';
  end if;
  -- Revoking an already-revoked invite is a quiet no-op: no second
  -- invite_revoked audit row for the same action.
  perform public.admin_revoke_invite(v_code);
  if (select count(*) from public.admin_audit_list('invite_revoked', 50)
       where details ->> 'code' = v_code) <> 1 then
    raise exception 'FAIL: re-revoking an invite audited a second time';
  end if;
end $$;

-- ── Admin console 2a fix round 1 ────────────────────────────────────────────
-- Global anonymous throttle: 150 signin attempts, each with a distinct
-- email (so the per-kind/email scoped cap never kicks in on its own), must
-- still be capped at 120 new unattributed rows per minute. Baseline is read
-- before the loop (app schema is owner-only), the loop runs as anon, and
-- the final count is read after `reset role`. The bucket is now the `anon`
-- column, not `user_id is null`, so it also catches anonymous-auth sessions
-- (checked right below).
reset role;
do $$
begin
  perform set_config('app.fr1_baseline',
    (select count(*)::text from app.ops_events
      where anon and created_at > now() - interval '1 minute'), false);
end $$;
set role anon;
set app.test_uid = '';
do $$
declare i int;
begin
  for i in 1..150 loop
    perform public.log_ops_event('signin_send_failed', 'web', null, null, null,
      'spam' || i || '@example.com');
  end loop;
  -- An anon call with no email at all is unattributable and stores nothing.
  perform public.log_ops_event('signin_send_failed', 'web');
end $$;
reset role;
do $$
declare
  v_baseline int := current_setting('app.fr1_baseline')::int;
  n int;
begin
  select count(*) into n from app.ops_events
   where anon and created_at > now() - interval '1 minute';
  if n > v_baseline + 120 then
    raise exception
      'FAIL: anonymous throttle not capped at 120/minute (got % over baseline %)',
      n - v_baseline, v_baseline;
  end if;
  if exists (select 1 from app.ops_events
              where kind = 'signin_send_failed' and user_id is null and email is null) then
    raise exception 'FAIL: anon call with no email stored a row';
  end if;
end $$;
set role authenticated;

-- Anonymous-auth callers (a real auth.uid(), but an is_anonymous JWT claim)
-- share that same global anon bucket. The spray above already pinned it at
-- the 120 cap for this minute, so a client_error from an anonymous-auth
-- session right now must be dropped too, not given its own 120-row budget.
set app.test_uid = :p1_anon;
set app.test_jwt = '{"is_anonymous": true}';
do $$
begin
  perform public.log_ops_event('client_error', 'web', 'anon-auth-flood-check');
end $$;
set app.test_jwt = '';
reset role;
do $$
begin
  if exists (select 1 from app.ops_events
              where user_id = '00000000-0000-0000-0000-0000000000a4'::uuid
                and code = 'anon-auth-flood-check') then
    raise exception 'FAIL: anonymous-auth write bypassed the shared global anon bucket';
  end if;
end $$;
set role authenticated;

-- admin_person on an unknown person raises a clear error.
set app.test_uid = :f_uid;
do $$
begin
  begin
    perform public.admin_person('00000000-0000-0000-0000-0000000000fa'::uuid);
    raise exception 'FAIL: admin_person on an unknown uuid did not raise';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%no such person%' then
      raise exception 'FAIL: admin_person raised the wrong error for an unknown uuid: %', sqlerrm;
    end if;
  end;
end $$;

-- Every admin_* RPC this migration adds (plus admin_console_open) must be
-- unreachable by anon.
do $$
declare
  sig text;
  sigs text[] := array[
    'public.admin_home()',
    'public.admin_activity(timestamptz)',
    'public.admin_search(text)',
    'public.admin_person(uuid)',
    'public.admin_class(uuid)',
    'public.admin_session(uuid)',
    'public.admin_console_open()',
    'public.admin_set_faculty_audited(uuid, boolean)',
    'public.admin_list_invites_v2()',
    'public.admin_mint_invite(text, text)',
    'public.admin_revoke_invite(text)',
    'public.admin_audit_list(text, int)'
  ];
begin
  foreach sig in array sigs loop
    if has_function_privilege('anon', sig, 'execute') then
      raise exception 'FAIL: anon can execute %', sig;
    end if;
  end loop;
end $$;

-- The legacy, unaudited admin_set_faculty(uuid, boolean) has had its only
-- caller removed; authenticated must no longer be able to call it.
do $$
begin
  if has_function_privilege('authenticated', 'public.admin_set_faculty(uuid, boolean)',
                             'execute') then
    raise exception 'FAIL: authenticated can still execute the legacy admin_set_faculty';
  end if;
end $$;

-- ── Presence (20261006000100) ──────────────────────────────────────────────
-- Heartbeats from signed-in users (guests flagged), admin-only reads,
-- 2-minute online window, 90-day purge.
reset role;
set role authenticated;
set app.test_jwt = '';
set app.test_uid = :s1_uid;
do $$
begin
  perform public.heartbeat('ios', '1.3.2 (34)');
  perform public.heartbeat('ios', '1.3.2 (34)');
  perform public.heartbeat('web', 'web-2026-10-06');
  begin
    perform public.heartbeat('android');
    raise exception 'FAIL: unknown presence client accepted';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.admin_online();
    raise exception 'FAIL: student read who is online';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.admin_last_seen(auth.uid());
    raise exception 'FAIL: student read last seen';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
set app.test_uid = :p1_anon;
set app.test_jwt = '{"is_anonymous": true}';
do $$ begin perform public.heartbeat('web'); end $$;
set app.test_jwt = '';

reset role;
do $$
begin
  if has_function_privilege('anon', 'public.heartbeat(text, text)', 'execute') then
    raise exception 'FAIL: signed-out callers can send heartbeats';
  end if;
  if (select count(*) from app.presence
       where user_id = '00000000-0000-0000-0000-000000000001') <> 2 then
    raise exception 'FAIL: expected one presence row per client';
  end if;
  if not exists (select 1 from app.presence
                  where user_id = '00000000-0000-0000-0000-0000000000a4' and is_guest) then
    raise exception 'FAIL: anonymous guest not flagged';
  end if;
end $$;

set role authenticated;
set app.test_uid = :f_uid;
do $$
declare o jsonb;
begin
  o := public.admin_online();
  if (o ->> 'ios')::int < 1 or (o ->> 'web')::int < 2 or (o ->> 'guests')::int < 1
     or (o ->> 'total')::int < 2 then
    raise exception 'FAIL: online counts wrong: %', o;
  end if;
  if not exists (select 1 from jsonb_array_elements(o -> 'people') x
                  where x ->> 'user_id' = '00000000-0000-0000-0000-000000000001'
                    and x -> 'clients' ? 'ios' and x -> 'clients' ? 'web') then
    raise exception 'FAIL: online people missing s1 on both clients: %', o -> 'people';
  end if;
  if exists (select 1 from jsonb_array_elements(o -> 'people') x
              where x ->> 'user_id' = '00000000-0000-0000-0000-0000000000a4') then
    raise exception 'FAIL: guest listed by name';
  end if;
  if not (public.admin_last_seen('00000000-0000-0000-0000-000000000001') ?& array['ios', 'web']) then
    raise exception 'FAIL: last seen missing a client';
  end if;
end $$;

-- Older than 2 minutes is not online; older than 90 days is purged.
reset role;
update app.presence set last_seen_at = now() - interval '3 minutes'
 where user_id = '00000000-0000-0000-0000-000000000001' and client = 'ios';
insert into app.presence (user_id, client, last_seen_at)
values ('00000000-0000-0000-0000-000000000002', 'ios', now() - interval '91 days');
set role authenticated;
set app.test_uid = :f_uid;
do $$
begin
  if exists (select 1 from jsonb_array_elements(public.admin_online() -> 'people') x
              where x ->> 'user_id' = '00000000-0000-0000-0000-000000000001'
                and x -> 'clients' ? 'ios') then
    raise exception 'FAIL: a 3-minute-old heartbeat still counts as online';
  end if;
end $$;
reset role;
do $$
begin
  perform app.purge_ops_events();
  if exists (select 1 from app.presence where last_seen_at < now() - interval '90 days') then
    raise exception 'FAIL: purge left stale presence rows';
  end if;
  if not exists (select 1 from app.presence
                  where user_id = '00000000-0000-0000-0000-000000000001') then
    raise exception 'FAIL: purge removed fresh presence rows';
  end if;
end $$;

-- ── the breaking desk (20261116000200) ──────────────────────────────────────
-- Students and plain faculty are refused.
set role authenticated;
set app.test_uid = :s1_uid;
do $$
begin
  begin
    perform public.admin_publish_breaking('resigned',
      'The Secretary of Examples resigned today.', 'https://example.test/a',
      null, 'https://example.test/b');
    raise exception 'FAIL: student published a breaking item';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.admin_breaking_list();
    raise exception 'FAIL: student listed breaking items';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.breaking_feed();
    raise exception 'FAIL: a signed-in user read breaking_feed directly';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

set app.test_uid = :f_uid;   -- an admin
do $$
declare
  r jsonb;
  r2 jsonb;
  v_id uuid;
begin
  -- One unofficial source is not enough.
  begin
    perform public.admin_publish_breaking('resigned',
      'The Secretary of Examples resigned today.', 'https://example.test/a');
    raise exception 'FAIL: published with one unofficial source';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%second, different source%' then
      raise exception 'FAIL: wrong error for a missing second source: %', sqlerrm;
    end if;
  end;
  -- Nor is the same link twice.
  begin
    perform public.admin_publish_breaking('resigned',
      'The Secretary of Examples resigned today.', 'https://example.test/a',
      null, 'https://example.test/a');
    raise exception 'FAIL: the same link counted as two sources';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  -- Not https, a dash in the copy, an unknown kind, a too-short headline.
  begin
    perform public.admin_publish_breaking('resigned',
      'The Secretary of Examples resigned today.', 'http://example.test/a',
      null, 'https://example.test/b');
    raise exception 'FAIL: accepted a source that is not https';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.admin_publish_breaking('resigned',
      'The Secretary of Examples resigned — effective today.',
      'https://example.test/a', null, 'https://example.test/b');
    raise exception 'FAIL: accepted a long dash in the headline';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%instead of a dash%' then
      raise exception 'FAIL: wrong error for a dash: %', sqlerrm;
    end if;
  end;
  begin
    perform public.admin_publish_breaking('fired',
      'The Secretary of Examples was removed today.', 'https://example.test/a',
      null, 'https://example.test/b');
    raise exception 'FAIL: accepted an unknown kind';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.admin_publish_breaking('other', 'Too short.',
      'https://example.test/a', null, 'https://example.test/b');
    raise exception 'FAIL: accepted a headline that is too short';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;

  -- Two sources: published.
  r := public.admin_publish_breaking('resigned',
    '  The Secretary of Examples resigned today.  ', 'https://example.test/a',
    'She will leave at the end of the month.', 'https://example.test/b');
  v_id := (r ->> 'id')::uuid;
  if v_id is null or (r ->> 'duplicate')::boolean or not (r ->> 'notify')::boolean then
    raise exception 'FAIL: publish result wrong: %', r;
  end if;
  -- No pg_net in the test database, so no immediate poll; the schedule
  -- delivers it.
  if (r ->> 'kicked')::boolean then
    raise exception 'FAIL: kicked without pg_net';
  end if;
  perform set_config('app.breaking_id', v_id::text, false);

  -- A second press within ten minutes changes nothing.
  r2 := public.admin_publish_breaking('resigned',
    'the secretary of examples resigned today.', 'https://example.test/a',
    null, 'https://example.test/b');
  if (r2 ->> 'id')::uuid <> v_id or not (r2 ->> 'duplicate')::boolean then
    raise exception 'FAIL: a double press published twice: %', r2;
  end if;
  if jsonb_array_length(public.admin_breaking_list()) <> 1 then
    raise exception 'FAIL: expected one breaking item';
  end if;

  -- One official source is enough, and it can be feed-only.
  r := public.admin_publish_breaking('appointed',
    'The President named an acting Secretary of Examples.',
    'https://example.test/official', null, null, true, false);
  if (r ->> 'notify')::boolean then
    raise exception 'FAIL: notify=false was not kept';
  end if;

  if jsonb_array_length(public.admin_breaking_list()) <> 2 then
    raise exception 'FAIL: admin_breaking_list should show both items';
  end if;
end $$;

-- The feed the pulse function reads (service role), and one announcement.
reset role;
do $$
declare
  f jsonb;
  item jsonb;
  poll jsonb;
begin
  -- Both publishes are in the audit log; the double press is not.
  if (select count(*) from app.admin_audit where action = 'breaking_publish') <> 2 then
    raise exception 'FAIL: publishes were not audited';
  end if;
  f := public.breaking_feed();
  if jsonb_array_length(f) <> 2 then
    raise exception 'FAIL: breaking_feed should hold two items: %', f;
  end if;
  select e into item from jsonb_array_elements(f) e
   where e ->> 'guid' = 'people:desk:' || current_setting('app.breaking_id');
  if item is null then raise exception 'FAIL: published item missing from the feed'; end if;
  if item ->> 'title' <> 'The Secretary of Examples resigned today.' then
    raise exception 'FAIL: the headline was not trimmed: %', item ->> 'title';
  end if;
  if item ->> 'kind' <> 'resigned' or not (item ->> 'major')::boolean
     or not (item ->> 'reported')::boolean
     or item ->> 'url' <> 'https://example.test/a'
     or item ->> 'published_at' !~ '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$' then
    raise exception 'FAIL: feed item shape wrong: %', item;
  end if;
  if exists (select 1 from jsonb_array_elements(f) e
              where e ->> 'kind' = 'appointed' and (e ->> 'major')::boolean) then
    raise exception 'FAIL: a feed-only item was marked major';
  end if;

  -- The poller announces it once, through the shared seen-list.
  poll := public.washington_poll(null, null, null, jsonb_build_array(item));
  if jsonb_array_length(poll -> 'wh_new') <> 1 then
    raise exception 'FAIL: the breaking item was not announced: %', poll;
  end if;
  poll := public.washington_poll(null, null, null, jsonb_build_array(item));
  if jsonb_array_length(poll -> 'wh_new') <> 0 then
    raise exception 'FAIL: the breaking item was announced twice';
  end if;
end $$;
set role authenticated;

-- Retraction: out of the feed at once, still listed, audited.
set app.test_uid = :f_uid;
do $$
declare r jsonb;
begin
  begin
    perform public.admin_retract_breaking('00000000-0000-0000-0000-0000000000ff');
    raise exception 'FAIL: retracted an item that does not exist';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%no such item%' then
      raise exception 'FAIL: wrong error for an unknown item: %', sqlerrm;
    end if;
  end;
  r := public.admin_retract_breaking(
    current_setting('app.breaking_id')::uuid, 'The report was wrong.');
  if r ->> 'retracted_at' is null then
    raise exception 'FAIL: retract returned no time: %', r;
  end if;
  if not exists (select 1 from jsonb_array_elements(public.admin_breaking_list()) e
                  where e ->> 'id' = current_setting('app.breaking_id')
                    and e ->> 'retraction_note' = 'The report was wrong.') then
    raise exception 'FAIL: the retracted item should stay in the admin list';
  end if;
end $$;
set app.test_uid = :s1_uid;
do $$
begin
  begin
    perform public.admin_retract_breaking(current_setting('app.breaking_id')::uuid);
    raise exception 'FAIL: student retracted a breaking item';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
reset role;
do $$
begin
  if exists (select 1 from jsonb_array_elements(public.breaking_feed()) e
              where e ->> 'guid' = 'people:desk:' || current_setting('app.breaking_id')) then
    raise exception 'FAIL: a retracted item is still in the feed';
  end if;
  if (select count(*) from app.admin_audit where action = 'breaking_retract') <> 1 then
    raise exception 'FAIL: the retraction was not audited';
  end if;
end $$;

-- ── Today's 5 (20261116000300) ──────────────────────────────────────────────
-- The day runs noon to noon, Eastern.
reset role;
do $$
declare
  v_today date := app.daily_five_day();
  v_set uuid[];
  v_next uuid[];
begin
  if app.daily_five_day('2031-03-03 16:30:00+00') <> date '2031-03-02' then
    raise exception 'FAIL: 11:30 Eastern should still be the previous day';
  end if;
  if app.daily_five_day('2031-03-03 17:30:00+00') <> date '2031-03-03' then
    raise exception 'FAIL: 12:30 Eastern should be the new day';
  end if;
  if app.daily_five_closes(date '2031-03-03') <> timestamptz '2031-03-04 17:00:00+00' then
    raise exception 'FAIL: a day should close at noon Eastern the next day';
  end if;

  -- The set: five distinct questions, stored, stable, and not repeated the
  -- next day.
  v_set := app.daily_five_set(v_today);
  if cardinality(v_set) <> 5
     or (select count(distinct x) from unnest(v_set) x) <> 5 then
    raise exception 'FAIL: the daily five is not five distinct questions: %', v_set;
  end if;
  if app.daily_five_set(v_today) <> v_set then
    raise exception 'FAIL: the daily five changed on a second read';
  end if;
  if exists (select 1 from unnest(v_set) x
              join public.questions q on q.id = x
             where q.review_status <> 'published' or q.cohort_id is not null) then
    raise exception 'FAIL: the daily five holds an unpublished or class question';
  end if;
  v_next := app.daily_five_set(v_today + 1);
  if v_next && v_set then
    raise exception 'FAIL: tomorrow repeats a question from today';
  end if;
  delete from app.daily_five_sets where day = v_today + 1;

  -- Answers for the tests below: s1 misses the first question, s2 gets all.
  perform set_config('app.five_s1', (
    select jsonb_agg(jsonb_build_object(
             'question_id', k.question_id,
             'chosen_key', case when k.question_id = v_set[1]
                                then k.answer_key || 'x' else k.answer_key end))::text
      from app.question_keys k where k.question_id = any (v_set)), false);
  perform set_config('app.five_s2', (
    select jsonb_agg(jsonb_build_object(
             'question_id', k.question_id, 'chosen_key', k.answer_key))::text
      from app.question_keys k where k.question_id = any (v_set)), false);
  perform set_config('app.five_stranger', (
    select q.id::text from public.questions q
     where q.id <> all (v_set) limit 1), false);
end $$;
set role authenticated;

-- Signed out: refused.
set app.test_uid = '';
do $$
begin
  begin
    perform public.daily_five();
    raise exception 'FAIL: a signed-out caller read the daily five';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

set app.test_uid = :s1_uid;
do $$
declare
  d jsonb;
  a jsonb := current_setting('app.five_s1')::jsonb;
begin
  d := public.daily_five();
  if jsonb_array_length(d -> 'question_ids') <> 5 or d -> 'me' <> 'null'::jsonb then
    raise exception 'FAIL: daily_five before playing: %', d;
  end if;
  if d ->> 'closes_at' !~ '^\d{4}-\d{2}-\d{2}T\d{2}:00:00Z$' then
    raise exception 'FAIL: closes_at shape: %', d ->> 'closes_at';
  end if;
  if (d -> 'everyone' ->> 'played')::int <> 0
     or d -> 'everyone' -> 'beat_percent' <> 'null'::jsonb then
    raise exception 'FAIL: nobody has played yet: %', d -> 'everyone';
  end if;

  -- Not five, a question from outside the set, the same question twice.
  begin
    perform public.submit_daily_five(a - 0, 30);
    raise exception 'FAIL: accepted four answers';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.submit_daily_five(
      jsonb_set(a, '{0,question_id}', to_jsonb(current_setting('app.five_stranger'))), 30);
    raise exception 'FAIL: accepted a question from outside the set';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.submit_daily_five(jsonb_set(a, '{0}', a -> 1), 30);
    raise exception 'FAIL: accepted the same question twice';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.submit_daily_five(a, 30, current_date + 2);
    raise exception 'FAIL: accepted a day that has not started';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;

  -- The one try: graded by the server, four of five.
  d := public.submit_daily_five(a, 55);
  if (d -> 'me' ->> 'score')::int <> 4 or (d -> 'me' ->> 'seconds')::int <> 55 then
    raise exception 'FAIL: s1 should score 4 in 55 seconds: %', d -> 'me';
  end if;
  if (select count(*) from jsonb_array_elements(d -> 'me' -> 'answers') e
       where (e ->> 'correct')::boolean) <> 4 then
    raise exception 'FAIL: per-answer grading wrong: %', d -> 'me' -> 'answers';
  end if;
  if (d -> 'everyone' ->> 'played')::int <> 1 then
    raise exception 'FAIL: played count after one attempt: %', d -> 'everyone';
  end if;

  -- A second try, this time all correct, changes nothing.
  d := public.submit_daily_five(current_setting('app.five_s2')::jsonb, 5);
  if (d -> 'me' ->> 'score')::int <> 4 or (d -> 'me' ->> 'seconds')::int <> 55 then
    raise exception 'FAIL: a second try replaced the first: %', d -> 'me';
  end if;
  d := public.daily_five();
  if (d -> 'me' ->> 'score')::int <> 4 then
    raise exception 'FAIL: daily_five after playing: %', d -> 'me';
  end if;
  perform set_config('app.five_class',
    coalesce(d -> 'class' ->> 'cohort_id', ''), false);
  if d -> 'class' <> 'null'::jsonb then
    if (d -> 'class' ->> 'played')::int <> 1 or (d -> 'class' ->> 'rank')::int <> 1
       or not (d -> 'class' -> 'top' -> 0 ->> 'you')::boolean then
      raise exception 'FAIL: class block after s1 played: %', d -> 'class';
    end if;
  end if;
  -- Fewer than five others: no percentage.
  if d -> 'everyone' -> 'beat_percent' <> 'null'::jsonb then
    raise exception 'FAIL: a percentage was shown with nobody to compare to';
  end if;
end $$;

-- A second student gets all five, faster.
set app.test_uid = :s2_uid;
do $$
declare d jsonb;
begin
  d := public.submit_daily_five(current_setting('app.five_s2')::jsonb, 40);
  if (d -> 'me' ->> 'score')::int <> 5 then
    raise exception 'FAIL: s2 should score 5: %', d -> 'me';
  end if;
  if (d -> 'everyone' ->> 'played')::int <> 2 then
    raise exception 'FAIL: played count after two attempts: %', d -> 'everyone';
  end if;
end $$;

-- With five others to compare against, the percentage appears, and a
-- class shows its own top three only.
reset role;
do $$
declare
  v_day date := app.daily_five_day();
  v_answers jsonb;
  i int;
  v_uid uuid;
begin
  select answers into v_answers from app.daily_five_attempts
   where day = v_day and user_id = '00000000-0000-0000-0000-000000000002';
  for i in 1..5 loop
    v_uid := ('00000000-0000-0000-0000-0000000005f' || i)::uuid;
    insert into auth.users (id, email) values (v_uid, 'five' || i || '@example.test');
    insert into public.profiles (id, handle) values (v_uid, 'five_player_' || i)
      on conflict (id) do nothing;
    -- Three do worse than s1 (4 in 55s), two do better.
    insert into app.daily_five_attempts (day, user_id, score, seconds, answers)
    values (v_day, v_uid, case when i <= 3 then 2 else 5 end, 60, v_answers);
  end loop;
end $$;
set role authenticated;
set app.test_uid = :s1_uid;
do $$
declare d jsonb;
begin
  d := public.daily_five();
  -- Others: s2 (5), three with 2, two with 5. s1 beat 3 of 6.
  if (d -> 'everyone' ->> 'beat_percent')::int <> 50
     or d -> 'everyone' ->> 'scope' <> 'everyone' then
    raise exception 'FAIL: s1 should have beaten 50 percent of everyone: %', d -> 'everyone';
  end if;
  if d -> 'class' <> 'null'::jsonb then
    if jsonb_array_length(d -> 'class' -> 'top') > 3 then
      raise exception 'FAIL: more than three names in the class top';
    end if;
    if exists (select 1 from jsonb_array_elements(d -> 'class' -> 'top') e
                where e ->> 'handle' like 'five_player_%') then
      raise exception 'FAIL: a stranger''s handle leaked into the class top';
    end if;
  end if;
end $$;


-- ── admin operating picture ────────────────────────────────────────────────
-- Refused for a student, allowed for an admin, never reachable by anon.
set role authenticated;
set app.test_uid = :s1_uid;
do $$
begin
  begin
    perform public.admin_picture();
    raise exception 'FAIL: student read admin_picture';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%admin only%' then
      raise exception 'FAIL: admin_picture raised the wrong error: %', sqlerrm;
    end if;
  end;
end $$;

set app.test_uid = :f_uid;
do $$
declare
  p jsonb;
  c jsonb;
begin
  p := public.admin_picture('America/Chicago');
  if p ->> 'tz' <> 'America/Chicago' then
    raise exception 'FAIL: admin_picture ignored a valid time zone: %', p ->> 'tz';
  end if;
  if jsonb_array_length(p -> 'days') <> 14 then
    raise exception 'FAIL: admin_picture should return 14 days, got %',
      jsonb_array_length(p -> 'days');
  end if;
  if (p -> 'now' ->> 'students')::int < 1 then
    raise exception 'FAIL: admin_picture counts no students: %', p -> 'now';
  end if;
  if (p -> 'now' ->> 'on_track')::int > (p -> 'now' ->> 'students')::int
     or (p -> 'now' ->> 'practised_7d')::int > (p -> 'now' ->> 'students')::int
     or (p -> 'now' ->> 'live_7d')::int > (p -> 'now' ->> 'students')::int then
    raise exception 'FAIL: admin_picture shares exceed the student count: %', p -> 'now';
  end if;
  if (select sum((d ->> 'answers')::int) from jsonb_array_elements(p -> 'days') d) < 1 then
    raise exception 'FAIL: admin_picture days carry no answers';
  end if;
  select k into c from jsonb_array_elements(p -> 'classes') k
   where k ->> 'name' = 'Civics Section A';
  if c is null then
    raise exception 'FAIL: admin_picture classes missing the smoke class';
  end if;
  if (c ->> 'on_track')::int > (c ->> 'students')::int then
    raise exception 'FAIL: class on_track exceeds its students: %', c;
  end if;
  if jsonb_typeof(p -> 'questions') <> 'array' then
    raise exception 'FAIL: admin_picture questions is not an array';
  end if;
  -- Demo classes are listed, flagged, and kept out of the system numbers.
  if exists (select 1 from public.cohorts where is_demo)
     and not exists (select 1 from jsonb_array_elements(p -> 'classes') k
                      where (k ->> 'is_demo')::boolean) then
    raise exception 'FAIL: admin_picture dropped demo classes from the list';
  end if;
  -- An unknown zone falls back to UTC instead of failing.
  p := public.admin_picture('Not/AZone');
  if p ->> 'tz' <> 'UTC' then
    raise exception 'FAIL: admin_picture did not fall back to UTC: %', p ->> 'tz';
  end if;
  -- No snapshot yet: the day rows carry no on-track history.
  if exists (select 1 from jsonb_array_elements(p -> 'days') d
              where d ->> 'on_track' is not null) then
    raise exception 'FAIL: on-track history present before any snapshot';
  end if;
end $$;

-- The snapshot is one row per day however often it runs, and matches the
-- live number.
reset role;
do $$
declare n record;
begin
  perform app.snapshot_on_track();
  perform app.snapshot_on_track();
  if (select count(*) from app.on_track_daily) <> 1 then
    raise exception 'FAIL: on-track snapshot is not one row per day';
  end if;
  select * into n from app.on_track_now();
  if not exists (select 1 from app.on_track_daily o
                  where o.students = n.students and o.on_track = n.on_track) then
    raise exception 'FAIL: on-track snapshot differs from the live number';
  end if;
end $$;
set role authenticated;
set app.test_uid = :f_uid;
do $$
declare p jsonb;
begin
  p := public.admin_picture('UTC');
  if not exists (select 1 from jsonb_array_elements(p -> 'days') d
                  where d ->> 'on_track' is not null) then
    raise exception 'FAIL: snapshot row missing from admin_picture days';
  end if;
  if not exists (select 1 from jsonb_array_elements(p -> 'days') d
                  where d ->> 'students' = p -> 'now' ->> 'students'
                    and d ->> 'on_track' = p -> 'now' ->> 'on_track') then
    raise exception 'FAIL: admin_picture and the snapshot disagree: % vs %',
      p -> 'now', p -> 'days';
  end if;
end $$;
reset role;
do $$
begin
  if has_function_privilege('anon', 'public.admin_picture(text)', 'execute') then
    raise exception 'FAIL: anon can execute public.admin_picture(text)';
  end if;
end $$;

-- ── saved live sessions (20261117000100) ────────────────────────────────────
-- A student cannot save, list, start or delete one.
set role authenticated;
set app.test_uid = :s1_uid;
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  v_q jsonb := (select jsonb_agg(id) from (select id from public.questions
                  where cohort_id is null and review_status = 'published'
                  order by id limit 3) q);
begin
  begin
    perform public.save_live_session_draft(v_cohort, 'Week three review', v_q);
    raise exception 'FAIL: a student saved a live session';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.live_session_drafts(v_cohort);
    raise exception 'FAIL: a student listed saved live sessions';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

set app.test_uid = :f_uid;
do $$
declare
  v_cohort uuid := (select id from public.cohorts where name = 'Civics Section A');
  v_q jsonb := (select jsonb_agg(id) from (select id from public.questions
                  where cohort_id is null and review_status = 'published'
                  order by id limit 3) q);
  v_before int := (select count(*) from public.live_sessions where cohort_id = v_cohort);
  r jsonb;
  l jsonb;
  v_planned uuid;
  v_other uuid;
  v_live uuid;
begin
  -- What a saved session must have.
  begin
    perform public.save_live_session_draft(v_cohort, 'ab', v_q);
    raise exception 'FAIL: saved with a two-letter title';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.save_live_session_draft(v_cohort, 'POS 2041 week 3', v_q);
    raise exception 'FAIL: saved with a course number in the title';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%course number%' then
      raise exception 'FAIL: wrong error for a course number: %', sqlerrm;
    end if;
  end;
  begin
    perform public.save_live_session_draft(v_cohort, 'Week three review', '[]'::jsonb);
    raise exception 'FAIL: saved with no questions';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.save_live_session_draft(v_cohort, 'Week three review',
      v_q || jsonb_build_array(v_q -> 0));
    raise exception 'FAIL: saved with a question repeated';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.save_live_session_draft(v_cohort, 'Week three review',
      jsonb_build_array('00000000-0000-0000-0000-00000000dead'));
    raise exception 'FAIL: saved with an unknown question';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.save_live_session_draft(v_cohort, 'Week three review', v_q, 3);
    raise exception 'FAIL: saved with a three second timer';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;

  -- Saved, with a planned time. Nothing goes live.
  r := public.save_live_session_draft(v_cohort, '  Week three review  ', v_q, 25,
         false, now() + interval '2 days');
  v_planned := (r ->> 'id')::uuid;
  if v_planned is null or (r ->> 'question_count')::int <> 3
     or (r ->> 'locked_now')::int <> 0 then
    raise exception 'FAIL: save result wrong: %', r;
  end if;
  if (select count(*) from public.live_sessions where cohort_id = v_cohort) <> v_before then
    raise exception 'FAIL: saving a session opened a live one';
  end if;

  -- A second one with no planned time sorts after the planned one.
  r := public.save_live_session_draft(v_cohort, 'Spare quiz', v_q);
  v_other := (r ->> 'id')::uuid;
  l := public.live_session_drafts(v_cohort);
  if jsonb_array_length(l) <> 2
     or (l -> 0 ->> 'id')::uuid <> v_planned
     or l -> 0 ->> 'title' <> 'Week three review'
     or (l -> 0 ->> 'question_seconds')::int <> 25
     or l -> 0 -> 'planned_for' = 'null'::jsonb
     or (l -> 0 ->> 'question_count')::int <> 3 then
    raise exception 'FAIL: saved sessions list wrong: %', l;
  end if;

  -- Edit it.
  r := public.save_live_session_draft(v_cohort, 'Week three review, part two',
         v_q, 30, false, null, v_planned);
  if (r ->> 'id')::uuid <> v_planned then
    raise exception 'FAIL: an edit made a new saved session: %', r;
  end if;
  l := public.live_session_drafts(v_cohort);
  if jsonb_array_length(l) <> 2
     or not exists (select 1 from jsonb_array_elements(l) e
                     where (e ->> 'id')::uuid = v_planned
                       and e ->> 'title' = 'Week three review, part two'
                       and (e ->> 'question_seconds')::int = 30) then
    raise exception 'FAIL: the edit was not saved: %', l;
  end if;

  -- Start it: one lobby, with what was saved.
  r := public.start_live_session_draft(v_planned);
  v_live := (r ->> 'id')::uuid;
  if v_live is null or coalesce(r ->> 'join_code', '') = ''
     or (r ->> 'draft_id')::uuid <> v_planned then
    raise exception 'FAIL: start result wrong: %', r;
  end if;
  if not exists (select 1 from public.live_sessions s
                  where s.id = v_live and s.status = 'lobby'
                    and s.title = 'Week three review, part two'
                    and s.question_seconds = 30
                    and s.question_ids = v_q) then
    raise exception 'FAIL: the live session does not match what was saved';
  end if;
  if (select count(*) from public.live_sessions where cohort_id = v_cohort) <> v_before + 1 then
    raise exception 'FAIL: starting opened more than one live session';
  end if;

  -- It cannot be started or edited twice, and leaves the default list.
  begin
    perform public.start_live_session_draft(v_planned);
    raise exception 'FAIL: a saved session was started twice';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%already started%' then
      raise exception 'FAIL: wrong error for a second start: %', sqlerrm;
    end if;
  end;
  begin
    perform public.save_live_session_draft(v_cohort, 'Changed after the fact',
      v_q, 20, false, null, v_planned);
    raise exception 'FAIL: a started saved session was edited';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  l := public.live_session_drafts(v_cohort);
  if jsonb_array_length(l) <> 1 or (l -> 0 ->> 'id')::uuid <> v_other then
    raise exception 'FAIL: a started session is still in the list: %', l;
  end if;
  l := public.live_session_drafts(v_cohort, true);
  if not exists (select 1 from jsonb_array_elements(l) e
                  where (e ->> 'id')::uuid = v_planned
                    and (e ->> 'started_session')::uuid = v_live) then
    raise exception 'FAIL: the started session is missing from the full list: %', l;
  end if;

  -- Tidy up: end the lobby, delete the other saved session.
  perform public.end_live_session(v_live);
  perform public.delete_live_session_draft(v_other);
  if jsonb_array_length(public.live_session_drafts(v_cohort)) <> 0 then
    raise exception 'FAIL: delete left a saved session behind';
  end if;
  begin
    perform public.delete_live_session_draft(v_other);
    raise exception 'FAIL: deleted a saved session twice';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;


-- ── archiving and deleting classes ─────────────────────────────────────────
-- A class made for this test: one faculty (f_uid, also an admin), one
-- student with a practice answer, one ended live session.
reset role;
set role authenticated;
set app.test_uid = :f_uid;
insert into public.cohorts (name, term, created_by)
values ('Archive Me', '2026F', :f_uid);
select id as arch_id, join_code as arch_code from public.cohorts
 where name = 'Archive Me' \gset
set app.test_uid = :s2_uid;
select public.join_cohort(:'arch_code') as arch_joined \gset

reset role;
-- A practice answer in the class, written as the server would.
insert into public.events (event_id, user_id, cohort_id, type, question_id,
                           chosen_key, correct, client_ts)
select gen_random_uuid(), :s2_uid, :'arch_id', 'answer', q.id, 'A', false, now()
  from public.questions q where q.cohort_id is null and q.review_status = 'published'
 limit 1;

set role authenticated;
set app.test_uid = :s2_uid;
do $$
begin
  begin
    perform public.admin_archive_class(
      (select id from public.cohorts where name = 'Archive Me'), true);
    raise exception 'FAIL: a student archived a class';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%admin only%' then
      raise exception 'FAIL: archive raised the wrong error: %', sqlerrm;
    end if;
  end;
end $$;

set app.test_uid = :f_uid;
do $$
declare
  v_id uuid := (select id from public.cohorts where name = 'Archive Me');
  r jsonb;
  h jsonb;
  p jsonb;
  n_before int;
begin
  -- Listed everywhere before archiving.
  h := public.admin_home();
  n_before := (h -> 'totals' ->> 'classes')::int;
  if not exists (select 1 from jsonb_array_elements(h -> 'funnel') f
                  where (f ->> 'cohort_id')::uuid = v_id) then
    raise exception 'FAIL: the new class is missing from admin_home';
  end if;
  if not exists (select 1 from public.my_faculty_overview() o where o.cohort_id = v_id) then
    raise exception 'FAIL: the new class is missing from the instructor list';
  end if;

  -- Deleting before archiving is refused.
  begin
    perform public.admin_delete_class(v_id, 'Archive Me');
    raise exception 'FAIL: deleted a class that was not archived';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%archive the class before deleting it%' then
      raise exception 'FAIL: delete raised the wrong error: %', sqlerrm;
    end if;
  end;

  r := public.admin_archive_class(v_id, true);
  if r ->> 'archived_at' is null then
    raise exception 'FAIL: archive returned no time: %', r;
  end if;

  -- Gone from the home, the picture and the instructor list.
  h := public.admin_home();
  if (h -> 'totals' ->> 'classes')::int <> n_before - 1 then
    raise exception 'FAIL: archived class still counted: % then %',
      n_before, h -> 'totals' ->> 'classes';
  end if;
  if exists (select 1 from jsonb_array_elements(h -> 'funnel') f
              where (f ->> 'cohort_id')::uuid = v_id) then
    raise exception 'FAIL: archived class still in admin_home';
  end if;
  p := public.admin_picture();
  if exists (select 1 from jsonb_array_elements(p -> 'classes') k
              where (k ->> 'cohort_id')::uuid = v_id) then
    raise exception 'FAIL: archived class still in admin_picture';
  end if;
  if exists (select 1 from public.my_faculty_overview() o where o.cohort_id = v_id) then
    raise exception 'FAIL: archived class still in the instructor list';
  end if;

  -- Still found by search, marked, and its record says so.
  if not exists (select 1 from public.admin_search('Archive Me') x
                  where x.id = v_id and x.subtitle like 'archived · %') then
    raise exception 'FAIL: search does not mark the archived class';
  end if;
  r := public.admin_class(v_id);
  if r -> 'facts' ->> 'archived_at' is null or r -> 'facts' ->> 'archived_by' <> 'prof_p' then
    raise exception 'FAIL: admin_class facts lack the archive: %', r -> 'facts';
  end if;

  -- Restore brings it back; archive again for the delete checks.
  r := public.admin_archive_class(v_id, false);
  if r ->> 'archived_at' is not null
     or not exists (select 1 from public.my_faculty_overview() o where o.cohort_id = v_id) then
    raise exception 'FAIL: restore did not bring the class back: %', r;
  end if;
  perform public.admin_archive_class(v_id, true);

  -- The name must match exactly.
  begin
    perform public.admin_delete_class(v_id, 'archive me');
    raise exception 'FAIL: deleted with the wrong name';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%type the class name exactly%' then
      raise exception 'FAIL: delete raised the wrong error: %', sqlerrm;
    end if;
  end;

  perform public.admin_delete_class(v_id, '  Archive Me ');
  if exists (select 1 from public.cohorts where id = v_id) then
    raise exception 'FAIL: delete left the class behind';
  end if;
  if not exists (select 1 from public.admin_audit_list('class_deleted', 10) a
                  where a.target_cohort = v_id and a.details ->> 'name' = 'Archive Me') then
    raise exception 'FAIL: delete was not audited';
  end if;
  if (select count(*) from public.admin_audit_list(null, 50) a
       where a.target_cohort = v_id
         and a.action in ('class_archived', 'class_restored')) < 3 then
    raise exception 'FAIL: archive and restore were not audited';
  end if;
end $$;

-- The student's practice answer survives, without the class; enrolment is gone.
reset role;
do $$
begin
  if not exists (select 1 from public.events
                  where user_id = '00000000-0000-0000-0000-000000000002'
                    and cohort_id is null and type = 'answer') then
    raise exception 'FAIL: deleting the class lost the student''s practice answer';
  end if;
  if exists (select 1 from public.cohort_members m
              where not exists (select 1 from public.cohorts c where c.id = m.cohort_id)) then
    raise exception 'FAIL: delete left enrolments without a class';
  end if;
end $$;

-- ── content reports (20261217000100) ───────────────────────────────────────
-- Nobody reaches the table directly; signed-out and anonymous callers are
-- refused; a repeat returns the same ticket; 10 an hour; holds; Today's 5
-- skips held questions; admin queue, status and hold are admin-only and
-- audited; the alert throttle is service-role only.
reset role;
select q.id::text as cr_q1 from public.questions q
 where q.cohort_id is null and q.review_status = 'published'
 order by q.id limit 1 \gset
select set_config('app.cr_q1', :'cr_q1', false) \g /dev/null

set role anon;
set app.test_uid = '';
do $$
begin
  begin
    perform public.submit_content_report('question', 'x', 'wrong_fact');
    raise exception 'FAIL: anon filed a content report';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform 1 from public.content_reports;
    raise exception 'FAIL: anon read content_reports';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  -- Which items are held is public; who reported is not.
  perform 1 from public.content_holds();
end $$;

set role authenticated;
set app.test_uid = '';
do $$
begin
  begin
    perform public.submit_content_report('question', 'x', 'wrong_fact');
    raise exception 'FAIL: a signed-out caller filed a content report';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%sign in%' then
      raise exception 'FAIL: signed-out report raised the wrong error: %', sqlerrm;
    end if;
  end;
end $$;

set app.test_uid = :s1_uid;
set app.test_jwt = '{"is_anonymous": true}';
do $$
begin
  begin
    perform public.submit_content_report('question', 'x', 'wrong_fact');
    raise exception 'FAIL: an anonymous session filed a content report';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;
set app.test_jwt = '';

do $$
declare
  v_q   text := current_setting('app.cr_q1', true);
  v_id  uuid;
  v_id2 uuid;
begin
  -- No direct access, even signed in.
  begin
    perform 1 from public.content_reports;
    raise exception 'FAIL: a student read content_reports directly';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    insert into public.content_reports (content_type, content_id, reason)
    values ('question', 'direct', 'wrong_fact');
    raise exception 'FAIL: a student inserted into content_reports directly';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;

  -- Bad input is refused.
  begin
    perform public.submit_content_report('party', 'x', 'wrong_fact');
    raise exception 'FAIL: accepted an unknown content type';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.submit_content_report('question', 'x', 'biased_against_me');
    raise exception 'FAIL: accepted an unknown reason';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.submit_content_report('question', '   ', 'wrong_fact');
    raise exception 'FAIL: accepted an empty content id';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.submit_content_report('question', 'x', 'wrong_fact', repeat('a', 501));
    raise exception 'FAIL: accepted a note over 500 characters';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;

  v_id := public.submit_content_report('question', v_q, 'wrong_answer',
    'The answer key says B but the text says C.', 'abc123', 'practice', '1.3.5+39');
  if v_id is null then raise exception 'FAIL: submit returned no id'; end if;
  -- The same person again: the same ticket, no error.
  v_id2 := public.submit_content_report('question', v_q, 'wrong_fact');
  if v_id2 <> v_id then
    raise exception 'FAIL: a repeat report made a second ticket';
  end if;
  perform set_config('app.cr_s1_report', v_id::text, false);

  -- One person is not enough to hold an item.
  if exists (select 1 from public.content_holds() h
              where h.content_type = 'question' and h.content_id = v_q) then
    raise exception 'FAIL: one report held the item';
  end if;
end $$;

-- The row is as filed: reporter from the session, top priority, new.
reset role;
do $$
declare r public.content_reports%rowtype;
begin
  select * into r from public.content_reports
   where id = current_setting('app.cr_s1_report')::uuid;
  if r.reporter <> '00000000-0000-0000-0000-000000000001'
     or r.priority <> 'p0' or r.status <> 'new'
     or r.surface <> 'practice' or r.content_version <> 'abc123' then
    raise exception 'FAIL: the stored report is wrong: %', row_to_json(r);
  end if;
  if (select count(*) from public.content_reports) <> 1 then
    raise exception 'FAIL: expected exactly one report row';
  end if;
end $$;

-- A second person: now the item is held.
set role authenticated;
set app.test_uid = :s2_uid;
do $$
declare v_q text := current_setting('app.cr_q1', true);
begin
  perform public.submit_content_report('explanation', v_q, 'source_mismatch');
  if exists (select 1 from public.content_holds() h
              where h.content_type = 'question' and h.content_id = v_q) then
    raise exception 'FAIL: reports on different types were pooled';
  end if;
  perform public.submit_content_report('question', v_q, 'wrong_fact');
  if not exists (select 1 from public.content_holds() h
                  where h.content_type = 'question' and h.content_id = v_q) then
    raise exception 'FAIL: two people reporting did not hold the item';
  end if;
end $$;

-- Ten an hour per person; a repeat still answers at the limit.
set app.test_uid = :s1_uid;
do $$
declare
  i int;
  v_q text := current_setting('app.cr_q1', true);
begin
  for i in 1..9 loop
    perform public.submit_content_report('vocabulary', 'term-' || i, 'unclear');
  end loop;
  begin
    perform public.submit_content_report('vocabulary', 'term-10', 'unclear');
    raise exception 'FAIL: an 11th report in an hour was accepted';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%too many reports%' then
      raise exception 'FAIL: rate limit raised the wrong error: %', sqlerrm;
    end if;
  end;
  if public.submit_content_report('question', v_q, 'other')
     <> current_setting('app.cr_s1_report')::uuid then
    raise exception 'FAIL: a repeat at the limit did not return the ticket';
  end if;
end $$;

-- Today's 5 never picks a held question.
reset role;
do $$
declare
  v_day  date := app.daily_five_day() + 40;
  v_set  uuid[];
  v_next uuid[];
begin
  v_set := app.daily_five_set(v_day);
  delete from app.daily_five_sets where day = v_day;
  insert into app.content_item_holds (content_type, content_id, on_hold)
  values ('question', v_set[1]::text, true);
  v_next := app.daily_five_set(v_day);
  if v_set[1] = any (v_next) then
    raise exception 'FAIL: Today''s 5 picked a held question';
  end if;
  if cardinality(v_next) <> 5 then
    raise exception 'FAIL: holding one question broke the daily five';
  end if;
  delete from app.daily_five_sets where day = v_day;
  delete from app.content_item_holds where content_id = v_set[1]::text;

  -- The reported-by-two question is held as well.
  if exists (select 1 from unnest(app.daily_five_set(v_day + 1)) x
              where x::text = current_setting('app.cr_q1')) then
    raise exception 'FAIL: Today''s 5 picked a question two people reported';
  end if;
  delete from app.daily_five_sets where day = v_day + 1;
end $$;

-- Admin tools are refused to a student.
set role authenticated;
set app.test_uid = :s1_uid;
do $$
begin
  begin
    perform public.admin_content_reports();
    raise exception 'FAIL: a student read the report queue';
  exception when others then
    if sqlerrm like 'FAIL:%' then raise; end if;
    if sqlerrm not like '%admin only%' then
      raise exception 'FAIL: queue raised the wrong error: %', sqlerrm;
    end if;
  end;
  begin
    perform public.admin_content_report_count();
    raise exception 'FAIL: a student read the report count';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.admin_set_content_report_status(
      current_setting('app.cr_s1_report')::uuid, 'not_an_error');
    raise exception 'FAIL: a student resolved a report';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.admin_set_content_hold('question', 'x', true);
    raise exception 'FAIL: a student held an item';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.content_report_alert_claim(
      current_setting('app.cr_s1_report')::uuid);
    raise exception 'FAIL: a student called the alert claim';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

set app.test_uid = :f_uid;   -- an admin
do $$
declare
  v_q    text := current_setting('app.cr_q1', true);
  v_rep  uuid := current_setting('app.cr_s1_report')::uuid;
  r      jsonb;
  it     jsonb;
begin
  if public.admin_content_report_count() <> 12 then
    raise exception 'FAIL: expected 12 new reports, got %',
      public.admin_content_report_count();
  end if;
  r := public.admin_content_reports();
  if jsonb_array_length(r -> 'items') <> 12 or (r -> 'counts' ->> 'new')::int <> 12 then
    raise exception 'FAIL: queue size or counts wrong: %', r -> 'counts';
  end if;
  -- Newest first.
  if (r -> 'items' -> 0 ->> 'created_at')::timestamptz
     < (r -> 'items' -> 11 ->> 'created_at')::timestamptz then
    raise exception 'FAIL: the queue is not newest first';
  end if;
  select e into it from jsonb_array_elements(r -> 'items') e where (e ->> 'id')::uuid = v_rep;
  if (it ->> 'reporters')::int <> 2 or (it ->> 'open_reporters')::int <> 2
     or not (it ->> 'held')::boolean or (it ->> 'on_hold')::boolean
     or it ->> 'label' is null or it ->> 'priority' <> 'p0' then
    raise exception 'FAIL: queue item is wrong: %', it;
  end if;
  if it ? 'reporter' then
    raise exception 'FAIL: the queue exposes who reported';
  end if;
  if jsonb_array_length(public.admin_content_reports('fixed') -> 'items') <> 0 then
    raise exception 'FAIL: the fixed filter returned open reports';
  end if;
  begin
    perform public.admin_content_reports('closed');
    raise exception 'FAIL: accepted an unknown status filter';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;

  -- In review, then fixed for every open report on the item.
  r := public.admin_set_content_report_status(v_rep, 'in_review');
  if r ->> 'status' <> 'in_review' or r ->> 'resolved_at' is not null then
    raise exception 'FAIL: in_review is wrong: %', r;
  end if;
  -- A message to the student: no long dashes, at most 500 characters.
  begin
    perform public.admin_set_content_report_status(v_rep, 'fixed', null, true,
      'We fixed it — thanks.');
    raise exception 'FAIL: accepted a long dash in the message to the student';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.admin_set_content_report_status(v_rep, 'fixed', null, true,
      repeat('a', 501));
    raise exception 'FAIL: accepted a message to the student over 500';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  r := public.admin_set_content_report_status(v_rep, 'fixed',
         'Answer key corrected.', true, 'The answer key now says C.');
  if r ->> 'status' <> 'fixed' or r ->> 'resolved_at' is null
     or (r ->> 'updated')::int <> 2 then
    raise exception 'FAIL: fixing the item is wrong: %', r;
  end if;
  if exists (select 1 from public.content_holds() h
              where h.content_type = 'question' and h.content_id = v_q) then
    raise exception 'FAIL: a fixed item is still held';
  end if;
  if (select count(*) from public.admin_audit_list('content_report_status', 50)) <> 2 then
    raise exception 'FAIL: status changes were not audited';
  end if;

  -- Reopening clears who resolved it.
  r := public.admin_set_content_report_status(v_rep, 'new');
  if r ->> 'resolved_at' is not null then
    raise exception 'FAIL: reopening kept resolved_at: %', r;
  end if;
  perform public.admin_set_content_report_status(v_rep, 'not_an_error', 'Checked.');
  -- A duplicate close never carries a message to the student.
  perform public.admin_set_content_report_status(
    (select (e ->> 'id')::uuid from jsonb_array_elements(
       public.admin_content_reports('new') -> 'items') e
      where e ->> 'content_id' = 'term-9'),
    'duplicate', null, false, 'This should not be kept.');

  -- An admin hold, then release.
  r := public.admin_set_content_hold('pulse_story', 'story-1', true, 'Checking dates.');
  if not (r ->> 'held')::boolean then
    raise exception 'FAIL: an admin hold did not hold: %', r;
  end if;
  if not exists (select 1 from public.content_holds() h
                  where h.content_type = 'pulse_story' and h.content_id = 'story-1') then
    raise exception 'FAIL: content_holds misses the admin hold';
  end if;
  r := public.admin_set_content_hold('pulse_story', 'story-1', false);
  if (r ->> 'held')::boolean then
    raise exception 'FAIL: release left the item held: %', r;
  end if;
  if (select count(*) from public.admin_audit_list(null, 50) x
       where x.action in ('content_hold', 'content_release')) <> 2 then
    raise exception 'FAIL: hold and release were not audited';
  end if;
end $$;

-- What was stored: the message to the student went on both reports the
-- cascade fixed; the duplicate kept none; the internal note is separate.
reset role;
do $$
begin
  if (select count(*) from public.content_reports
       where content_id = current_setting('app.cr_q1')
         and content_type = 'question'
         and public_reply = 'The answer key now says C.') <> 1 then
    raise exception 'FAIL: the message to the student is not on the fixed report';
  end if;
  if exists (select 1 from public.content_reports
              where content_id = 'term-9' and public_reply is not null) then
    raise exception 'FAIL: a duplicate close kept a message to the student';
  end if;
end $$;

-- Release means "checked, it stays in": it clears the automatic hold, and
-- only fresh reports from 2 people after it can hold the item again.
reset role;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000c3', 'cr3@example.edu'),
  ('00000000-0000-0000-0000-0000000000c4', 'cr4@example.edu'),
  ('00000000-0000-0000-0000-0000000000c5', 'cr5@example.edu'),
  ('00000000-0000-0000-0000-0000000000c6', 'cr6@example.edu');
set role authenticated;
set app.test_uid = '00000000-0000-0000-0000-0000000000c3';
select public.submit_content_report('bill', '119-HR 9', 'outdated') \g /dev/null
set app.test_uid = '00000000-0000-0000-0000-0000000000c4';
do $$
begin
  perform public.submit_content_report('bill', '119-HR 9', 'wrong_fact');
  if not exists (select 1 from public.content_holds()
                  where content_type = 'bill' and content_id = '119-HR 9') then
    raise exception 'FAIL: two reports did not hold the bill';
  end if;
end $$;

set app.test_uid = :f_uid;
do $$
declare r jsonb;
begin
  r := public.admin_set_content_hold('bill', '119-HR 9', false);
  if (r ->> 'held')::boolean or r ->> 'released_at' is null then
    raise exception 'FAIL: release did not clear the automatic hold: %', r;
  end if;
  if exists (select 1 from public.content_holds()
              where content_type = 'bill' and content_id = '119-HR 9') then
    raise exception 'FAIL: content_holds still lists a released item';
  end if;
  -- The reports themselves stay open for triage.
  if not exists (
       select 1 from jsonb_array_elements(public.admin_content_reports('new') -> 'items') e
        where e ->> 'content_id' = '119-HR 9'
          and e ->> 'released_at' is not null
          and not (e ->> 'held')::boolean) then
    raise exception 'FAIL: the queue does not show the release';
  end if;
end $$;

-- One fresh report after the release is not enough.
set app.test_uid = '00000000-0000-0000-0000-0000000000c5';
do $$
begin
  perform public.submit_content_report('bill', '119-HR 9', 'outdated');
  if exists (select 1 from public.content_holds()
              where content_type = 'bill' and content_id = '119-HR 9') then
    raise exception 'FAIL: one fresh report re-held a released item';
  end if;
end $$;
-- Two fresh reports hold it again.
set app.test_uid = '00000000-0000-0000-0000-0000000000c6';
do $$
begin
  perform public.submit_content_report('bill', '119-HR 9', 'outdated');
  if not exists (select 1 from public.content_holds()
                  where content_type = 'bill' and content_id = '119-HR 9') then
    raise exception 'FAIL: two fresh reports did not hold a released item';
  end if;
end $$;

-- The reporter email: service role only, decided once, capped per person.
set app.test_uid = :s1_uid;
do $$
begin
  begin
    perform public.content_report_notify_claim(current_setting('app.cr_s1_report')::uuid);
    raise exception 'FAIL: a student called the notify claim';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
  begin
    perform public.content_report_notify_done(current_setting('app.cr_s1_report')::uuid, 'sent');
    raise exception 'FAIL: a student called notify_done';
  exception when others then if sqlerrm like 'FAIL:%' then raise; end if;
  end;
end $$;

reset role;
select set_config('app.cr_s2_report', (
  select id::text from public.content_reports
   where reporter = '00000000-0000-0000-0000-000000000002'
     and content_type = 'question' and content_id = current_setting('app.cr_q1')),
  false) \g /dev/null
select set_config('app.cr_term1', (select id::text from public.content_reports
                                    where content_id = 'term-1'), false) \g /dev/null
-- s1 already got 5 outcome emails today.
insert into public.content_reports
  (reporter, content_type, content_id, reason, status, notified_at, notify_result)
select '00000000-0000-0000-0000-000000000001', 'other', 'capped-' || g,
       'other', 'fixed', now(), 'sent'
  from generate_series(1, 5) g;
-- A report whose reporter deleted their account.
insert into public.content_reports (reporter, content_type, content_id, reason, status)
values (null, 'other', 'orphan', 'other', 'fixed');
select set_config('app.cr_orphan', (select id::text from public.content_reports
                                     where content_id = 'orphan'), false) \g /dev/null
set role service_role;
do $$
declare
  r jsonb;
  v_s2 uuid := current_setting('app.cr_s2_report')::uuid;
begin
  r := public.content_report_notify_claim(v_s2);
  if not (r ->> 'send')::boolean or r ->> 'email' <> 's2@example.edu'
     or r ->> 'status' <> 'fixed' or r ->> 'label' is null
     or r ->> 'public_reply' <> 'The answer key now says C.' then
    raise exception 'FAIL: the first notify claim is wrong: %', r;
  end if;
  if r ? 'resolution_note' or r::text like '%Answer key corrected%' then
    raise exception 'FAIL: the internal note would be emailed';
  end if;
  r := public.content_report_notify_claim(v_s2);
  if (r ->> 'send')::boolean or r ->> 'reason' <> 'already notified' then
    raise exception 'FAIL: a report could be emailed twice: %', r;
  end if;
  perform public.content_report_notify_done(v_s2, 'sent');

  -- Over the daily cap: skipped, and decided for good.
  r := public.content_report_notify_claim(current_setting('app.cr_s1_report')::uuid);
  if (r ->> 'send')::boolean or r ->> 'reason' <> 'daily cap' then
    raise exception 'FAIL: the daily cap did not hold: %', r;
  end if;
  r := public.content_report_notify_claim(current_setting('app.cr_s1_report')::uuid);
  if r ->> 'reason' <> 'already notified' then
    raise exception 'FAIL: a capped report was not marked: %', r;
  end if;

  r := public.content_report_notify_claim(current_setting('app.cr_term1')::uuid);
  if (r ->> 'send')::boolean or r ->> 'reason' <> 'not closed' then
    raise exception 'FAIL: an open report was claimed for email: %', r;
  end if;
  r := public.content_report_notify_claim(current_setting('app.cr_orphan')::uuid);
  if (r ->> 'send')::boolean or r ->> 'reason' <> 'no reporter' then
    raise exception 'FAIL: a report with no reporter was claimed: %', r;
  end if;
end $$;
reset role;
do $$
begin
  if (select notify_result from public.content_reports
       where id = current_setting('app.cr_s2_report')::uuid) <> 'sent'
     or (select notify_result from public.content_reports
          where id = current_setting('app.cr_s1_report')::uuid) <> 'skipped_cap' then
    raise exception 'FAIL: notify results were not recorded';
  end if;
  -- Reopening and closing again never re-arms the email.
  update public.content_reports set status = 'new'
   where id = current_setting('app.cr_s2_report')::uuid;
  update public.content_reports set status = 'fixed'
   where id = current_setting('app.cr_s2_report')::uuid;
  if (select notified_at from public.content_reports
       where id = current_setting('app.cr_s2_report')::uuid) is null then
    raise exception 'FAIL: reopening cleared notified_at';
  end if;
end $$;

-- The alert throttle: service role only, one per item per 10 minutes,
-- 30 an hour, and it addresses every admin device.
reset role;
insert into public.push_tokens (user_id, token)
values (:f_uid, 'admin-device-token-0000000000000000000000'),
       (:s1_uid, 'student-device-token-000000000000000000000');
set role service_role;
do $$
declare
  v_rep uuid := current_setting('app.cr_s1_report')::uuid;
  r jsonb;
begin
  r := public.content_report_alert_claim(v_rep);
  if not (r ->> 'send')::boolean or r ->> 'reason' <> 'wrong_answer'
     or r ->> 'content_type' <> 'question' then
    raise exception 'FAIL: first alert claim is wrong: %', r;
  end if;
  if r -> 'tokens' <> '["admin-device-token-0000000000000000000000"]'::jsonb then
    raise exception 'FAIL: alert must go to admin devices only: %', r -> 'tokens';
  end if;
  r := public.content_report_alert_claim(v_rep);
  if (r ->> 'send')::boolean or r ->> 'reason' <> 'item throttled' then
    raise exception 'FAIL: a second alert for the item inside 10 minutes: %', r;
  end if;
  r := public.content_report_alert_claim('00000000-0000-0000-0000-0000000000ff');
  if (r ->> 'send')::boolean then
    raise exception 'FAIL: claimed an alert for no report';
  end if;
end $$;
reset role;
insert into app.content_report_alerts (content_type, content_id)
select 'other', 'filler-' || g from generate_series(1, 30) g;
select set_config('app.cr_term1', (select id::text from public.content_reports
                                    where content_id = 'term-1'), false) \g /dev/null
set role service_role;
do $$
declare r jsonb;
begin
  r := public.content_report_alert_claim(current_setting('app.cr_term1')::uuid);
  if (r ->> 'send')::boolean or r ->> 'reason' <> 'hourly cap' then
    raise exception 'FAIL: the hourly cap did not hold: %', r;
  end if;
end $$;
reset role;
delete from app.content_report_alerts;
delete from public.push_tokens
 where token in ('admin-device-token-0000000000000000000000',
                 'student-device-token-000000000000000000000');

-- ── off switches ────────────────────────────────────────────────────────────
-- Everyone reads them, signed in or not; only an admin changes them; live
-- off refuses new live sessions and nothing else.
reset role;
set role anon;
do $$ begin
  if (select count(*) from public.app_switches where enabled) <> 2 then
    raise exception 'FAIL: both switches must start on and be readable';
  end if;
end $$;
reset role;
insert into app.admins (user_id) values (:f_uid) on conflict do nothing;
delete from app.admins where user_id = :s1_uid;
set role authenticated;
set app.test_uid = :s1_uid;
do $$ begin
  begin
    perform public.admin_set_switch('live', false);
    raise exception 'FAIL: a student turned live sessions off';
  exception when others then
    if sqlerrm <> 'admin only' then raise; end if;
  end;
  begin
    update public.app_switches set enabled = false;
    raise exception 'FAIL: a student wrote to app_switches';
  exception when insufficient_privilege then null;
  end;
end $$;
set app.test_uid = :f_uid;
do $$
declare v_cohort uuid; v_q uuid; v_n int;
begin
  select cohort_id into v_cohort from public.cohort_members
   where user_id = auth.uid() and role = 'faculty' limit 1;
  v_q := public.create_cohort_question(
    v_cohort, 1::smallint, 'Switch question: which branch makes laws?',
    '[{"key":"a","text":"Legislative"},{"key":"b","text":"Executive"}]'::jsonb, 'a');
  select count(*) into v_n from public.live_sessions;

  perform public.admin_set_switch('live', false);
  begin
    perform public.create_live_session(v_cohort, 'While off', jsonb_build_array(v_q::text), 10);
    raise exception 'FAIL: a live session started while live was off';
  exception when others then
    if sqlerrm <> 'live sessions are paused' then raise; end if;
  end;
  if (select enabled from public.app_switches where key = 'duel') is not true then
    raise exception 'FAIL: turning live off also turned duel off';
  end if;

  perform public.admin_set_switch('live', true);
  perform public.create_live_session(v_cohort, 'Back on', jsonb_build_array(v_q::text), 10);
  if (select count(*) from public.live_sessions) <> v_n + 1 then
    raise exception 'FAIL: live did not come back on';
  end if;
end $$;
reset role;
do $$ begin
  if (select array_agg(action order by id) from app.admin_audit
       where details ->> 'switch' = 'live')
     is distinct from array['switch_turned_off', 'switch_turned_on'] then
    raise exception 'FAIL: switch changes must be in the audit log';
  end if;
end $$;

reset role;
select 'SMOKE TEST PASSED' as result;
