-- علامة «أصناف النوع القديم» (shops.samples_from_template) كانت بتتكتب بالقالب
-- السابق في كل تحويل، مش بالقالب اللي زرع الصفوف. محل سوبر ماركت → شقق → عربيات
-- كان البانر بيقول «شقق وفيلات للإيجار» والصفوف اللي تحته أرز وزيت سوبر ماركت.
-- (اتلقطت من قراءة main للفريمين: نفس المحل ونفس الصفوف، والبانر بيسمّي قالبين.)
--
-- القاعدة الجديدة: العلامة بتتحط مرة واحدة، على القالب اللي زرع الصفوف فعلاً
-- (coalesce مع القيمة الموجودة)، وبعد كده مبتتغيّرش مع تحويلات تانية.
-- مفيش تغيير في السلوك التاني: لسه بتتشال لما ميفضلش ولا صف from_template،
-- ولسه مش بتتحط لو مفيش صفوف مزروعة فاضلة.
--
-- مفيش صفوف محتاجة تصليح وقت التطبيق: 0 محل عليه علامة (الاتنين اللي اتجرّب عليهم
-- كانوا fixture واتمسحوا). لو ظهر محل عليه علامة غلط بعد كده، التصليح اليدوي
-- هو: update shops set samples_from_template = <القالب اللي زرع الصفوف> where slug = ...
rollback;
begin;

do $patch$
declare d text; n text;
begin
  select pg_get_functiondef(p.oid) into d from pg_proc p join pg_namespace ns on ns.oid=p.pronamespace
   where ns.nspname='public' and p.proname='shop_kind_set';
  if d is null then raise exception 'shop_kind_set not found'; end if;
  if position('coalesce(s.samples_from_template, s.template)' in d) > 0 then
    raise notice 'shop_kind_set already keeps the origin template';
  else
    n := regexp_replace(d, 'then s\.template else null', 'then coalesce(s.samples_from_template, s.template) else null');
    if position('coalesce(s.samples_from_template, s.template)' in n) = 0 then raise exception 'shop_kind_set patch failed'; end if;
    execute n;
  end if;
end $patch$;

select (select count(*) from public.shops) as shops,
       (select count(*) from public.shops where samples_from_template is not null) as flagged;

commit;
