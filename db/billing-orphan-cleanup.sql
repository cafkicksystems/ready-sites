/* الصور اليتيمة: الـWorker بيرفع الصورة بتوكن صاحب المحل، ولو الطلب اترفض
   (نفس الصورة أو نفس المرجع) بيحاول يشيلها بنفس التوكن. سياسة الحذف الوحيدة
   على دلو billing كانت للأدمن، فالحذف بيترفض والصورة بتفضل في الدلو ومحدش
   غير الأدمن يقدر يشيلها.

   التصليح: سياسة حذف لصاحب المحل، والشرط في دالة SECURITY DEFINER — نفس درس
   السياسات اللي فاتت: مفيش قراءة مباشرة لجدول من جوه سياسة.

   الحدود: بيمسح بس الصورة اللي مش مربوطة بأي صف دفع خالص. أي صف دفع
   (proof_path) بيحمي صورته مهما كانت حالته — حتى المرفوض، لأن الإيصال دليل. */
begin;

create or replace function public.billing_object_deletable(p_bucket text, p_name text)
returns boolean language sql stable security definer set search_path to 'public' as $fn$
  select
    /* (١) الدلو الصح */
    coalesce(p_bucket, '') = 'billing'
    /* (٢) والصورة جوه مجلد محل يملكه اللي بيحذف */
    and exists (select 1 from shops
                 where slug = split_part(coalesce(p_name, ''), '/', 1)
                   and owner_user = auth.uid())
    /* (٣) ومش مربوطة بأي صف دفع — أي حالة بتحمي الإيصال */
    and not exists (select 1 from shop_payments where proof_path = p_name);
$fn$;
revoke all on function public.billing_object_deletable(text,text) from public, anon;
grant execute on function public.billing_object_deletable(text,text) to authenticated;

drop policy if exists billing_delete_own_shop on storage.objects;
create policy billing_delete_own_shop on storage.objects for delete to authenticated
using (public.billing_object_deletable(bucket_id, storage.objects.name));

commit;
