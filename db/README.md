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

## Paid default change (14 Dec 2026, 8d2d757 and f651861)

`bookings.paid` and `rental_bookings.paid` defaulted to TRUE until 14 Dec 2026
12:44 UTC, so every row created before that carried `paid = true` whether or not
money was taken. A default change does not rewrite existing rows, so the rows
created before it had to be counted rather than assumed.

Counted against the live database on 14 Dec 2026, 3:13pm EET (cutoff
`created_at < '2026-12-14 12:44:00+00'`):

| table | rows before cutoff | paid = true | of those cancelled | paid = null | paid = false |
|---|---|---|---|---|---|
| bookings | 0 | 0 | 0 | 0 | 0 |
| rental_bookings | 0 | 0 | 0 | 0 | 0 |

Both tables were empty at the time of the check (0 rows in total), so no backfill
was needed and no customer was being told he had paid when he had not.

The query, for the next person:

```sql
select count(*) as total,
       count(*) filter (where paid is true) as paid_true,
       count(*) filter (where paid is true and status = 'cancelled') as paid_true_cancelled,
       count(*) filter (where paid is null) as paid_null,
       count(*) filter (where paid is false) as paid_false
  from bookings          -- and the same against rental_bookings
 where created_at < '2026-12-14 12:44:00+00';
```
