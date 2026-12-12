-- مواقع عرض (2026-12-12): نوع تاني من المواقع جنب المتجر، في نفس المنتج.
-- site_type على المحل بيقول الموقع بيبيع ولا بيعرض، وأي حاجة قديمة بتفضل 'shop'.
alter table shops add column if not exists site_type text not null default 'shop';
do $do$ begin
  if not exists (select 1 from pg_constraint where conname = 'shops_site_type_chk') then
    alter table shops add constraint shops_site_type_chk check (site_type in ('shop','present'));
  end if;
end $do$;

-- الطلبات والاستفسارات: صف واحد لكل طلب من موقع عرض، بيقرأه صاحب المحل في الداشبورد.
create table if not exists site_requests (
  id uuid primary key default gen_random_uuid(),
  shop_slug text not null references shops(slug) on delete cascade,
  kind text not null default 'enquiry' check (kind in ('booking','enquiry')),
  name text,
  phone text not null,
  service text,
  preferred text,
  message text,
  status text not null default 'new' check (status in ('new','seen','done')),
  created_at timestamptz not null default now()
);
create index if not exists site_requests_shop_idx on site_requests (shop_slug, created_at desc);
alter table site_requests enable row level security;

do $do$ begin
  if not exists (select 1 from pg_policies where tablename='site_requests' and policyname='site_requests_owner_read') then
    create policy site_requests_owner_read on site_requests for select
      using (exists (select 1 from shops s where s.slug = site_requests.shop_slug and s.owner_user = auth.uid()));
  end if;
  if not exists (select 1 from pg_policies where tablename='site_requests' and policyname='site_requests_owner_update') then
    create policy site_requests_owner_update on site_requests for update
      using (exists (select 1 from shops s where s.slug = site_requests.shop_slug and s.owner_user = auth.uid()))
      with check (exists (select 1 from shops s where s.slug = site_requests.shop_slug and s.owner_user = auth.uid()));
  end if;
end $do$;

-- الإنشاء العام: مفيش كتابة مباشرة على الجدول من غير تسجيل، كل حاجة من الدالة دي.
create or replace function public.site_request_create(
  p_slug text, p_kind text default 'enquiry', p_name text default null,
  p_phone text default null, p_service text default null,
  p_preferred text default null, p_message text default null)
returns jsonb
language plpgsql security definer set search_path to 'public' as $f$
declare
  s shops; v_phone text; v_kind text;
begin
  if p_slug is null or length(trim(p_slug)) = 0 then
    return jsonb_build_object('ok', false, 'error', 'shop');
  end if;
  select * into s from shops where slug = p_slug or handle = p_slug limit 1;
  if not found then return jsonb_build_object('ok', false, 'error', 'shop'); end if;
  if coalesce(s.site_type,'shop') <> 'present' then
    return jsonb_build_object('ok', false, 'error', 'not_present');
  end if;
  v_phone := public.norm_phone(p_phone);
  if v_phone is null or length(v_phone) < 8 then
    return jsonb_build_object('ok', false, 'error', 'phone');
  end if;
  if not public.rs_write_hit('site_request') then
    return jsonb_build_object('ok', false, 'error', 'busy');
  end if;
  v_kind := case when p_kind = 'booking' then 'booking' else 'enquiry' end;
  insert into site_requests (shop_slug, kind, name, phone, service, preferred, message)
  values (s.slug, v_kind, nullif(trim(coalesce(p_name,'')),''), v_phone,
          nullif(trim(coalesce(p_service,'')),''), nullif(trim(coalesce(p_preferred,'')),''),
          nullif(trim(coalesce(p_message,'')),''));
  return jsonb_build_object('ok', true, 'kind', v_kind, 'shop', s.slug);
end $f$;

grant execute on function public.site_request_create(text,text,text,text,text,text,text) to anon, authenticated;

-- النوع بيتحدد من القالب وقت الإنشاء، زي kind بالظبط، ومفيش صف بيتكتب بإيد.
create or replace function public.shop_site_type(p_template text) returns text
language sql immutable as $f$
  select case when coalesce(p_template,'') in ('studio') then 'present' else 'shop' end
$f$;

create or replace function public.shops_site_type_sync() returns trigger
language plpgsql as $f$
begin
  if tg_op = 'INSERT' or new.template is distinct from old.template then
    new.site_type := public.shop_site_type(new.template);
  end if;
  return new;
end $f$;

drop trigger if exists shops_site_type_trg on shops;
create trigger shops_site_type_trg before insert or update of template on shops
  for each row execute function public.shops_site_type_sync();

update shops set site_type = public.shop_site_type(template)
 where site_type is distinct from public.shop_site_type(template);
