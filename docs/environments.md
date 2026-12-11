# Preview and production share one Supabase project

Status: noted for the roadmap, not built. Owner decision pending; nothing here is scheduled.

## The situation

Every Cloudflare Pages deployment (production `readysites-eg.pages.dev`, the `preview-tpl` branch
preview, and `preview-start`) talks to the same Supabase project. So a test shop created while
checking a feature, and any migration run while building one, land in the same database the real
shops live in. That is harmless while the only shops are ownerless demos. It stops being harmless
the first time a paying client's shop is on there: a preview experiment can then change or delete
something a customer depends on.

## What separating them takes

1. A second Supabase project (free tier covers this) for preview only.
2. Run the `db/*.sql` files against it in their recorded order, then `db/live-functions-snapshot.sql`
   to confirm the function bodies match what production has.
3. Point the two preview Pages projects at it: `SUPABASE_URL`, the anon key, and the service-role key
   used by the functions. Production keeps its own values. No code change, environment only.
4. A small seed script that creates the demo shops in the fresh project, so previews still have
   something to show. The demos are currently rows in the shared database, not fixtures in the repo,
   so this is the piece that does not exist yet.
5. Re-check the two functions that touch outside systems on the new project: `/api/push-notify`
   (VAPID variable per project) and receipt upload storage.

## Cost and risk

Free tier, one environment-variable change per Pages project, one migration replay, and one seed
script to write. The risk it removes: preview work can no longer reach a real shop's rows.
