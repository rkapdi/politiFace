-- Poll Washington every 5 minutes instead of every 15.
--
-- The poller now also watches for things that happen to people (a nominee
-- confirmed or withdrawn, a House vote on an impeachment resolution), and
-- those are worth hearing about sooner. The feed function's caches moved
-- to 5 minutes with it, so each poll sees data at most one interval old.
-- Upstream cost stays small: roughly 12 polls an hour, each a handful of
-- requests, against congress.gov's limit of 5,000 an hour.
--
-- Same job name, same secret handling and same safety rules as
-- 20260726000100_push_washington_cron.sql: with pg_cron, pg_net or the
-- Vault secret missing this logs a NOTICE and changes nothing.

do $$
declare
  v_secret_exists boolean := false;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron') then
    raise notice 'push-washington cron: pg_cron not installed; skipping';
    return;
  end if;
  if not exists (select 1 from pg_extension where extname = 'pg_net') then
    raise notice 'push-washington cron: pg_net not installed; skipping';
    return;
  end if;
  begin
    select exists (select 1 from vault.secrets where name = 'cron_secret')
      into v_secret_exists;
  exception when others then
    v_secret_exists := false;
  end;
  if not v_secret_exists then
    raise notice
      'push-washington cron: vault secret "cron_secret" not found; '
      'leaving existing schedule untouched';
    return;
  end if;

  if exists (select 1 from cron.job where jobname = 'push-washington-poll') then
    perform cron.unschedule('push-washington-poll');
  end if;

  perform cron.schedule(
    'push-washington-poll',
    '*/5 * * * *',
    $job$
    select net.http_post(
      url := 'https://sbjpiajjlufrhigmovnk.supabase.co/functions/v1/push-washington',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'X-Cron-Secret',
        (select decrypted_secret from vault.decrypted_secrets
          where name = 'cron_secret')
      ),
      body := '{}'::jsonb
    );
    $job$
  );
end $$;
