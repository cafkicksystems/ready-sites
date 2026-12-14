-- مش مسجّل ≠ متدفع: الحجز كان بيتسجل «مدفوع» من لحظة إنشائه (default true)،
-- فعميل ملغي كان بيقرا على صفحته إنه دفع وإن المحل مدين له، والمحصّل كان بيتضخم.
-- الدفع بيتسجل لما صاحب المحل يعلّم «تم» (booking_status) أو بضغطة «مدفوع ✓».
alter table bookings alter column paid set default false;
alter table rental_bookings alter column paid set default false;
