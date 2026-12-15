-- Read-only functions for the Carousel Optimization Tool (index.html).
-- wms_it_f and dms_item_w have RLS on with no policies, and wms_it_f holds
-- patient MRNs, so the browser does not read those tables directly. These
-- functions return only the aggregated / non-sensitive columns the heatmap needs.

-- Pick counts per item for one pharmacy (it_f). Rows are routed picks
-- (reason = 'PICK'); period_start/period_end give the date range of the data.
create or replace function public.carousel_pick_counts(p_pharmacy text)
returns table (item text, picks bigint, period_start timestamp, period_end timestamp)
language sql
stable
security definer
set search_path = ''
as $$
  with picks as (
    select i.item::text as item,
           to_timestamp(i.created_on, 'MM/DD/YYYY HH24:MI:SS')::timestamp as ts
    from public.wms_it_f i
    where i.pharmacy = p_pharmacy
      and i.reason = 'PICK'
      and i.item is not null
  )
  select item, count(*) as picks, min(min(ts)) over (), max(max(ts)) over ()
  from picks
  group by item;
$$;

-- Replenishment stats (item_w) for items assigned to a carousel (MC*) location
-- at that pharmacy. Costs and other columns are not exposed.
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
        and l.forward_pick_item = w.item
        and l.location like 'MC%'
    );
$$;

revoke all on function public.carousel_pick_counts(text) from public;
revoke all on function public.carousel_item_stats(text) from public;
grant execute on function public.carousel_pick_counts(text) to anon, authenticated;
grant execute on function public.carousel_item_stats(text) to anon, authenticated;
