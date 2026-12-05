begin;

-- Locations recorded while the patient's phone was offline can be added to
-- the trail later. They only show where the patient was. They never change
-- "last seen", battery or safe-zone status, and never create alerts.

-- When sharing was last turned on. Without this, a phone that was offline
-- could later send locations recorded while sharing was turned off from
-- another phone. Earlier times are not known, so start from now.
alter table public.patients
  add column if not exists location_sharing_since timestamptz;

update public.patients
set location_sharing_since = now()
where location_sharing_enabled and location_sharing_since is null;

create or replace function private.set_location_sharing_since()
returns trigger
language plpgsql
security definer
set search_path = public, private, pg_temp
as $$
begin
  if not new.location_sharing_enabled then
    new.location_sharing_since := null;
  elsif tg_op = 'INSERT' or not old.location_sharing_enabled then
    new.location_sharing_since := now();
  else
    new.location_sharing_since := old.location_sharing_since;
  end if;
  return new;
end;
$$;

revoke all on function private.set_location_sharing_since() from public;

drop trigger if exists patients_location_sharing_since on public.patients;
create trigger patients_location_sharing_since
before insert or update on public.patients
for each row execute function private.set_location_sharing_since();

-- Called by the patient's phone with up to 100 saved locations. Returns false
-- when sharing is off, so the phone deletes them. Locations that are not
-- valid, are older than 12 hours, are in the future, or are from before
-- sharing was turned on are skipped, so they cannot block the others.
create or replace function public.record_past_locations(target_locations jsonb)
returns boolean
language plpgsql
security definer
set search_path = public, private, extensions, pg_temp
as $$
declare
  actor_patient public.patients;
  actor_device_id uuid;
  item jsonb;
  latitude double precision;
  longitude double precision;
  accuracy double precision;
  observed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;

  -- The lock makes turning sharing off wait until these are saved, or the
  -- other way round.
  select * into actor_patient
  from public.patients
  where profile_id = auth.uid()
  for share;

  if actor_patient.id is null then
    raise exception 'patient access required' using errcode = '42501';
  end if;

  if not actor_patient.location_sharing_enabled then
    return false;
  end if;

  if target_locations is null
      or jsonb_typeof(target_locations) <> 'array' then
    raise exception 'locations must be a list' using errcode = '22023';
  end if;

  if jsonb_array_length(target_locations) > 100 then
    raise exception 'too many locations' using errcode = '22023';
  end if;

  select id into actor_device_id
  from public.devices
  where profile_id = auth.uid() and active = true
  order by last_seen_at desc nulls last
  limit 1;

  for item in select value from jsonb_array_elements(target_locations)
  loop
    begin
      latitude := (item ->> 'latitude')::double precision;
      longitude := (item ->> 'longitude')::double precision;
      accuracy := (item ->> 'accuracy_meters')::double precision;
      observed := (item ->> 'observed_at')::timestamptz;
    exception when data_exception then
      continue;
    end;

    if latitude is null or longitude is null or observed is null
        or latitude not between -90 and 90
        or longitude not between -180 and 180
        or coalesce(accuracy, 0) not between 0 and 100000
        or observed > now()
        or observed < now() - interval '12 hours'
        or observed < coalesce(actor_patient.location_sharing_since, now())
        or nullif(trim(item ->> 'idempotency_key'), '') is null
        or length(item ->> 'idempotency_key') > 200 then
      continue;
    end if;

    insert into public.location_observations (
      patient_id, device_id, position, accuracy_meters, observed_at,
      idempotency_key
    ) values (
      actor_patient.id,
      actor_device_id,
      extensions.st_setsrid(
        extensions.st_makepoint(longitude, latitude), 4326
      )::extensions.geography,
      coalesce(accuracy, 0),
      observed,
      item ->> 'idempotency_key'
    )
    on conflict (idempotency_key) do nothing;
  end loop;

  return true;
end;
$$;

revoke all on function public.record_past_locations(jsonb) from public, anon;
grant execute on function public.record_past_locations(jsonb) to authenticated;

commit;
