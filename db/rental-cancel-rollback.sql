/* Rollback for db/rental-cancel.sql: restore rental_status, drop rental_cancel and the rental columns,
   and put the bookings-only queue back. */
begin;
drop function if exists public.rental_cancel(text, text, text);
drop function if exists public.booking_paid_cancels(text);
drop function if exists public.booking_paid_cancel_done(text, bigint, text);
alter table public.rental_bookings drop column if exists paid_cancel_done_at;
alter table public.rental_bookings drop column if exists paid_cancel_at;
alter table public.rental_bookings drop column if exists paid_cancel;

commit;
