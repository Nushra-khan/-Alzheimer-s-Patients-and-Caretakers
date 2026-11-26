begin;

-- Recent positions for the caregiver's map trail, as plain coordinates
-- (oldest first). Limited to the last 24 hours and 500 points.
create or replace function public.get_location_trail(
  target_patient_id uuid,
  since_hours integer default 12
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, private, extensions, pg_temp
as $$
begin
  if auth.uid() is null or not private.can_access_patient(target_patient_id) then
    raise exception 'patient access required' using errcode = '42501';
  end if;

  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'latitude', extensions.st_y(recent.position::extensions.geometry),
        'longitude', extensions.st_x(recent.position::extensions.geometry),
        'accuracy_meters', recent.accuracy_meters,
        'observed_at', recent.observed_at
      )
      order by recent.observed_at
    )
    from (
      select position, accuracy_meters, observed_at
      from public.location_observations
      where patient_id = target_patient_id
        and observed_at > now()
          - make_interval(hours => least(greatest(coalesce(since_hours, 12), 1), 24))
      order by observed_at desc
      limit 500
    ) recent
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.get_location_trail(uuid, integer) from public;
grant execute on function public.get_location_trail(uuid, integer) to authenticated;

commit;
