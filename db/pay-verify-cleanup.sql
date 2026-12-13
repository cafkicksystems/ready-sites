-- The rejection reason is part of the call the dashboard makes, and the copy
-- without it made the database API refuse a caller that left the reason out.
drop function if exists public.order_pay_verify(text,bigint,boolean);
