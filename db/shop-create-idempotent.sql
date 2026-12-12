/* shop_create بيبقى idempotent: لو صاحب الحساب عنده محل خلاص، بيرجع المحل الموجود
   بدل ما يعمل محل تاني. الضغطة التانية على «اعمل الموقع» (أو أي retry من الشبكة)
   كانت بتعمل محل جديد بنفس الاسم — اتشاف على production في ١٢ ديسمبر ٢٠٢٦ بمحلين
   اتعملوا من فورم واحد.
   الاختيار: idempotent مش unique constraint، لأن القيد كان هيفشل لو فيه حساب عنده
   أكتر من محل من قبل، والـ idempotent بيصلّح الحالة بدل ما يمنعها.
   اللي بيرجع: slug و handle و existing=true — والعميل مش بيعمل save للمحتوى في الحالة دي. */
CREATE OR REPLACE FUNCTION public.shop_create(p_template text, p_name text, p_theme jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_slug text; v_base text; v_uid uuid := auth.uid(); v_h text; v_hb text; v_have shops;
begin
  if v_uid is null then raise exception 'login required' using errcode='28000'; end if;
  select * into v_have from shops where owner_user = v_uid limit 1;
  if v_have.slug is not null then
    return jsonb_build_object('slug', v_have.slug, 'handle', v_have.handle, 'existing', true);
  end if;
  if (select count(*) from shops where owner_user = v_uid) >= 20 then raise exception 'shop limit' using errcode='54000'; end if;
  v_base := lower(regexp_replace(coalesce(nullif(trim(p_name),''),'shop'),'[^a-zA-Z0-9]+','-','g'));
  v_base := trim(both '-' from v_base);
  if v_base = '' then v_base := 'shop'; end if;
  v_base := left(v_base, 20);
  loop v_slug := v_base || '-' || substr(md5(random()::text),1,5); exit when not exists (select 1 from shops where slug = v_slug); end loop;
  v_hb := left(nullif(public.shop_slugify(p_name),''),32);
  if v_hb is null then v_hb := v_base; end if;
  v_h := v_hb;
  while exists (select 1 from shops where lower(handle) = v_h or lower(slug) = v_h) loop
    v_h := left(v_hb,28) || '-' || substr(md5(random()::text),1,4);
  end loop;
  insert into shops(slug, owner_key, template, name, theme, owner_user, handle)
  values (v_slug, substr(md5(random()::text || clock_timestamp()::text),1,20), coalesce(p_template,'shop'),
          left(coalesce(nullif(trim(p_name),''),'متجري'),80), coalesce(p_theme,'{}'::jsonb), v_uid, v_h);
  update shops set structure = coalesce((select structure from leads where user_id = v_uid), structure) where slug = v_slug;
  return jsonb_build_object('slug', v_slug, 'handle', v_h, 'existing', false);
end $function$;
