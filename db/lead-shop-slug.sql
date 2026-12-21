/* A lead remembers the shop it already made (main, 2026-12-22).
   The self-service funnel saves a visitor's choices on a lead while he is away confirming his
   email, and brings him back to the last step. If he had already created his shop on an earlier
   pass, coming back must show him that shop, not make a second one. leads already has shop_slug;
   these two functions just carry it, and they only accept a shop the caller owns, so a lead can
   never be pointed at somebody else's shop. */
begin;

CREATE OR REPLACE FUNCTION public.lead_upsert(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_phone text; v_id bigint; v_slug text;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  v_phone := regexp_replace(coalesce(p->>'phone',''),'\D','','g');
  /* المحل اللي بيتحفظ لازم يكون بتاع صاحب الحساب نفسه */
  v_slug := nullif(p->>'shop_slug','');
  if v_slug is not null and not exists (select 1 from shops s where s.slug = v_slug and s.owner_user = auth.uid()) then
    v_slug := null;
  end if;
  insert into leads(user_id, template, preset, shop_name, owner_name, phone, email, font, num_style, structure, note, shop_slug)
  values (auth.uid(), nullif(p->>'template',''), nullif(p->>'preset',''),
          left(coalesce(p->>'shop_name',''),80), left(coalesce(p->>'owner_name',''),80),
          nullif(v_phone,''), left(coalesce(p->>'email',''),120),
          nullif(p->>'font',''), nullif(p->>'num_style',''),
          case when p->>'structure' in ('a','b','c') then p->>'structure' else null end,
          left(coalesce(p->>'note',''),300), v_slug)
  on conflict (user_id) where user_id is not null do update set
    template = excluded.template, preset = excluded.preset, shop_name = excluded.shop_name,
    owner_name = excluded.owner_name, phone = excluded.phone, email = excluded.email,
    font = excluded.font, num_style = excluded.num_style, structure = excluded.structure,
    note = excluded.note, shop_slug = coalesce(excluded.shop_slug, leads.shop_slug), created_at = now()
  returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id);
end $function$;

CREATE OR REPLACE FUNCTION public.lead_get()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r jsonb;
begin
  if auth.uid() is null then return jsonb_build_object('ok',false,'error','auth'); end if;
  select jsonb_build_object('ok',true,'template',template,'preset',preset,'shop_name',shop_name,
           'owner_name',owner_name,'phone',phone,'email',email,'font',font,'num_style',num_style,
           'structure',structure,'note',note,'shop_slug',shop_slug,
           'shop_handle',(select s.handle from shops s where s.slug = leads.shop_slug))
    into r from leads where user_id = auth.uid();
  if r is null then return jsonb_build_object('ok',true,'none',true); end if;
  return r;
end $function$;

commit;
