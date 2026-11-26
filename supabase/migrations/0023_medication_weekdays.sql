begin;

-- Medicines can run on chosen weekdays (for example Mon, Wed, Fri) and
-- stop on an end date. Recurrence is stored as
--   {"frequency": "daily"} or {"frequency": "weekly", "days": [1, 3, 5]}
-- with ISO weekdays (1 = Monday ... 7 = Sunday).

create or replace function private.schedule_runs_on(recurrence jsonb, day date)
returns boolean
language sql
immutable
as $$
  select case coalesce(recurrence ->> 'frequency', 'daily')
    when 'daily' then true
    when 'weekly' then extract(isodow from day)::int in (
      select value::int from jsonb_array_elements_text(recurrence -> 'days')
    )
    else false
  end;
$$;

-- Dose creation (in the app and on the server) now follows the weekdays.
create or replace function public.ensure_dose_instances(
  target_patient_id uuid,
  target_local_date date
)
returns void
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
begin
  if auth.uid() is null or not private.can_access_patient(target_patient_id) then
    raise exception 'patient access required' using errcode = '42501';
  end if;

  if target_local_date is null then
    raise exception 'local date is required' using errcode = '22023';
  end if;

  insert into public.dose_instances (schedule_id, patient_id, scheduled_for)
  select
    ms.id,
    m.patient_id,
    (target_local_date + ms.local_time) at time zone ms.timezone
  from public.medication_schedules ms
  join public.medications m on m.id = ms.medication_id
  where m.patient_id = target_patient_id
    and m.active = true
    and ms.active = true
    and ms.starts_on <= target_local_date
    and (ms.ends_on is null or ms.ends_on >= target_local_date)
    and private.schedule_runs_on(ms.recurrence, target_local_date)
    and not exists (
      select 1
      from public.dose_instances existing
      where existing.schedule_id = ms.id
        and (existing.scheduled_for at time zone ms.timezone)::date
          = target_local_date
    )
  on conflict (schedule_id, scheduled_for) do nothing;

  with newly_overdue as (
    update public.dose_instances di
    set status = 'overdue'
    from public.medication_schedules ms
    where di.schedule_id = ms.id
      and di.patient_id = target_patient_id
      and di.status = 'scheduled'
      and ms.active = true
      and di.scheduled_for + ms.grace_period < now()
    returning di.id, di.scheduled_for, ms.medication_id
  )
  insert into public.alerts (
    patient_id, type, severity, status, title, message,
    source_id, rule_version, dedupe_key, occurred_at
  )
  select
    target_patient_id,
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
  -- Do not flood caregivers with alerts for doses missed long ago.
  where overdue.scheduled_for > now() - interval '24 hours'
  on conflict (dedupe_key) do nothing;
end;
$$;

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
    and private.schedule_runs_on(
      ms.recurrence,
      (now() at time zone ms.timezone)::date
    )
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

-- Lets a caregiver choose the weekdays and an optional end date. Pending
-- future doses on days that are no longer scheduled are removed.
create or replace function public.update_medication_days(
  target_patient_id uuid,
  target_medication_id uuid,
  weekdays integer[],
  end_date date
)
returns void
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
declare
  target_schedule public.medication_schedules;
  local_today date;
  new_recurrence jsonb;
begin
  if auth.uid() is null or not private.is_active_caregiver(target_patient_id) then
    raise exception 'caregiver access required' using errcode = '42501';
  end if;

  if weekdays is not null and (
    cardinality(weekdays) = 0
    or exists (select 1 from unnest(weekdays) d where d not between 1 and 7)
  ) then
    raise exception 'choose at least one day of the week' using errcode = '22023';
  end if;

  select ms.* into target_schedule
  from public.medication_schedules ms
  join public.medications m on m.id = ms.medication_id
  where m.id = target_medication_id
    and m.patient_id = target_patient_id
    and m.active = true
    and ms.active = true
  order by ms.created_at desc
  limit 1
  for update of ms;

  if target_schedule.id is null then
    raise exception 'active medication not found' using errcode = 'P0002';
  end if;

  local_today := (now() at time zone target_schedule.timezone)::date;
  if end_date is not null
      and end_date < greatest(local_today, target_schedule.starts_on) then
    raise exception 'the end date cannot be before the first dose'
      using errcode = '22023';
  end if;

  new_recurrence := case
    when weekdays is null
      or (select count(distinct d) from unnest(weekdays) d) = 7
      then jsonb_build_object('frequency', 'daily')
    else jsonb_build_object(
      'frequency', 'weekly',
      'days', (select to_jsonb(array_agg(distinct d order by d)) from unnest(weekdays) d)
    )
  end;

  update public.medication_schedules
  set recurrence = new_recurrence,
      ends_on = end_date
  where id = target_schedule.id;

  delete from public.dose_instances di
  where di.schedule_id = target_schedule.id
    and di.status = 'scheduled'
    and (di.scheduled_for at time zone target_schedule.timezone)::date >= local_today
    and not exists (
      select 1 from public.dose_events e where e.dose_instance_id = di.id
    )
    and not (
      private.schedule_runs_on(
        new_recurrence,
        (di.scheduled_for at time zone target_schedule.timezone)::date
      )
      and (end_date is null
        or (di.scheduled_for at time zone target_schedule.timezone)::date <= end_date)
    );

  insert into public.audit_events (
    actor_profile_id, action, resource_type, resource_id, metadata
  ) values (
    auth.uid(),
    'medication_days_updated',
    'medication',
    target_medication_id,
    jsonb_build_object('recurrence', new_recurrence, 'ends_on', end_date)
  );
end;
$$;

revoke all on function public.update_medication_days(uuid, uuid, integer[], date) from public;
grant execute on function public.update_medication_days(uuid, uuid, integer[], date) to authenticated;

commit;
