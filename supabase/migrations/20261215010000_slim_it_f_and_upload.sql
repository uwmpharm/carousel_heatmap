-- wms_it_f is used only by the Carousel Optimization Tool, so keep just what it needs:
-- pharmacy, item and when the pick happened. Everything else (including patient MRN,
-- user names and order numbers) is dropped. Only picks are kept: the app counts picks.
delete from public.wms_it_f where reason is distinct from 'PICK';

alter table public.wms_it_f
  drop column user_name,
  drop column task,
  drop column task_description,
  drop column reason,
  drop column package_code,
  drop column item_description,
  drop column quantity,
  drop column quantity_processed,
  drop column uom_1,
  drop column container,
  drop column to_container,
  drop column from_location,
  drop column to_location,
  drop column carrier_service,
  drop column order_fulfillment_type,
  drop column tag,
  drop column destination_tag,
  drop column lot,
  drop column shipment,
  drop column inbound_order,
  drop column asn,
  drop column receipt,
  drop column dispense_order,
  drop column outbound_order,
  drop column ship_to_p_o,
  drop column patient_mrn,
  drop column wave,
  drop column cycle_count_order,
  drop column hold_code,
  drop column old_hold_code;

alter table public.wms_it_f
  alter column item type text using item::text,
  alter column created_on type timestamp using to_timestamp(created_on, 'MM/DD/YYYY HH24:MI:SS')::timestamp,
  alter column pharmacy set not null,
  alter column item set not null,
  alter column created_on set not null,
  add column id bigint generated always as identity primary key;

create index if not exists wms_it_f_pharmacy_created_on_idx on public.wms_it_f (pharmacy, created_on);

-- Pick counts per item (every row is a pick now).
create or replace function public.carousel_pick_counts(p_pharmacy text)
returns table (item text, picks bigint, period_start timestamp, period_end timestamp)
language sql
stable
security definer
set search_path = ''
as $$
  select i.item, count(*), min(min(i.created_on)) over (), max(max(i.created_on)) over ()
  from public.wms_it_f i
  where i.pharmacy = p_pharmacy
  group by i.item;
$$;

-- Upload picks for one pharmacy (admins only, see public.admin_users).
-- p_rows: JSON array of [item, "YYYY-MM-DDTHH:MM:SS"] pairs, one per pick.
-- p_mode 'replace': delete all of the pharmacy's picks first.
-- p_mode 'append':  delete only the pharmacy's picks inside the file's time span
--                   (so re-uploading an overlapping file doesn't double-count), then add.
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
  else
    delete from public.wms_it_f
    where pharmacy = p_pharmacy and created_on between v_start and v_end;
  end if;
  get diagnostics v_deleted = row_count;

  insert into public.wms_it_f (pharmacy, item, created_on)
  select p_pharmacy, item, created_on from pg_temp._picks;
  get diagnostics v_inserted = row_count;

  select u.email into v_email from auth.users u where u.id = (select auth.uid());
  insert into public.upload_log (user_id, user_email, target_table, file_name, rows_received, inserted, updated, skipped)
  values ((select auth.uid()), v_email, 'wms_it_f', p_file_name, v_total, v_inserted, 0, 0);

  return jsonb_build_object(
    'pharmacy', p_pharmacy, 'mode', p_mode,
    'inserted', v_inserted, 'deleted', v_deleted,
    'period_start', v_start, 'period_end', v_end);
end;
$$;

revoke all on function public.carousel_upload_picks(text, jsonb, text, text) from public, anon;
grant execute on function public.carousel_upload_picks(text, jsonb, text, text) to authenticated;
