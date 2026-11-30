begin;

-- Push notifications for caregivers.
--
-- Phones save their Firebase Cloud Messaging token with register_push_token.
-- The send-notifications Edge Function claims due rows from
-- notification_outbox, sends them through FCM and records each attempt.
-- A trigger wakes the function as soon as an alert is queued, and pg_cron
-- runs it every minute for retries and anything the trigger missed.

-- A token belongs to one phone, so it can only be active on one account.
create unique index if not exists devices_push_token_key
  on public.devices (push_token)
  where push_token is not null;

-- Called by the app after sign-in and whenever Firebase rotates the token.
create or replace function public.register_push_token(
  target_token text,
  target_platform text default 'android'
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  me uuid := auth.uid();
  token text := nullif(trim(target_token), '');
  device_id uuid;
begin
  if me is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;
  if token is null or length(token) > 4096 then
    raise exception 'invalid push token' using errcode = '22023';
  end if;
  if target_platform not in ('android', 'ios') then
    raise exception 'invalid platform' using errcode = '22023';
  end if;

  -- The phone was signed in to another account before: stop notifying it.
  update public.devices
  set push_token = null, push_token_updated_at = now(), updated_at = now()
  where push_token = token and profile_id <> me;

  select id into device_id
  from public.devices
  where profile_id = me and push_token = token;

  if device_id is null then
    -- Reuse this account's device row that has no token yet (a patient's
    -- phone already has one for "last seen" and battery).
    select id into device_id
    from public.devices
    where profile_id = me and active = true and push_token is null
    order by last_seen_at desc nulls last
    limit 1;
  end if;

  if device_id is null then
    insert into public.devices (
      profile_id, platform, push_token, push_token_updated_at, last_seen_at
    ) values (me, target_platform, token, now(), now());
  else
    update public.devices
    set push_token = token,
        push_token_updated_at = now(),
        platform = target_platform,
        active = true,
        updated_at = now()
    where id = device_id;
  end if;
end;
$$;

-- Called by the app before signing out, so the next person to use the phone
-- does not get this account's alerts.
create or replace function public.unregister_push_token(target_token text)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;
  update public.devices
  set push_token = null, push_token_updated_at = now(), updated_at = now()
  where profile_id = auth.uid() and push_token = nullif(trim(target_token), '');
end;
$$;

revoke all on function public.register_push_token(text, text) from public, anon;
revoke all on function public.unregister_push_token(text) from public, anon;
grant execute on function public.register_push_token(text, text) to authenticated;
grant execute on function public.unregister_push_token(text) to authenticated;

-- Claims up to batch_size due notifications for the sender. Rows are locked
-- with SKIP LOCKED so two senders running at once never send the same row.
-- Rows stuck in 'processing' for 5 minutes (a crashed run) are retried.
create or replace function public.push_claim_batch(batch_size integer default 50)
returns table (
  outbox_id uuid,
  alert_id uuid,
  attempt_count integer,
  alert_type text,
  severity text,
  title text,
  message text,
  patient_name text,
  tokens text[]
)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
#variable_conflict use_column
begin
  -- Alerts that were already handled, or are too old to be useful, are not
  -- sent. Old rows matter when push is first switched on.
  with stale as (
    select o.id
    from public.notification_outbox o
    join public.alerts a on a.id = o.alert_id
    where o.status in ('pending', 'retry')
      and (
        a.status in ('acknowledged', 'action_taken', 'resolved', 'cancelled', 'expired')
        or o.created_at < now() - interval '1 hour'
      )
    for update of o skip locked
  ), closed as (
    update public.notification_outbox o
    set status = 'failed', updated_at = now()
    from stale
    where o.id = stale.id
    returning o.id
  )
  insert into public.notification_attempts (outbox_id, outcome, error_code)
  select id, 'skipped', 'alert_closed_or_stale' from closed;

  return query
  with due as (
    select o.id
    from public.notification_outbox o
    where (o.status in ('pending', 'retry') and o.next_attempt_at <= now())
       or (o.status = 'processing' and o.updated_at < now() - interval '5 minutes')
    order by o.next_attempt_at
    limit greatest(1, least(batch_size, 200))
    for update skip locked
  ), claimed as (
    update public.notification_outbox o
    set status = 'processing',
        attempt_count = o.attempt_count + 1,
        updated_at = now()
    from due
    where o.id = due.id
    returning o.id, o.alert_id, o.recipient_profile_id, o.attempt_count
  )
  select
    c.id,
    c.alert_id,
    c.attempt_count,
    a.type,
    a.severity,
    a.title,
    a.message,
    coalesce(pp.display_name, 'Your patient'),
    coalesce(
      (select array_agg(d.push_token)
       from public.devices d
       where d.profile_id = c.recipient_profile_id
         and d.active = true
         and d.push_token is not null),
      '{}'::text[]
    )
  from claimed c
  join public.alerts a on a.id = c.alert_id
  join public.patients p on p.id = a.patient_id
  left join public.profiles pp on pp.id = p.profile_id;
