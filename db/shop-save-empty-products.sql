-- shop_save: مصفوفة منتجات فاضية = المحل مفيش فيه منتجات، مش «متجاهل الحفظ».
-- قبل كده الشرط كان: p_products is not null and typeof = 'array' and length > 0،
-- فمسح آخر منتج وحفظ كان بيرجع المنتج زي ما هو (البلوك كله بيتخطى).
-- دلوقتي: null = مش مبعوت (سيب المنتجات)، [] = امسح كل منتجات المحل،
-- ومصفوفة فيها منتجات = زي ما كانت بالظبط. سطر واحد اتغير في الشرط.

/* العمود اللي بيختم إن صاحب المحل حفظ عنوانه، وبيتضاف هنا مع الدالة في نفس الملف
   ونفس المعاملة: لو الدالة اتطبقت قبل العمود، كل حفظ بيقع بـ42703 لحد ما العمود
   ييجي. الترتيب الآمن: الملف ده الأول، وبعده shop-onboarding.sql. */
alter table public.shops add column if not exists address_confirmed_at timestamptz;
/* النص اللي التأكيد اتدّى له. الختم لوحده ماكانش كفاية: علامة محفوظة من نص قديم كانت
   بتشهد لنص جديد. دلوقتي التأكيد مربوط بالنص نفسه، والقاعدة بتقارنهم. */
alter table public.shops add column if not exists address_confirmed_value text;

