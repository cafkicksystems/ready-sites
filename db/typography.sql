-- الخط والأرقام (2026-12-09): الاختيار بقى جزء من المحل ومن اختيارات الزائر قبل ما المحل يتعمل.
--
-- ١) shops.num_style: الأرقام على المتجر. الافتراضي 'western' زي النهارده بالظبط (كل الأرقام لاتينية)،
--    وصاحب المحل يقدر يختار 'arabic' (١٢٣). القاعدة اللي بنتبعها: الإنجليزي بيظهر ١٢٣ لاتيني دايمًا،
--    والعربي بيظهر اختيار صاحب المحل — و'western' اختيار صحيح للعربي كمان.
--
-- ٢) leads: اختيارات الزائر (النشاط، الثيم، الخط، الأرقام) محفوظة على حسابه هو، صف واحد لكل حساب،
--    وآخر حالة بس — مش سجل. عمود user_id هو اللي بيربطها بالحساب، والفهرس الفريد بيمنع التكرار،
--    وlead_upsert بيكتب فوق نفس الصف لما يغيّر رأيه.
--
-- الخط نفسه بيفضل في theme (jsonb) زي ما هو، عشان مايبقاش في مكانين للحقيقة.

rollback;
begin;

alter table public.shops add column if not exists num_style text not null default 'western';
alter table public.shops drop constraint if exists shops_num_style_chk;
alter table public.shops add constraint shops_num_style_chk check (num_style in ('western','arabic'));

alter table public.leads add column if not exists user_id uuid;
alter table public.leads add column if not exists font text;
alter table public.leads add column if not exists num_style text;
alter table public.leads drop constraint if exists leads_num_style_chk;
alter table public.leads add constraint leads_num_style_chk check (num_style is null or num_style in ('western','arabic'));
create unique index if not exists leads_user_uidx on public.leads(user_id) where user_id is not null;

create or replace function public.lead_upsert(p jsonb)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
declare v_phone text; v_id bigint;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  v_phone := regexp_replace(coalesce(p->>'phone',''),'\D','','g');
  insert into leads(user_id, template, preset, shop_name, owner_name, phone, email, font, num_style, note)
  values (auth.uid(), nullif(p->>'template',''), nullif(p->>'preset',''),
          left(coalesce(p->>'shop_name',''),80), left(coalesce(p->>'owner_name',''),80),
          nullif(v_phone,''), left(coalesce(p->>'email',''),120),
          nullif(p->>'font',''), nullif(p->>'num_style',''), left(coalesce(p->>'note',''),300))
  on conflict (user_id) where user_id is not null do update set
    template   = excluded.template,
    preset     = excluded.preset,
    shop_name  = excluded.shop_name,
    owner_name = excluded.owner_name,
    phone      = excluded.phone,
    email      = excluded.email,
    font       = excluded.font,
    num_style  = excluded.num_style,
    note       = excluded.note,
    created_at = now()
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id);
end $$;

revoke execute on function public.lead_upsert(jsonb) from public, anon;
grant execute on function public.lead_upsert(jsonb) to authenticated, service_role;

select (select count(*) from public.shops) as shops,
       (select count(*) from public.shops where num_style='western') as western,
       (select count(*) from public.leads) as leads,
       (select count(*) from public.leads where user_id is not null) as leads_with_account;

commit;
