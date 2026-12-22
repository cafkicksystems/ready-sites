/* دلو الفواتير (billing) كان بيقرا public.shops على طول من غير أي دالة.
   الدور authenticated مالوش أي صلاحية على public.shops — كل قراءات المحلات
   بتمرّ بدوال SECURITY DEFINER — فكل السياسات اللي بتلمس الجدول ده بترجع
   permission denied for table shops. النتيجة في الإنتاج: أول رفع إيصال على
   /renew بيرجع 403 قبل ما صف الدفع يتكتب، يعني مفيش صاحب محل يقدر يبعت إثبات
   تحويل خالص.

   الحل: ملكية المحل بتتأكد في دالة SECURITY DEFINER موجودة بالفعل (shop_owns_folder)
   والسياسة بتناديها بدل ما تقرا الجدول. مفيش أي توسيع صلاحيات على public.shops، والدور authenticated بيفضل
   ممنوع منه زي ما هو. */
begin;

/* (١) مفيش دالة جديدة: shop_owns_folder موجودة، SECURITY DEFINER، search_path
   مثبّت على public، وممنوعة عن public وanon وممنوحة لـauthenticated — وجسمها
   بالظبط نفس الفحص المطلوب: slug = الجزء الأول من المسار، وowner_user = auth.uid(). */

/* (٢) الرفع: بيتقبل بس لو أول جزء من المسار محل يملكه اللي بيرفع.
   المسار نفسه مش دليل — اللي بيحدده العميل، والسياسة بتتحقق منه في السيرفر. */
drop policy if exists billing_insert_own_shop on storage.objects;
create policy billing_insert_own_shop on storage.objects for insert to authenticated
with check (
  bucket_id = 'billing'
  and public.shop_owns_folder(split_part(storage.objects.name, '/', 1))
  and lower(storage.extension(storage.objects.name)) in ('jpg','jpeg','png','webp')
);

/* (٣) القراءة: صاحب المحل بيقرا مجلده، والأدمن بيقرا الكل. نفس الدالة. */
drop policy if exists billing_read on storage.objects;
create policy billing_read on storage.objects for select to authenticated
using (
  bucket_id = 'billing' and (
    public.is_platform_admin()
    or public.shop_owns_folder(split_part(storage.objects.name, '/', 1))
  )
);

commit;
