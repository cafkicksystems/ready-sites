-- ============================================================================
-- ملف الرجوع: يرجّع قاعدة البيانات زي ما كانت قبل shop-action بالظبط.
-- يتلزق في نفس المكان (Supabase ← SQL Editor ← New query) ويتنفّذ مرة واحدة.
-- بيشتغل بس بعد ما shop-action يتنفّذ، لأنه بيرجّع من اللقطة اللي shop-action سجّلها.
-- لو اتنفّذ وهو مش لاقي اللقطة، بيوقف ويقول كده ومش بيلمس أي حاجة.
-- ============================================================================

-- ============================================================================
-- shop-action DOWN: يرجّع قاعدة البيانات زي ما كانت قبل ملف shop-action بالظبط.
--
-- بيتشغّل بس بعد ما shop-action.sql يكون اتنفّذ، لأنه بيرجّع من اللقطة اللي الملف
-- نفسه بيسجلها قبل ما يلمس أي حاجة (جدول public.shop_action_rollback).
--
-- لو اللقطة مش موجودة، الملف بيوقف ويقول كده، ومش بيلمس أي حاجة.
-- كله معاملة واحدة: إما يرجّع كله، أو مفيش حاجة اتغيّرت.
-- ============================================================================

begin;

do $do$
declare
  v_snap record;
  g record;   /* record, not %rowtype: the table may not exist at all, and %rowtype would fail before the guard below */
  r record;
begin
  if to_regclass('public.shop_action_rollback') is null then
    raise exception E'shop-action down: the snapshot table public.shop_action_rollback is not there.\n  That means the migration was never applied, or it was applied by a version that did not capture a snapshot,\n  or this file has already been run once.\n  Nothing was changed.';
  end if;
  select * into v_snap from public.shop_action_rollback where id = 1;
  if v_snap.id is null then
    raise exception E'shop-action down: the snapshot table public.shop_action_rollback is not there.\n  That means the migration was never applied, or it was applied by a version that did not capture a snapshot.\n  Nothing was changed.';
  end if;

  /* 1. the trigger first: the deployed one watches shops.action, and that column is about to go */
  drop trigger if exists shops_kind_sync on public.shops;
  if v_snap.trigger_present and coalesce(v_snap.trigger_def, '') <> '' then
    execute v_snap.trigger_def;
  end if;

  /* 2. the functions this migration creates. A signature that was already there before is
        not dropped: it is restored from the snapshot in step 3 instead. */
  for r in
    select * from (values
      ('shop_kind_for',      'text, text'),
      ('shop_action_set',    'text, text'),
      ('item_action',        'text, bigint'),
      ('item_kind',          'text, bigint'),
      ('items_refuse',       'text, jsonb, text'),
      ('product_action_set', 'text, bigint, text'),
      ('shop_create',        'text, text, jsonb, text')
    ) as t(nm, ar)
  loop
    if not exists (select 1 from jsonb_array_elements(v_snap.functions) f
                    where f->>'name' = r.nm and f->>'args' = r.ar) then
      execute format('drop function if exists public.%I(%s)', r.nm, r.ar);
    end if;
  end loop;

  /* 3. every captured body back, byte for byte, with its comment, its owner and its grants.
        pg_get_functiondef carries neither owner nor privileges, so a body-only restore would
        change who owns the function and who may execute it, which for shop_create is the
        difference between a working create path and a locked one. */
  for r in select value as f from jsonb_array_elements(v_snap.functions) loop
    execute (r.f->>'def');
    if coalesce(r.f->>'comment', '') <> '' then
      execute format('comment on function public.%I(%s) is %L', r.f->>'name', r.f->>'args', r.f->>'comment');
    end if;
    if coalesce(r.f->>'owner', '') <> '' and (r.f->>'owner') <> current_user then
      execute format('alter function public.%I(%s) owner to %I', r.f->>'name', r.f->>'args', r.f->>'owner');
    end if;
    if jsonb_typeof(r.f->'acl') = 'array' then
      execute format('revoke all on function public.%I(%s) from public', r.f->>'name', r.f->>'args');
      for g in select value as a from jsonb_array_elements(r.f->'acl') loop
        execute format('grant %s on function public.%I(%s) to %s%s',
          g.a->>'priv', r.f->>'name', r.f->>'args',
          case when g.a->>'grantee' = 'PUBLIC' then 'public' else quote_ident(g.a->>'grantee') end,
          case when (g.a->>'grantable')::boolean then ' with grant option' else '' end);
      end loop;
    end if;
  end loop;

  /* 4. the columns, only the ones this migration added. Dropping the column takes its check
        constraint with it. */
  if not v_snap.col_shops_action then
    alter table public.shops drop column if exists action;
  end if;
  if not v_snap.col_products_action then
    alter table public.products drop column if exists action;
  end if;

  /* 5. the snapshot itself: once it has been used it is spent, so a second run stops instead
        of pretending to roll back something that is already back */
  drop table public.shop_action_rollback;
end $do$;

commit;
