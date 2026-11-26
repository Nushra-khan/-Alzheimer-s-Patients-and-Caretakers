begin;

-- Warn caregivers when the patient's phone battery drops to 15% or lower,
-- so they can act before location sharing stops.

do $$
declare
  constraint_name text;
begin
  select con.conname into constraint_name
  from pg_constraint con
  where con.conrelid = 'public.alerts'::regclass
    and con.contype = 'c'
    and pg_get_constraintdef(con.oid) like '%safe_zone_exit%';
  if constraint_name is not null then
    execute format('alter table public.alerts drop constraint %I', constraint_name);
  end if;
end;
$$;

alter table public.alerts
  add constraint alerts_type_check check (
    type in ('sos', 'overdue_dose', 'safe_zone_exit', 'device_unavailable', 'low_battery')
  );

create or replace function private.raise_low_battery_alert()
returns trigger
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
declare
  target_patient public.patients;
  new_alert_id uuid;
begin
  if new.battery_level is null
      or new.battery_level > 15
      or (old.battery_level is not null and old.battery_level <= 15) then
    return new;
  end if;

  select * into target_patient
  from public.patients
  where profile_id = new.profile_id;

  if target_patient.id is null or not target_patient.location_sharing_enabled then
    return new;
  end if;

  insert into public.alerts (
    patient_id, type, severity, status, title, message,
    rule_version, dedupe_key, occurred_at
  ) values (
    target_patient.id,
    'low_battery',
    'warning',
    'created',
    'Patient''s phone battery is low',
    'Battery is at ' || new.battery_level || '%. Location sharing will stop '
      || 'if the phone switches off. Please remind them to charge it.',
    'low-battery-v1',
    -- At most one alert per phone per hour.
    'low_battery:' || new.id::text || ':' || to_char(now(), 'YYYY-MM-DD-HH24'),
    now()
  )
  on conflict (dedupe_key) do nothing
  returning id into new_alert_id;

  if new_alert_id is not null then
    perform private.queue_alert_notifications(
      new_alert_id, target_patient.id, 'low_battery:' || new_alert_id::text
    );
  end if;
  return new;
end;
$$;

revoke all on function private.raise_low_battery_alert() from public;

drop trigger if exists devices_low_battery_alert on public.devices;
create trigger devices_low_battery_alert
after update of battery_level on public.devices
for each row execute function private.raise_low_battery_alert();

commit;
