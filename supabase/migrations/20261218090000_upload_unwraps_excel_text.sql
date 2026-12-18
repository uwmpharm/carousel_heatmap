-- Excel exports wrap some text as ="12345". The app unwraps values before uploading; the upload
-- function now unwraps every text value too, so a wrapped value is never stored.
create or replace function public.carousel_unwrap_excel_text(v text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case when v ~ '^\s*=".*"\s*$'
              then replace(regexp_replace(v, '^\s*="(.*)"\s*$', '\1'), '""', '"')
              else v end;
$$;

create or replace function public.carousel_upload_items(
  p_pharmacy text, p_rows jsonb, p_mode text, p_file_name text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_total    int;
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
    raise exception 'The file has no item rows' using errcode = '22023';
  end if;

  drop table if exists pg_temp._items;
  create temp table _items on commit drop as
    select * from jsonb_populate_recordset(null::public.dms_item_w,
      (select jsonb_agg(c || jsonb_build_object('pharmacy', p_pharmacy, 'item', nullif(btrim(c->>'item'), '')))
       from jsonb_array_elements(p_rows) e,
            lateral (select coalesce(jsonb_object_agg(k, case when jsonb_typeof(v) = 'string'
                                                          then to_jsonb(public.carousel_unwrap_excel_text(v #>> '{}'))
                                                          else v end), '{}'::jsonb) as c
                     from jsonb_each(e) as x(k, v)) cleaned));

  if exists (select 1 from pg_temp._items where item is null) then
    raise exception 'Some rows are missing an item number' using errcode = '22023';
  end if;
  if exists (select item from pg_temp._items group by item having count(*) > 1) then
    raise exception 'The file lists an item more than once' using errcode = '22023';
  end if;
  select count(*) into v_total from pg_temp._items;

  if p_mode = 'replace' then
    delete from public.dms_item_w where pharmacy = p_pharmacy;
  else
    delete from public.dms_item_w w
    where w.pharmacy = p_pharmacy and w.item in (select i.item from pg_temp._items i);
  end if;
  get diagnostics v_deleted = row_count;

  insert into public.dms_item_w select * from pg_temp._items;
  get diagnostics v_inserted = row_count;

  select u.email into v_email from auth.users u where u.id = (select auth.uid());
  insert into public.upload_log (user_id, user_email, target_table, file_name, rows_received, inserted, updated, skipped)
  values ((select auth.uid()), v_email, 'dms_item_w', p_file_name, v_total,
          case when p_mode = 'append' then v_inserted - v_deleted else v_inserted end,
          case when p_mode = 'append' then v_deleted else 0 end, 0);

  return jsonb_build_object(
    'pharmacy', p_pharmacy, 'mode', p_mode, 'total', v_inserted, 'deleted', v_deleted,
    'updated', case when p_mode = 'append' then v_deleted else 0 end,
    'added', case when p_mode = 'append' then v_inserted - v_deleted else v_inserted end);
end;
$$;

revoke all on function public.carousel_upload_items(text, jsonb, text, text) from public, anon;
grant execute on function public.carousel_upload_items(text, jsonb, text, text) to authenticated;
