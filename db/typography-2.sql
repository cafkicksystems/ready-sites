-- اختيار الأرقام على المحل: نداء واحد صغير بدل ما نوسّع shop_save.
-- shop_save بيرفض أي مفتاح مش في قايمته، وده سلوك مقصود (بيلتقط الأخطاء)،
-- فبدل ما نضيف num_style جواه، بقى ليه باب خاص بيه: صاحب المحل بس، وقيمة من اتنين.

rollback;
begin;

create or replace function public.shop_num_style_set(p_slug text, p_style text)
returns jsonb
language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  if p_style is null or p_style not in ('western','arabic') then
    return jsonb_build_object('ok',false,'error','style');
  end if;
  update shops set num_style = p_style, updated_at = now()
   where slug = p_slug and owner_user = auth.uid();
  if not found then return jsonb_build_object('ok',false,'error','auth'); end if;
  return jsonb_build_object('ok',true,'num_style',p_style);
end $$;

revoke execute on function public.shop_num_style_set(text,text) from public, anon;
grant execute on function public.shop_num_style_set(text,text) to authenticated, service_role;

select (select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace
        where n.nspname='public' and p.proname='shop_num_style_set') as fn,
       (select count(*) from public.shops where num_style='arabic') as arabic_shops;

commit;
