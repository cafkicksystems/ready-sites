-- أقصى عدد استخدامات: ٠ معناها من غير حد، والأرقام السالبة والحروف تترفض بدل ما تتحفظ
-- additive: نفس الدالة، وقيمة ٠ كانت بتتحول لاستخدام واحد؛ دلوقتي بقت زي الخانة الفاضية.
do $do$
declare d text;
begin
  select pg_get_functiondef(p.oid) into d
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where p.proname = 'coupon_save' and n.nspname = 'public';
  if d is null then raise exception 'coupon_save not found'; end if;
  if d not like '%v_max_raw%' then
    if d not like '%greatest((p->>''max_uses'')::int,1)%' then
      raise exception 'coupon_save max_uses pattern not found';
    end if;
    d := replace(d,
      'v_max := case when coalesce(p->>''max_uses'','''') = '''' then null else greatest((p->>''max_uses'')::int,1) end;',
      'if btrim(coalesce(p->>''max_uses'','''')) <> '''' and btrim(p->>''max_uses'') !~ ''^[0-9]+$'' then return jsonb_build_object(''ok'',false,''error'',''uses''); end if;' || chr(10) ||
      '  v_max := case when btrim(coalesce(p->>''max_uses'','''')) = '''' then null when (p->>''max_uses'')::int = 0 then null else (p->>''max_uses'')::int end;');
    if d not like '%error'',''uses''%' then raise exception 'coupon_save uses patch failed'; end if;
    execute d;
  end if;
end $do$;
