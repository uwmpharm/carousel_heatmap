-- lc_f imports from Excel/CSV can store item numbers as ="10013" (Excel's "number as text" form).
-- Match item_w items against forward_pick_item with or without that wrapper.
create or replace function public.carousel_item_stats(p_pharmacy text)
returns table (
  item text,
  method text,
  demand_30 double precision,
  demand_180 double precision,
  min_qty text,
  max_qty text,
  uom text
)
language sql
stable
security definer
set search_path = ''
as $$
  select w.item,
         w.replenishment_method_description,
         w.demand_last_30_days,
         w.demand_last_180_days,
         w.minimum_quantity_to_stock,
         w.maximum_quantity_to_stock,
         w.base_uom
  from public.dms_item_w w
  where w.pharmacy = p_pharmacy
    and exists (
      select 1 from public.wms_lc_f l
      where l.pharmacy = w.pharmacy
        and l.forward_pick_item in (w.item, '="' || w.item || '"')
        and l.location like 'MC%'
    );
$$;

revoke all on function public.carousel_item_stats(text) from public;
grant execute on function public.carousel_item_stats(text) to anon, authenticated;