CREATE OR REPLACE FUNCTION public.shop_save(p_slug text, p_shop jsonb, p_products jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_unknown text[];
  v_addr text;
  v_confirm text;
begin
  if auth.uid() is null or not exists (select 1 from shops where slug = p_slug and owner_user = auth.uid()) then return false; end if;

  /* التأكيد قيمة مش علامة: لازم يكون نص العنوان اللي في نفس الحفظ.
     علامة true محفوظة من نص قديم مابتعبرش تأكيد، وبتترفض بدل ما تتحوّل لختم على نص تاني. */
  v_addr := nullif(btrim(coalesce(p_shop->>'address','')),'');
  if p_shop ? 'address_confirmed' then
    if jsonb_typeof(p_shop->'address_confirmed') <> 'string' then return false; end if;
    v_confirm := nullif(btrim(p_shop->>'address_confirmed'),'');
    if v_confirm is null or v_confirm is distinct from v_addr then return false; end if;
  end if;

  /* مفاتيح مش معروفة: تتسجل بدل ما تتشال في صمت */
  if jsonb_typeof(p_shop) = 'object' then
    select coalesce(array_agg(k order by k), '{}') into v_unknown
    from jsonb_object_keys(p_shop) as k
    where k not in ('name','tagline','phone','whatsapp','hours','address','address_confirmed','currency','theme','hero','lang',
                    'name_en','tagline_en','address_en','hours_en','delivery_fee','min_order','closed',
                    'delivery_areas','schedule_on','prep_minutes','social','gallery');
    if array_length(v_unknown, 1) > 0 then
      raise notice 'shop_save: unknown shop keys %', v_unknown;
      insert into shop_save_unknown_keys (slug, scope, key)
      select p_slug, 'shop', unnest(v_unknown)
      on conflict (slug, scope, key) do update set seen_at = now(), hits = shop_save_unknown_keys.hits + 1;
    end if;
  end if;

  if jsonb_typeof(p_products) = 'array' then
    select coalesce(array_agg(distinct k order by k), '{}') into v_unknown
    from jsonb_array_elements(p_products) as e, jsonb_object_keys(e) as k
    where k not in ('id','name','price','image','category','descr','sort','active','minDays','durMin',
                    'soldOut','variants','name_en','descr_en','category_en');
    if array_length(v_unknown, 1) > 0 then
      raise notice 'shop_save: unknown product keys %', v_unknown;
      insert into shop_save_unknown_keys (slug, scope, key)
      select p_slug, 'product', unnest(v_unknown)
      on conflict (slug, scope, key) do update set seen_at = now(), hits = shop_save_unknown_keys.hits + 1;
    end if;
  end if;

  update shops set
    name = coalesce(p_shop->>'name', name),
    tagline = coalesce(p_shop->>'tagline', tagline),
    phone = coalesce(p_shop->>'phone', phone),
    whatsapp = coalesce(p_shop->>'whatsapp', whatsapp),
    hours = coalesce(p_shop->>'hours', hours),
    address = coalesce(p_shop->>'address', address),
    /* تأكيد صريح مش مستنتج: صاحب المحل بيعلّم على «العنوان ده صح» في بيانات المحل،
       والحفظ بيبعت address_confirmed=true. مفيش استنتاج من أي حفظ تاني: الحفظ اللي
       بيغيّر رقم أو مواعيد مابيختمش، والقيمة اللي زي نص القالب مايتأكدش إنها صح
       لمجرد إنها اتحفظت. الحفظ المرفوض مابيوصلش للسطر ده أصلاً. */
    address_confirmed_at = case
      /* تأكيد صريح على نفس النص = ختم جديد */
      when v_confirm is not null then now()
      /* العنوان اتغيّر من غير تأكيد = الختم القديم بيتشال، عشان مايفضلش يشهد لعنوان تاني */
      when p_shop ? 'address'
       and btrim(coalesce(p_shop->>'address','')) is distinct from btrim(coalesce(address,'')) then null
      /* الحفظ مالمسش العنوان = التأكيد القايم بيفضل زي ما هو */
      else address_confirmed_at end,
    address_confirmed_value = case
      when v_confirm is not null then v_addr
      when p_shop ? 'address'
       and btrim(coalesce(p_shop->>'address','')) is distinct from btrim(coalesce(address,'')) then null
      else address_confirmed_value end,
    currency = coalesce(p_shop->>'currency', currency),
    theme = coalesce(p_shop->'theme', theme),
    hero = coalesce(p_shop->>'hero', hero), lang = case when coalesce(p_shop->>'lang','') in ('ar','en') then p_shop->>'lang' else lang end, name_en = case when p_shop ? 'name_en' then nullif(p_shop->>'name_en','') else name_en end, tagline_en = case when p_shop ? 'tagline_en' then nullif(p_shop->>'tagline_en','') else tagline_en end, address_en = case when p_shop ? 'address_en' then nullif(p_shop->>'address_en','') else address_en end, hours_en = case when p_shop ? 'hours_en' then nullif(p_shop->>'hours_en','') else hours_en end,
    delivery_fee = case when coalesce(p_shop->>'delivery_fee','') ~ '^[0-9]+(\.[0-9]+)?$' then greatest((p_shop->>'delivery_fee')::numeric, 0) else delivery_fee end,
    min_order = case when coalesce(p_shop->>'min_order','') ~ '^[0-9]+(\.[0-9]+)?$' then greatest((p_shop->>'min_order')::numeric, 0) else min_order end,
    closed = case when coalesce(p_shop->>'closed','') in ('true','false') then (p_shop->>'closed')::boolean else closed end,
    delivery_areas = case when jsonb_typeof(p_shop->'delivery_areas') = 'array' then p_shop->'delivery_areas' else delivery_areas end,
    schedule_on = case when coalesce(p_shop->>'schedule_on','') in ('true','false') then (p_shop->>'schedule_on')::boolean else schedule_on end,
    prep_minutes = case when coalesce(p_shop->>'prep_minutes','') ~ '^[0-9]+$' then greatest(least((p_shop->>'prep_minutes')::int, 240), 5) else prep_minutes end,
    social = case when jsonb_typeof(p_shop->'social') = 'object' then (
      select coalesce(jsonb_object_agg(e.k, e.v), '{}'::jsonb)
      from jsonb_each_text(p_shop->'social') as e(k, v)
      where e.k in ('facebook','instagram','tiktok','x','youtube')
        and e.v ~* '^https?://[^[:space:]]+$' and length(e.v) <= 300
    ) else social end,
    gallery = case when jsonb_typeof(p_shop->'gallery') = 'array' then (
      select coalesce(jsonb_agg(g.v), '[]'::jsonb) from (
        select e.v from jsonb_array_elements_text(p_shop->'gallery') as e(v)
        where e.v ~* '^https?://[^[:space:]]+$' and length(e.v) <= 500 limit 12
      ) g
    ) else gallery end,
    updated_at = now()
  where slug = p_slug;

  /* p_products = null معناها «مش مبعوت» فنسيب المنتجات زي ما هي.
     p_products = [] معناها «المحل ده مفيش فيه منتجات» فبنمسحهم كلهم.
     قبل كده الشرط كان بيقف عند المصفوفة الفاضية، فصاحب محل يمسح آخر صنف
     ويحفظ يلاقيه رجع تاني. */
  if p_products is not null and jsonb_typeof(p_products) = 'array' then
    /* keep the ids of products that already exist, so a customer's open cart keeps pointing at the same row */
    update products p set
      name = coalesce(x->>'name',''),
      price = greatest(coalesce((x->>'price')::numeric,0),0),
      image = coalesce(x->>'image',''),
      category = coalesce(x->>'category',''),
      descr = coalesce(x->>'descr',''),
      sort = coalesce((x->>'sort')::int, p.sort),
      active = coalesce((x->>'active')::boolean, true),
      min_days = greatest(least(case when coalesce(x->>'minDays','') ~ '^[0-9]+$' then (x->>'minDays')::int else p.min_days end, 365), 1),
      dur_min = greatest(least(case when coalesce(x->>'durMin','') ~ '^[0-9]+$' then (x->>'durMin')::int else p.dur_min end, 600), 5),
      sold_out = (case when coalesce(x->>'soldOut','') in ('true','false') then (x->>'soldOut')::boolean else p.sold_out end), name_en = case when x ? 'name_en' then nullif(x->>'name_en','') else p.name_en end, descr_en = case when x ? 'descr_en' then nullif(x->>'descr_en','') else p.descr_en end, category_en = case when x ? 'category_en' then nullif(x->>'category_en','') else p.category_en end
    from jsonb_array_elements(p_products) with ordinality as t(x, ord)
    where coalesce(x->>'id','') ~ '^[0-9]+$' and p.id = (x->>'id')::bigint and p.slug = p_slug;

    insert into products(slug,name,price,image,category,descr,sort,active,min_days,dur_min,sold_out,variants,name_en,descr_en,category_en)
    select p_slug, coalesce(x->>'name',''), greatest(coalesce((x->>'price')::numeric,0),0), coalesce(x->>'image',''), coalesce(x->>'category',''), coalesce(x->>'descr',''),
      coalesce((x->>'sort')::int, (ord-1)::int), coalesce((x->>'active')::boolean,true),
      greatest(least(case when coalesce(x->>'minDays','') ~ '^[0-9]+$' then (x->>'minDays')::int else 1 end, 365), 1),
      greatest(least(case when coalesce(x->>'durMin','') ~ '^[0-9]+$' then (x->>'durMin')::int else 30 end, 600), 5),
      (case when coalesce(x->>'soldOut','') in ('true','false') then (x->>'soldOut')::boolean else false end), nullif(x->>'variants','')::jsonb, nullif(x->>'name_en',''), nullif(x->>'descr_en',''), nullif(x->>'category_en','') from jsonb_array_elements(p_products) with ordinality as t(x, ord)
    where not (coalesce(x->>'id','') ~ '^[0-9]+$' and exists (select 1 from products p2 where p2.id = (x->>'id')::bigint and p2.slug = p_slug));

    delete from products where slug = p_slug
      and id not in (select (x->>'id')::bigint from jsonb_array_elements(p_products) x where coalesce(x->>'id','') ~ '^[0-9]+$') and xmin::text <> pg_current_xact_id()::text;

    update products p set variants = nullif(x->>'variants','')::jsonb
      from jsonb_array_elements(p_products) x
      where coalesce(x->>'id','') ~ '^[0-9]+$' and p.id = (x->>'id')::bigint and p.slug = p_slug;
  end if;

  return true;
end $function$
