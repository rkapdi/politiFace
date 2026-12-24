-- Included by smoke.sql. Students use a personal email. All fixtures roll back.
begin;
reset role;
set app.test_jwt='{}';
insert into auth.users(id,email) values
  (md5('pe-old')::uuid,'old@mail.college.example'),
  (md5('pe-member')::uuid,'member@college.example'),
  (md5('pe-prof')::uuid,'prof@college.example'),
  (md5('pe-personal')::uuid,'student@notcollege.example');
insert into public.profiles(id,handle)
  select md5('pe-'||n)::uuid,'pe_'||n from unnest(array['old','member','prof','personal']) n;
insert into app.verified_faculty(user_id) values (md5('pe-prof')::uuid);
select set_config('app.pe_class',id::text,true), set_config('app.pe_code',join_code,true)
  from public.cohorts where name='Civics Section A' \g /dev/null
insert into public.live_sessions(cohort_id,created_by,title,question_ids,status,current_index,join_code)
  select id,created_by,'Personal email',(select jsonb_build_array(q.id) from public.questions q limit 1),'lobby',0,'PEMAIL'
    from public.cohorts where id=current_setting('app.pe_class')::uuid;
insert into public.faculty_invites(code,minted_by,recipient_email,expires_at,revoked_at,uses)
  select v.code,c.created_by,v.email,now()+v.ttl,v.revoked,v.uses
    from public.cohorts c, (values
      ('PEOPEN',null,interval '1 day',null::timestamptz,0),
      ('PENAMED','named@college.example',interval '1 day',null,0),
      ('PEUSED',null,interval '1 day',null,1),
      ('PELATE',null,interval '-1 day',null,0),
      ('PEGONE',null,interval '1 day',now(),0)) v(code,email,ttl,revoked,uses)
   where c.id=current_setting('app.pe_class')::uuid;

-- With no domains listed, nothing changes.
do $$ begin
  if app.is_student_email_blocked('a@college.example') then
    raise exception 'FAIL: the rule must do nothing until a domain is listed'; end if;
end $$;
-- Enrolled before the domain was listed.
insert into public.cohort_members(cohort_id,user_id,role,roster_name)
  values(current_setting('app.pe_class')::uuid,md5('pe-member')::uuid,'student','Early Member');
insert into app.student_email_blocks(domain) values('college.example');

-- 1. Sign-up, called the way Supabase Auth calls it.
set role supabase_auth_admin;
do $$
declare
  r record;
  got jsonb;
begin
  for r in select * from (values
    ('new@college.example',          null,     true),
    (' New@COLLEGE.example ',        null,     true),
    ('new@mail.college.example',     null,     true),
    ('new@notcollege.example',       null,     false),
    ('new@college.example.com',      null,     false),
    ('college.example@personal.com', null,     false),
    ('',                             null,     false),
    (null,                           null,     false),
    ('new@college.example',          'peopen', false),
    ('named@college.example',        null,     false),
    ('new@college.example',          'PEUSED', true),
    ('new@college.example',          'PELATE', true),
    ('new@college.example',          'PEGONE', true),
    ('new@college.example',          'NOSUCH', true)
  ) v(email,invite,refused) loop
    got := public.hook_before_user_created(jsonb_build_object('user',
      jsonb_build_object('email',r.email,'user_metadata',
        jsonb_strip_nulls(jsonb_build_object('faculty_invite',r.invite)))));
    if (got ? 'error') is distinct from r.refused then
      raise exception 'FAIL: sign-up % with invite % gave %',r.email,r.invite,got; end if;
    if r.refused and (got #>> '{error,message}' <> 'use a personal email, not your college one'
                      or (got #>> '{error,http_code}')::int <> 403) then
      raise exception 'FAIL: refusal shape %',got; end if;
  end loop;
end $$;

-- 2. Joining a class or a live session.
set role authenticated;
do $$
declare
  code text:=current_setting('app.pe_code');
  c uuid:=current_setting('app.pe_class')::uuid;
begin
  if has_function_privilege('authenticated','public.hook_before_user_created(jsonb)','execute')
     or has_function_privilege('anon','public.hook_before_user_created(jsonb)','execute') then
    raise exception 'FAIL: clients can call the sign-up hook'; end if;
  begin
    perform * from app.student_email_blocks;
    raise exception 'FAIL: clients can read the domain list';
  exception when insufficient_privilege then null; end;

  perform set_config('app.test_uid',md5('pe-old')::uuid::text,true);
  begin
    perform public.join_cohort(code,'Old Account');
    raise exception 'FAIL: class join';
  exception when others then if sqlerrm<>'use a personal email, not your college one' then raise; end if; end;
  begin
    perform public.join_live_session_as_student('PEMAIL','Old Account');
    raise exception 'FAIL: live join';
  exception when others then if sqlerrm<>'use a personal email, not your college one' then raise; end if; end;
  if public.can_use_email('x@college.example') or not public.can_use_email('x@personal.com') then
    raise exception 'FAIL: student email change'; end if;

  perform set_config('app.test_uid',md5('pe-member')::uuid::text,true);
  if public.join_cohort(code,'Early Member')<>c then raise exception 'FAIL: member lost the class'; end if;
  perform public.join_live_session_as_student('PEMAIL');

  perform set_config('app.test_uid',md5('pe-personal')::uuid::text,true);
  if public.join_cohort(code,'Personal Email')<>c then raise exception 'FAIL: personal email refused'; end if;

  perform set_config('app.test_uid',md5('pe-prof')::uuid::text,true);
  if not public.can_use_email('x@college.example') then raise exception 'FAIL: instructor email change'; end if;
  if public.join_cohort(code,'Visiting Prof')<>c then raise exception 'FAIL: instructor refused'; end if;
end $$;

-- 3. The problem log keeps no refused address, from any app version.
reset role;
-- Earlier tests fill the log's flood limit for this minute.
delete from app.ops_events;
set role anon;
select set_config('app.test_uid','',true) \g /dev/null
do $$ begin
  perform public.log_ops_event('signin_send_failed','ios','403',null,'1.4.0 (42)','New@college.example');
  perform public.log_ops_event('signin_send_failed','web','500',null,null,'prof@college.example');
  perform public.log_ops_event('signin_send_failed','web','500',null,null,'pe@personal.com');
end $$;
reset role;
do $$ begin
  if exists(select from app.ops_events where email='new@college.example') then
    raise exception 'FAIL: refused address kept in the problem log'; end if;
  if (select count(*) from app.ops_events where email in('prof@college.example','pe@personal.com'))<>2 then
    raise exception 'FAIL: other sign-in failures must still be logged'; end if;
end $$;
rollback;
