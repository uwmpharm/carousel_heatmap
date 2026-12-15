-- Supabase's safeupdate setting refuses an UPDATE with no WHERE clause, so set pharmacy and
-- trim item while building the rows instead of updating them afterwards.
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
      (select jsonb_agg(e || jsonb_build_object('pharmacy', p_pharmacy, 'item', nullif(btrim(e->>'item'), '')))
       from jsonb_array_elements(p_rows) e));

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
