-- The heatmap is colored by a demand window the user picks, built from item_w:
--   30 days  = Demand Last 30 Days
--   60 days  = Demand Last 30 Days + Demand Last 31-60
--   90 days  = Demand Last 30 Days + Demand Last 31-60 + Demand Last 61-90
--   180 days = Demand Last 180 Days
-- The return columns change, so drop and recreate.
drop function if exists public.carousel_item_stats(text);

create function public.carousel_item_stats(p_pharmacy text)
returns table (
  item text,
  rtype text,
  method text,
  demand_30 double precision,
  demand_60 double precision,
  demand_90 double precision,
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
         w.replenishment_type_description,
         w.replenishment_method_description,
         w.demand_last_30_days,
         w.demand_last_30_days + w.demand_last_31_60,
         w.demand_last_30_days + w.demand_last_31_60 + w.demand_last_61_90,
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
