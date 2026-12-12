-- Cairo-local half-hour collection appointments. This helper is shared by the
-- public calendar and the write-side check so the two cannot disagree.
begin;
create or replace function public.laundry_pickup_minutes(p_hours jsonb, p_text text, p_day integer)
returns int[] language plpgsql immutable set search_path=public as $$
declare r jsonb; m text[]; h int; n int; a int; b int; s text;
begin
  if jsonb_typeof(p_hours)='array' then
    select value into r from jsonb_array_elements(p_hours)
     where value->>'d'=p_day::text limit 1;
  end if;
  if r is not null then
    if r->>'x'='true' then return null; end if;
    if coalesce(r->>'o','') !~ '^([01]?[0-9]|2[0-3]):[0-5][0-9]$'
      or coalesce(r->>'c','') !~ '^([01]?[0-9]|2[0-3]):[0-5][0-9]$' then return null; end if;
    a := split_part(r->>'o',':',1)::int*60+split_part(r->>'o',':',2)::int;
    b := split_part(r->>'c',':',1)::int*60+split_part(r->>'c',':',2)::int;
  else
    s := lower(translate(trim(coalesce(p_text,'')),'٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹','01234567890123456789'));
    if s ~ '^24[[:space:]]*(ساعة|hours?)$' then return array[0,1440]; end if;
    m := regexp_match(s,'^([0-9]{1,2})(?::([0-9]{2}))?[[:space:]]*(ص|م|am|pm)?[[:space:]]*[-–—][[:space:]]*([0-9]{1,2})(?::([0-9]{2}))?[[:space:]]*(ص|م|am|pm)?$');
    if m is null or ((m[3] is null) <> (m[6] is null)) then return null; end if;
    h:=m[1]::int; n:=coalesce(m[2],'0')::int;
    if n>59 or h>23 or (m[3] is not null and (h<1 or h>12)) then return null; end if;
    a := case when m[3] is null then h else (h%12)+case when m[3] in ('م','pm') then 12 else 0 end end * 60+n;
    h:=m[4]::int; n:=coalesce(m[5],'0')::int;
    if n>59 or h>23 or (m[6] is not null and (h<1 or h>=12)) then return null; end if;
    b := case when m[6] is null then h else (h%12)+case when m[6] in ('م','pm') then 12 else 0 end end * 60+n;
  end if;
  if a=b then return null; end if;
  if b<a then b:=b+1440; end if;
  return array[a,b];
end;
$$;
revoke all on function public.laundry_pickup_minutes(jsonb,text,integer) from public,anon,authenticated;

create or replace function public.laundry_pickup_times(p_hours jsonb, p_text text, p_prep integer, p_now timestamptz)
returns table(slot timestamptz) language sql stable set search_path=public as $$
  with local_days as (
    select ((p_now at time zone 'Africa/Cairo')::date + n) as day
    from generate_series(-1,6) n
  ), bounds as (
    select day, public.laundry_pickup_minutes(p_hours,p_text,extract(dow from day)::int) as hrs from local_days
  ), candidate as (
    select distinct c.t as local_at, (c.t at time zone 'Africa/Cairo') as at
    from bounds b cross join lateral generate_series(b.hrs[1],b.hrs[2]-1,30) m
    cross join lateral (select b.day::timestamp + (m * interval '1 minute') as t) c
  )
  select at from candidate
  where at >= p_now + (greatest(0,coalesce(p_prep,30)) * interval '1 minute')
    and local_at::date < (p_now at time zone 'Africa/Cairo')::date+7
    and at at time zone 'Africa/Cairo'=local_at
  order by at
$$;
revoke all on function public.laundry_pickup_times(jsonb,text,integer,timestamptz) from public,anon,authenticated;

create or replace function public.laundry_pickup_calendar(p_slug text)
returns jsonb language sql stable security definer set search_path=public as $$
  select coalesce((
    select jsonb_build_object('slots',coalesce((
      select jsonb_agg(t.slot order by t.slot)
      from public.laundry_pickup_times(s.hours_struct,s.hours,s.prep_minutes,now()) t
    ),'[]'::jsonb))
    from shops s where s.slug=p_slug and s.template='laundry' and coalesce(s.kind,'order')='order'
      and not coalesce(s.closed,false) and public.order_gate_open(s.slug)
  ),jsonb_build_object('slots','[]'::jsonb))
$$;
revoke all on function public.laundry_pickup_calendar(text) from public;
grant execute on function public.laundry_pickup_calendar(text) to anon,authenticated;
-- Preserve the current production definitions for all other templates.
do $mig$
declare d text; n text; r record; writers int := 0;
begin
  for r in select p.oid,p.proname from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
      where ns.nspname='public' and p.proname in ('order_create','order_create_ungated','order_create_core','order_create_checked','order_create_checked_ungated','order_create_checked_core') loop
    d:=pg_get_functiondef(r.oid);
    if position('insert into orders(' in d)=0 then continue; end if;
    writers:=writers+1;
    if position('rs-laundry-slot' in d)>0 then continue; end if;
    n:=replace(d,'if not coalesce(s.schedule_on,false) then v_when := null; end if;',$patch$/*rs-laundry-slot*/
  if s.template='laundry' then
    if lower(coalesce(p_pay_method,'')) not in ('','cash') then return jsonb_build_object('ok',false,'error','laundry_estimate'); end if;
    if v_mode<>'delivery' then return jsonb_build_object('ok',false,'error','mode'); end if;
    if not exists(select 1 from public.laundry_pickup_times(s.hours_struct,s.hours,s.prep_minutes,now()) t where t.slot=v_when) then
      return jsonb_build_object('ok',false,'error','laundry_slot');
    end if;
  elsif not coalesce(s.schedule_on,false) then v_when := null; end if;$patch$);
    if n=d then raise exception 'Laundry writer anchor missing: %',r.proname; end if;
    execute n;
  end loop;
  if writers=0 then raise exception 'Laundry order writer not found'; end if;
  d:=pg_get_functiondef('public.order_pay_proof(text,text,text,text)'::regprocedure);
  if position('rs-laundry-no-proof' in d)=0 then
    n:=replace(d,$old$if v_id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;$old$,$patch$if v_id is null then return jsonb_build_object('ok',false,'error','not_found'); end if;
  /*rs-laundry-no-proof*/
  if exists(select 1 from shops where slug=v_slug and template='laundry') then return jsonb_build_object('ok',false,'error','laundry_estimate'); end if;$patch$);
    if n=d then raise exception 'Laundry proof anchor missing'; end if;
    execute n;
  end if;
  d:=pg_get_functiondef('public.order_track(text,text,text)'::regprocedure);
  if position('rs-laundry-track' in d)=0 then
    n:=replace(d,$old$'when_text',o.when_text$old$,$patch$'when_text',o.when_text,'estimate',coalesce(s.template='laundry',false) /*rs-laundry-track*/$patch$);
    if n=d then raise exception 'Laundry tracking anchor missing'; end if;
    execute n;
  end if;
end $mig$;
commit;
