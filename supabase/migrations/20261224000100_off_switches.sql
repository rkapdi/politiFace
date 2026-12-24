-- Off switches: an admin turns live sessions or Duel off for everyone, in
-- seconds, when something is wrong with it. No app update needed.
--
--   live  The server refuses new live sessions, so this also works for
--         phones on older versions. A session already running is left alone.
--   duel  Lives only in the app: versions that know about switches hide it.
--
-- Everything is on by default, and the app treats "could not ask" as on.

create table public.app_switches (
  key        text primary key check (key in ('live', 'duel')),
  enabled    boolean not null default true,
  updated_at timestamptz not null default now()
);
insert into public.app_switches (key) values ('live'), ('duel');

-- Anyone may read them (the app asks before sign-in). Nobody writes except
-- through admin_set_switch.
alter table public.app_switches enable row level security;
create policy app_switches_read on public.app_switches
  for select to anon, authenticated using (true);
revoke all on public.app_switches from public, anon, authenticated;
grant select on public.app_switches to anon, authenticated;

create function public.admin_set_switch(p_key text, p_on boolean) returns jsonb
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if not app.is_admin(auth.uid()) then raise exception 'admin only'; end if;
  if p_on is null then raise exception 'on or off is required'; end if;
  update public.app_switches set enabled = p_on, updated_at = now()
   where key = p_key;
  if not found then raise exception 'no such switch'; end if;
  perform app.audit(case when p_on then 'switch_turned_on' else 'switch_turned_off' end,
                    null, null, null, jsonb_build_object('switch', p_key));
  return jsonb_build_object('key', p_key, 'enabled', p_on);
end;
$$;
revoke all on function public.admin_set_switch(text, boolean) from public, anon;
grant execute on function public.admin_set_switch(text, boolean) to authenticated;

create function app.live_switch_guard() returns trigger
language plpgsql security definer set search_path = public, app, pg_temp as $$
begin
  if exists (select 1 from public.app_switches where key = 'live' and not enabled) then
    raise exception 'live sessions are paused';
  end if;
  return new;
end;
$$;
create trigger live_switch_guard before insert on public.live_sessions
  for each row execute function app.live_switch_guard();
