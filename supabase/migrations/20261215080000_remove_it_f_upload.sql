-- The heatmap now uses item_w demand, so the app no longer reads or uploads it_f picks.
-- Remove the two it_f functions. The wms_it_f table and its rows are kept.
drop function if exists public.carousel_upload_picks(text, jsonb, text, text);
drop function if exists public.carousel_pick_counts(text);
