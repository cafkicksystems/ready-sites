-- Order snapshot, part two: what the customer chose to pay, and the item photo.
-- Additive: adds no columns (orders.pay_method, orders.pay_state and products.image all exist),
-- only rewrites the order_create family so the row it creates already carries them.
-- pay_state 'chosen' means "the customer picked this at checkout"; it is not 'awaiting', so the
-- proof flow and the owner's receipt buttons behave exactly as before.
-- The definitions this replaces are in db/live-functions-snapshot.sql; restoring is a copy back.
rollback;
begin;

do $mig$
declare r record; d text; n text; touched text[] := '{}'; seen int := 0;
begin
  for r in
    select p.proname, pg_get_functiondef(p.oid) as def
      from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
     where ns.nspname = 'public'
       and p.proname in ('order_create','order_create_checked','order_create_ungated',
                         'order_create_checked_ungated','order_create_core','order_create_checked_core')
  loop
    d := r.def;
    seen := seen + 1;
    if position('rs-order-snapshot' in d) > 0 then raise notice '% already patched', r.proname; continue; end if;
    if position('insert into orders(' in d) = 0 then raise notice '% delegates, nothing to patch', r.proname; continue; end if;
    if position('returning id into v_id;' in d) = 0 then raise exception 'order snapshot: % has no returning clause', r.proname; end if;

    n := replace(d, '''variant'',v.vname,''name_en''', '''variant'',v.vname,''image'',p.image,''name_en''');
    n := replace(n, 'returning id into v_id;',
      'returning id into v_id;' || chr(10) ||
      '  /*rs-order-snapshot*/ update orders set pay_method = left(lower(coalesce(p_pay_method,''cash'')),20), pay_state = ''chosen'' where id = v_id;');

    if position('''image'',p.image' in n) = 0 then raise exception 'order snapshot: item photo patch failed in %', r.proname; end if;
    if position('rs-order-snapshot' in n) = 0 then raise exception 'order snapshot: pay patch failed in %', r.proname; end if;
    execute n;
    touched := touched || r.proname;
  end loop;
  if seen = 0 then raise exception 'order snapshot: no order_create function found'; end if;
  if coalesce(array_length(touched,1),0) = 0 then raise notice 'order snapshot: already patched, nothing to do'; end if;
  raise notice 'order snapshot patched: %', array_to_string(touched, ', ');
end $mig$;

commit;
