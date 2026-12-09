-- الشكل (2026-12-09): العميل بيختار شكل المتجر في خطوة الشكل، والاختيار لازم يتسجل على حسابه
-- ويتقري تاني لما يرجع — مش يتبعت في رسالة واتساب وخلاص.
--
-- ١) shops.structure: شكل المتجر. الافتراضي 'a' (صفوف الدفتر) عشان الصفوف الموجودة تفضل زي ما هي.
-- ٢) leads.structure: اختيار الزائر قبل ما المحل يتعمل، زي font وnum_style بالظبط.
-- ٣) lead_get: قراءة الصف لصاحب الحساب — من غيرها الصفحة بتوعد بحاجة مبتعملهاش.
-- ٤) shop_public: المفتاح الجديد لازم يتضاف جواها، لأنها بتبني الرد مفتاح مفتاح.

rollback;
begin;

alter table public.shops add column if not exists structure text not null default 'a';
alter table public.shops drop constraint if exists shops_structure_chk;
alter table public.shops add constraint shops_structure_chk check (structure in ('a','b','c'));

alter table public.leads add column if not exists structure text default 'a';
alter table public.leads drop constraint if exists leads_structure_chk;
alter table public.leads add constraint leads_structure_chk check (structure is null or structure in ('a','b','c'));

create or replace function public.lead_upsert(p jsonb)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare v_phone text; v_id bigint;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  v_phone := regexp_replace(coalesce(p->>'phone',''),'\D','','g');
  insert into leads(user_id, template, preset, shop_name, owner_name, phone, email, font, num_style, structure, note)
  values (auth.uid(), nullif(p->>'template',''), nullif(p->>'preset',''),
          left(coalesce(p->>'shop_name',''),80), left(coalesce(p->>'owner_name',''),80),
          nullif(v_phone,''), left(coalesce(p->>'email',''),120),
          nullif(p->>'font',''), nullif(p->>'num_style',''),
          case when p->>'structure' in ('a','b','c') then p->>'structure' else null end,
          left(coalesce(p->>'note',''),300))
  on conflict (user_id) where user_id is not null do update set
    template   = excluded.template,
    preset     = excluded.preset,
    shop_name  = excluded.shop_name,
    owner_name = excluded.owner_name,
    phone      = excluded.phone,
    email      = excluded.email,
    font       = excluded.font,
    num_style  = excluded.num_style,
    structure  = excluded.structure,
    note       = excluded.note,
    created_at = now()
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id);
end $$;

revoke execute on function public.lead_upsert(jsonb) from public, anon;
grant execute on function public.lead_upsert(jsonb) to authenticated, service_role;

create or replace function public.lead_get()
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare r jsonb;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select jsonb_build_object('ok',true,'template',template,'preset',preset,'shop_name',shop_name,
           'owner_name',owner_name,'phone',phone,'email',email,'font',font,'num_style',num_style,
           'structure',structure,'note',note)
    into r from leads where user_id = auth.uid();
  if r is null then return jsonb_build_object('ok',true,'none',true); end if;
  return r;
end $$;

revoke execute on function public.lead_get() from public, anon;
grant execute on function public.lead_get() to authenticated, service_role;

-- shop_public: الحارس زي menu_only بالظبط — لو المفتاح موجود منسيبش، ولو المرساة مش موجودة بنوقف
create temp table _before as select public.shop_public('shop-5f313') as p;

do $pub$
declare d text; n text;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
   where ns.nspname='public' and p.proname='shop_public' and pg_get_function_arguments(p.oid) like '%text%';
  if position('''structure''' in d) > 0 then raise notice 'shop_public already has structure';
  else
    n := replace(d, '''num_style'',coalesce(s.num_style,''western'')', '''num_style'',coalesce(s.num_style,''western''),''structure'',coalesce(s.structure,''a'')');
    if n = d then raise exception 'shop_public: num_style anchor not found'; end if;
    if position('''structure''' in n) = 0 then raise exception 'shop_public patch failed'; end if;
    execute n;
  end if;
end $pub$;

select (select count(*) from jsonb_object_keys((select p from _before))) as keys_before,
       (select count(*) from jsonb_object_keys(public.shop_public('shop-5f313'))) as keys_after,
       (select jsonb_agg(k) from (select jsonb_object_keys((select p from _before)) k
          except select jsonb_object_keys(public.shop_public('shop-5f313'))) x) as keys_lost,
       (select jsonb_agg(k) from (select jsonb_object_keys(public.shop_public('shop-5f313')) k
          except select jsonb_object_keys((select p from _before))) x) as keys_added,
       (public.shop_public('shop-5f313')->>'structure') as structure_now;

select (select count(*) from public.shops) shops,
       (select count(*) from public.products) products,
       (select count(*) from public.leads) leads,
       (select count(*) from public.leads where structure is not null) leads_with_structure,
       (select count(*) from auth.users) users,
       position('''structure''' in pg_get_functiondef('public.shop_public(text)'::regprocedure)) public_pos;

commit;
