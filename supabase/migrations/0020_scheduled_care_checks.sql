begin;

-- Server-side checks that used to run only when someone opened the app.
-- Every 5 minutes this creates today's doses, marks missed doses overdue
-- (raising one alert each) and raises "phone offline" alerts, for every
-- patient, so caregivers are warned even if nobody has the app open.

create or replace function private.run_care_checks()
returns void
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
begin
  -- 1. Today's doses for active daily schedules, in each schedule's timezone.
  insert into public.dose_instances (schedule_id, patient_id, scheduled_for)
  select
    ms.id,
    m.patient_id,
    ((now() at time zone ms.timezone)::date + ms.local_time)
      at time zone ms.timezone
  from public.medication_schedules ms
  join public.medications m on m.id = ms.medication_id
  where m.active = true
    and ms.active = true
    and ms.starts_on <= (now() at time zone ms.timezone)::date
    and (ms.ends_on is null
      or ms.ends_on >= (now() at time zone ms.timezone)::date)
    and coalesce(ms.recurrence ->> 'frequency', 'daily') = 'daily'
    and not exists (
      select 1
      from public.dose_instances existing
      where existing.schedule_id = ms.id
        and (existing.scheduled_for at time zone ms.timezone)::date
          = (now() at time zone ms.timezone)::date
    )
  on conflict (schedule_id, scheduled_for) do nothing;

  -- 2. Missed doses become overdue, with one caregiver alert per dose.
  with newly_overdue as (
    update public.dose_instances di
    set status = 'overdue'
    from public.medication_schedules ms
    where di.schedule_id = ms.id
      and di.status = 'scheduled'
      and ms.active = true
      and di.scheduled_for + ms.grace_period < now()
    returning di.id, di.patient_id, di.scheduled_for, ms.medication_id
  )
  insert into public.alerts (
    patient_id, type, severity, status, title, message,
    source_id, rule_version, dedupe_key, occurred_at
  )
  select
    overdue.patient_id,
    'overdue_dose',
    'warning',
    'created',
    'Overdue dose: ' || m.name,
    m.name || ' (' || m.dosage || ') has not been reported taken.',
    overdue.id,
    'overdue-dose-v1',
    'overdue_dose:' || overdue.id::text,
    now()
  from newly_overdue overdue
  join public.medications m on m.id = overdue.medication_id
  where overdue.scheduled_for > now() - interval '24 hours'
  on conflict (dedupe_key) do nothing;

  -- 3. Sharing is on but the patient's phone has been silent for 20 minutes.
  --    Same dedupe key as get_location_status, so it is raised only once.
  insert into public.alerts (
    patient_id, type, severity, status, title, message,
    rule_version, dedupe_key, occurred_at
  )
  select
    p.id,
    'device_unavailable',
    'warning',
    'created',
    'Patient''s phone is offline',
    'No location update for over 20 minutes. The phone may be off, '
      || 'out of battery, or without internet.',
    'device-offline-v1',
    'device_unavailable:' || p.id::text || ':'
      || extract(epoch from d.last_seen_at)::bigint::text,
    d.last_seen_at + interval '20 minutes'
  from public.patients p
  join lateral (
    select last_seen_at
    from public.devices
    where profile_id = p.profile_id and active = true
    order by last_seen_at desc nulls last
    limit 1
  ) d on true
  where p.location_sharing_enabled
    and d.last_seen_at is not null
    and d.last_seen_at < now() - interval '20 minutes'
    -- Do not keep alerting about phones that have been off for days.
    and d.last_seen_at > now() - interval '24 hours'
  on conflict (dedupe_key) do nothing;

  -- 4. Queue notifications for any alert created above.
  insert into public.notification_outbox (
    alert_id, recipient_profile_id, idempotency_key
  )
  select a.id, c.profile_id, 'alert:' || a.id::text || ':' || c.profile_id::text
  from public.alerts a
  join public.care_relationships cr
    on cr.patient_id = a.patient_id and cr.status = 'active'
  join public.caregivers c on c.id = cr.caregiver_id
  where a.status = 'created'
    and a.type in ('overdue_dose', 'device_unavailable')
  on conflict (idempotency_key) do nothing;

  update public.alerts a
  set status = 'queued'
  where a.status = 'created'
    and a.type in ('overdue_dose', 'device_unavailable')
    and exists (select 1 from public.notification_outbox o where o.alert_id = a.id);
end;
$$;

revoke all on function private.run_care_checks() from public;

-- Schedule it with pg_cron when the extension is available. If it is not,
-- the app still runs the same checks whenever someone opens it.
do $$
begin
  begin
    create extension if not exists pg_cron with schema pg_catalog;
  exception when others then
    raise notice 'pg_cron is not available: %', sqlerrm;
    return;
  end;

  if exists (select 1 from cron.job where jobname = 'memora-care-checks') then
    perform cron.unschedule('memora-care-checks');
  end if;
  perform cron.schedule(
    'memora-care-checks',
    '*/5 * * * *',
    'select private.run_care_checks()'
  );
end;
$$;

commit;
