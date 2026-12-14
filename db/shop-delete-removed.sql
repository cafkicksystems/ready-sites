-- shop_delete كانت `select false;` من غير أي شغل: مسار ميت بيوعد بالفشل ولا بيعمل حاجة.
-- الشاشة بتستخدم shop_erase_begin + shop_erase_finish، ومحدش بينادي shop_delete، فبيتشال
-- عشان محدش يبني عليه ولا يفضل يدوس زرار بيرجع false.
drop function if exists public.shop_delete(text, text);
