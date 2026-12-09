-- Per-step status times for orders.
-- orders.status_times / orders_archive.status_times keep the FIRST time an order
-- entered each status, so the tracking page and the dashboard can show a time next
-- to every step the order actually reached (blank when a step was never reached).
-- Additive only: no column is dropped or renamed, existing rows are seeded once.

alter table public.orders add column if not exists status_times jsonb not null default '{}'::jsonb;
alter table public.orders_archive add column if not exists status_times jsonb not null default '{}'::jsonb;

-- Seed only what is actually known: created_at for the first step, and the
-- existing status_at when the order has already moved past 'new'.
update public.orders
   set status_times = case when coalesce(status,'new')='new' then jsonb_build_object('new',created_at)
                           else jsonb_build_object('new',created_at,status,status_at) end
 where status_times = '{}'::jsonb;

-- order_status: record the time a status is first reached. If an order ever
-- re-enters a status it already had, the first time is kept.
do $$
declare def text;
begin
  def := pg_get_functiondef('public.order_status(text,bigint,text)'::regprocedure);
  if position('status_times' in def) = 0 then
    def := replace(def,
      'update orders set status=v, status_at=now() where id=p_order and slug=p_slug;',
      'update orders set status_times = case when coalesce(status_times,''{}''::jsonb) ? v then status_times else coalesce(status_times,''{}''::jsonb) || jsonb_build_object(v, to_jsonb(now())) end, status=v, status_at=now() where id=p_order and slug=p_slug;');
    execute def;
  end if;
end $$;

-- order_track: the customer tracking page needs the map, not just the last time.
do $$
declare def text;
begin
  def := pg_get_functiondef('public.order_track(text,text)'::regprocedure);
  if position('status_times' in def) = 0 then
    def := replace(def, '''status_at'',o.status_at,', '''status_at'',o.status_at,''status_times'',coalesce(o.status_times,''{}''::jsonb),');
    execute def;
  end if;
end $$;

-- Every function that copies an order row into orders_archive must carry the
-- column too, otherwise the archive row loses the step times (same trap svc_mode
-- set). The live body lists svc_mode, table_no as the last two columns of both
-- the insert column list and the select list, so anchor on those.
do $$
declare r record; def text; n int := 0;
begin
  for r in select p.oid::regprocedure as sig, pg_get_functiondef(p.oid) as d
             from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
            where ns.nspname='public' and pg_get_functiondef(p.oid) ilike '%insert into orders_archive%'
  loop
    if position('status_times' in r.d) = 0 then
      def := r.d;
      def := regexp_replace(def, 'table_no\)\s+select', 'table_no, status_times) select');
      def := regexp_replace(def, 'svc_mode,\s*table_no\s+from orders', 'svc_mode, table_no, status_times from orders');
      if def <> r.d then execute def; n := n + 1; raise notice 'patched %', r.sig; end if;
    end if;
  end loop;
  raise notice 'archive functions patched: %', n;
end $$;

select
  (select count(*) from information_schema.columns where table_schema='public' and table_name='orders' and column_name='status_times') orders_col,
  (select count(*) from information_schema.columns where table_schema='public' and table_name='orders_archive' and column_name='status_times') arch_col,
  (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and pg_get_functiondef(p.oid) ilike '%insert into orders_archive%' and pg_get_functiondef(p.oid) not ilike '%status_times%') arch_fns_left,
  (select count(*) from public.orders where status_times <> '{}'::jsonb) seeded,
  (select count(*) from public.orders) total_orders;
