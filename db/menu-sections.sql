-- ترتيب أقسام المنيو: صاحب المحل بيرتب الأقسام من الداشبورد، والمتجر بيرسمها بالترتيب ده.
-- إضافي بس: عمود جديد بقيمة افتراضية فاضية، وأي محل مش ظابط ترتيب بيفضل زي ما هو.

alter table public.shops add column if not exists menu_order jsonb not null default '[]'::jsonb;

-- shop_save: يسمح بمفتاح menu_order ويحفظه بعد ما ينضفه (مصفوفة نصوص، كل قسم لحد 80 حرف، بحد أقصى 60 قسم).
-- ملاحظة: القيمة بتتحفظ زي ما هي بالاسم العربي للقسم، لأن ده اللي المنتجات شايلاه في category.
do $$
declare d text; n int;
begin
  select pg_get_functiondef('public.shop_save(text,jsonb,jsonb)'::regprocedure) into d;
  if position('menu_order' in d) > 0 then raise notice 'shop_save already patched'; return; end if;

  n := (length(d) - length(replace(d, $q$'social','gallery')$q$, ''))) / length($q$'social','gallery')$q$);
  if n <> 1 then raise exception 'shop_save: allowed-keys anchor found % times', n; end if;
  d := replace(d, $q$'social','gallery')$q$, $q$'social','gallery','menu_order')$q$);

  n := (length(d) - length(replace(d, $q$  where slug = p_slug;$q$, ''))) / length($q$  where slug = p_slug;$q$);
  if n <> 1 then raise exception 'shop_save: update anchor found % times', n; end if;
  d := replace(d, $q$  where slug = p_slug;$q$,
$q$,
  menu_order = case when jsonb_typeof(p_shop->'menu_order') = 'array' then (
    select coalesce(jsonb_agg(x.v order by x.i), '[]'::jsonb) from (
      select e.v, e.i from jsonb_array_elements_text(p_shop->'menu_order') with ordinality as e(v, i)
      where length(e.v) <= 80 limit 60
    ) x
  ) else menu_order end
  where slug = p_slug;$q$);
  execute d;
  raise notice 'shop_save patched';
end $$;

-- shop_public: الصفحة العامة بتحتاج الترتيب عشان ترسم الأقسام بترتيب صاحب المحل.
do $$
declare d text; n int;
begin
  select pg_get_functiondef('public.shop_public(text)'::regprocedure) into d;
  if position('menu_order' in d) > 0 then raise notice 'shop_public already patched'; return; end if;

  n := (length(d) - length(replace(d, $q$'theme',s.theme$q$, ''))) / length($q$'theme',s.theme$q$);
  if n < 1 then raise exception 'shop_public: theme anchor not found'; end if;
  d := replace(d, $q$'theme',s.theme$q$, $q$'theme',s.theme,'menu_order',coalesce(s.menu_order,'[]'::jsonb)$q$);
  execute d;
  raise notice 'shop_public patched (% copies)', n;
end $$;

select
  (select count(*) from information_schema.columns where table_schema='public' and table_name='shops' and column_name='menu_order') col,
  position('menu_order' in pg_get_functiondef('public.shop_save(text,jsonb,jsonb)'::regprocedure)) save_pos,
  position('menu_order' in pg_get_functiondef('public.shop_public(text)'::regprocedure)) public_pos;
