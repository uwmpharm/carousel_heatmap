-- Append no longer removes existing picks. It used to delete stored picks inside the
-- new file's time span, which wiped carousel 1's picks when a carousel 2 file for the
-- same days was appended. Now it only adds picks that aren't already stored.

-- Upload picks for one pharmacy (admins only, see public.admin_users).
-- p_rows: JSON array of [item, "YYYY-MM-DDTHH:MM:SS"] pairs, one per pick.
-- p_mode 'replace': delete all of the pharmacy's picks first.
-- p_mode 'append':  keep every existing pick and add this file's picks. A pick already stored
--                   (same item and same Created On) isn't added again, so re-uploading a file,
--                   or files that overlap, never double-counts. Files for different carousels
--                   covering the same days add up.
create or replace function public.carousel_upload_picks(
  p_pharmacy text, p_rows jsonb, p_mode text, p_file_name text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_total    int;
  v_start    timestamp;
  v_end      timestamp;
  v_deleted  int := 0;
  v_inserted int := 0;
  v_dupes    int := 0;
  v_email    text;
begin
  if not public.is_admin() then
    raise exception 'Not authorized' using errcode = '42501';
  end if;
  if p_mode is null or p_mode not in ('append', 'replace') then
    raise exception 'Mode must be append or replace' using errcode = '22023';
  end if;
  if not exists (select 1 from public.wms_lc_f l where l.pharmacy = p_pharmacy) then
    raise exception 'Unknown pharmacy: %', p_pharmacy using errcode = '22023';
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'The file has no pick rows' using errcode = '22023';
  end if;

  drop table if exists pg_temp._picks;
  create temp table _picks on commit drop as
    select nullif(btrim(e->>0), '') as item, (e->>1)::timestamp as created_on
    from jsonb_array_elements(p_rows) e;

  if exists (select 1 from pg_temp._picks where item is null or created_on is null) then
    raise exception 'Some rows are missing an item or a date' using errcode = '22023';
  end if;

  select count(*), min(created_on), max(created_on) into v_total, v_start, v_end from pg_temp._picks;

  if p_mode = 'replace' then
    delete from public.wms_it_f where pharmacy = p_pharmacy;
    get diagnostics v_deleted = row_count;
    insert into public.wms_it_f (pharmacy, item, created_on)
    select p_pharmacy, item, created_on from pg_temp._picks;
    get diagnostics v_inserted = row_count;
  else
    -- Add each (item, time) only as many times as the file has it beyond what's already stored.
    -- Two real picks of one item in the same second stay two picks.
    insert into public.wms_it_f (pharmacy, item, created_on)
    select p_pharmacy, f.item, f.created_on
    from (select item, created_on, count(*) as n from pg_temp._picks group by item, created_on) f
    left join (select item, created_on, count(*) as n from public.wms_it_f
               where pharmacy = p_pharmacy and created_on between v_start and v_end
               group by item, created_on) e using (item, created_on)
    cross join lateral generate_series(1, f.n - coalesce(e.n, 0))
    where f.n > coalesce(e.n, 0);
    get diagnostics v_inserted = row_count;
    v_dupes := v_total - v_inserted;
  end if;

  select u.email into v_email from auth.users u where u.id = (select auth.uid());
  insert into public.upload_log (user_id, user_email, target_table, file_name, rows_received, inserted, updated, skipped)
  values ((select auth.uid()), v_email, 'wms_it_f', p_file_name, v_total, v_inserted, 0, v_dupes);

  return jsonb_build_object(
    'pharmacy', p_pharmacy, 'mode', p_mode,
    'inserted', v_inserted, 'deleted', v_deleted, 'duplicates', v_dupes,
    'period_start', v_start, 'period_end', v_end);
end;
$$;

revoke all on function public.carousel_upload_picks(text, jsonb, text, text) from public, anon;
grant execute on function public.carousel_upload_picks(text, jsonb, text, text) to authenticated;
