# Database changes

Order of operations, standing:

1. **Dump first.** Before touching any function in the live database, take a fresh
   definition dump and commit it:

   ```
   python3 - <<'PY'
   from pathlib import Path
   import psycopg2
   # ... connect with the postgres pooler credentials ...
   q.execute("""select p.oid::regprocedure::text, pg_get_functiondef(p.oid)
                  from pg_proc p join pg_namespace n on n.oid=p.pronamespace
                 where n.nspname='public' and p.prokind='f' order by 1""")
   PY
   ```

   `live-functions-2026-12-14.sql` is one such dump (all 143 functions).

2. **Read the function you are about to change from that dump**, copy its text into a
   new `db/<change>.sql`, and edit only the line you mean. `create or replace` the
   edited copy. Never retype a body from memory: on 14 Dec a retyped `booking_status`
   silently dropped its advisory lock, its per-staff conflict check, the `why`/`free`
   answer fields and its narrower trigger condition.

3. **Recovery, if a function is lost or overwritten.** `pg_stat_statements` keeps the
   text of executed statements, including full `CREATE OR REPLACE FUNCTION` bodies:

   ```sql
   select query from pg_stat_statements
    where query ilike '%function public.<name>%' order by length(query) desc;
   ```

   That is how `booking_status` was restored verbatim (`booking-status-restore.sql`,
   original text plus exactly one changed line).

4. **Prove the behaviour against the database**, reading rows back after each call,
   and include the refusal paths (capacity, staff conflicts) as well as the happy path.

5. **Push.** A local commit is lost when a workspace resets; `git push` to `main` is
   the only thing that keeps it.
