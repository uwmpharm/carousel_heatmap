-- it_f pick history is no longer used: the heatmap is colored by item_w demand.
-- Nothing else depends on the table. Past it_f rows in upload_log are kept as history.
drop table if exists public.wms_it_f;