end;
$$;

-- Records the result of one send. A retryable failure waits longer each
-- time (30 s, 2 min, 5 min, 15 min) and gives up after 5 attempts.
create or replace function public.push_record_result(
  target_outbox_id uuid,
  target_outcome text,
  target_provider_message_id text default null,
  target_error_code text default null,
  target_retryable boolean default false,
  target_invalid_tokens text[] default '{}'
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  row_alert_id uuid;
  attempts integer;
  new_status text;
begin
  select o.alert_id, o.attempt_count into row_alert_id, attempts
  from public.notification_outbox o
  where o.id = target_outbox_id
  for update;

  if row_alert_id is null then
    return;
  end if;

  insert into public.notification_attempts (
    outbox_id, provider_message_id, outcome, error_code
  ) values (
    target_outbox_id, target_provider_message_id, target_outcome,
    left(target_error_code, 200)
  );

  -- Tokens FCM no longer knows: the app was removed or its data cleared.
  if coalesce(array_length(target_invalid_tokens, 1), 0) > 0 then
    update public.devices
    set push_token = null, push_token_updated_at = now(), updated_at = now()
    where push_token = any(target_invalid_tokens);
  end if;

  new_status := case
    when target_outcome = 'sent' then 'sent'
    when target_retryable and attempts < 5 then 'retry'
    else 'failed'
  end;

  update public.notification_outbox
  set status = new_status,
      next_attempt_at = case when new_status = 'retry' then
        now() + case attempts
          when 1 then interval '30 seconds'
          when 2 then interval '2 minutes'
          when 3 then interval '5 minutes'
          else interval '15 minutes'
        end
        else next_attempt_at end,
      updated_at = now()
  where id = target_outbox_id;

  if new_status = 'sent' then
    update public.alerts
    set status = 'delivered', updated_at = now()
    where id = row_alert_id and status in ('created', 'queued', 'delivery_failed');
  elsif new_status = 'failed' and not exists (
    select 1 from public.notification_outbox
    where alert_id = row_alert_id and status <> 'failed'
  ) then
    update public.alerts
    set status = 'delivery_failed', updated_at = now()
    where id = row_alert_id and status in ('created', 'queued');
  end if;
end;
$$;

revoke all on function public.push_claim_batch(integer) from public, anon, authenticated;
revoke all on function public.push_record_result(uuid, text, text, text, boolean, text[])
  from public, anon, authenticated;
grant execute on function public.push_claim_batch(integer) to service_role;
grant execute on function public.push_record_result(uuid, text, text, text, boolean, text[])
  to service_role;

-- Wakes the Edge Function. Reads its address and shared secret from Vault
-- (see README "Push notifications"). Does nothing until they are set, and
-- never makes the alert itself fail.
create or replace function private.kick_push_dispatch()
returns void
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
declare
  project_url text;
  dispatch_secret text;
begin
  begin
    select decrypted_secret into project_url
    from vault.decrypted_secrets where name = 'memora_project_url';
    select decrypted_secret into dispatch_secret
    from vault.decrypted_secrets where name = 'memora_push_dispatch_secret';

    if project_url is null or dispatch_secret is null then
      return;
    end if;

    perform net.http_post(
      url := rtrim(project_url, '/') || '/functions/v1/send-notifications',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'x-memora-dispatch-secret', dispatch_secret
      ),
      body := '{}'::jsonb,
      timeout_milliseconds := 5000
    );
  exception when others then
    raise warning 'push dispatch not started: %', sqlerrm;
  end;
end;
$$;

revoke all on function private.kick_push_dispatch() from public;

create or replace function private.notification_outbox_kick()
returns trigger
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
begin
  perform private.kick_push_dispatch();
  return null;
end;
$$;

revoke all on function private.notification_outbox_kick() from public;

drop trigger if exists notification_outbox_push_kick on public.notification_outbox;
create trigger notification_outbox_push_kick
after insert on public.notification_outbox
for each statement
execute function private.notification_outbox_kick();

-- pg_net makes the HTTP call; pg_cron retries every minute.
do $$
begin
  begin
    create extension if not exists pg_net with schema extensions;
  exception when others then
    raise notice 'pg_net is not available: %', sqlerrm;
  end;

  begin
    create extension if not exists pg_cron with schema pg_catalog;
  exception when others then
    raise notice 'pg_cron is not available: %', sqlerrm;
    return;
  end;

  if exists (select 1 from cron.job where jobname = 'memora-push-dispatch') then
    perform cron.unschedule('memora-push-dispatch');
  end if;
  perform cron.schedule(
    'memora-push-dispatch',
    '* * * * *',
    $cron$
      select private.kick_push_dispatch()
      where exists (
        select 1 from public.notification_outbox
        where (status in ('pending', 'retry') and next_attempt_at <= now())
           or (status = 'processing' and updated_at < now() - interval '5 minutes')
      )
    $cron$
  );
end;
$$;

commit;
