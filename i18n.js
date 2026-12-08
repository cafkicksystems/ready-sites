/* قاموس نصوص المتجر. العربي هو الأصل والإنجليزي ترجمة، والمفتاح الناقص بيرجع للعربي
   عشان صفحة إنجليزي ما تطلعش فاضية في نص. الحاجات بتاعة صاحب المحل (اسم المحل،
   المنتجات، العناوين) مش هنا ومش بتترجم. */
(function () {
  var DICT = {
    ar: {
      'shop.browse': 'تصفح المنتجات', 'shop.services': 'شوف الخدمات', 'shop.units': 'شوف الوحدات',
      'shop.search': 'دور على منتج', 'shop.searchSvc': 'دور على خدمة',
      'shop.sort': 'الترتيب', 'shop.sortLow': 'الأقل سعر', 'shop.sortHigh': 'الأعلى سعر',
      'shop.hours': 'مواعيد العمل', 'shop.address': 'العنوان', 'cat.all': 'الكل',
      'svc.q': 'هتطلب إزاي؟', 'svc.take': 'تيك أواي', 'svc.in': 'في المحل', 'svc.table': 'رقم الترابيزة',
      'cart.view': 'عرض السلة', 'cart.book': 'عرض الحجز', 'cart.empty': 'تفريغ السلة',
      'cart.items': 'عدد القطع', 'cart.total': 'الإجمالي', 'cart.send': 'اطلب أوردر',
      'cart.back': 'رجوع', 'add': 'أضف للسلة', 'soldout': 'خلص دلوقتي',
      'checkout.delivery': 'توصيل للعنوان', 'checkout.pickup': 'استلام من المحل',
      'checkout.confirm': 'تأكيد الطلب', 'cod.extra': 'زيادة الدفع عند الاستلام',
      'ship.left': 'باقي', 'ship.free': 'وتوصيلك مجاني', 'ship.done': 'توصيلك مجاني ✓',
      'form.name': 'الاسم', 'form.phone': 'الموبايل', 'form.notes': 'ملاحظات (اختياري)'
    },
    en: {
      'shop.browse': 'Browse products', 'shop.services': 'See services', 'shop.units': 'See units',
      'shop.search': 'Search products', 'shop.searchSvc': 'Search services',
      'shop.sort': 'Sort', 'shop.sortLow': 'Lowest price', 'shop.sortHigh': 'Highest price',
      'shop.hours': 'Opening hours', 'shop.address': 'Address', 'cat.all': 'All',
      'svc.q': 'How are you ordering?', 'svc.take': 'Takeaway', 'svc.in': 'Dine in', 'svc.table': 'Table number',
      'cart.view': 'View cart', 'cart.book': 'View booking', 'cart.empty': 'Empty cart',
      'cart.items': 'Items', 'cart.total': 'Total', 'cart.send': 'Place order',
      'cart.back': 'Back', 'add': 'Add to cart', 'soldout': 'Sold out',
      'checkout.delivery': 'Deliver to address', 'checkout.pickup': 'Pick up from shop',
      'checkout.confirm': 'Confirm order', 'cod.extra': 'Cash on delivery fee',
      'ship.left': 'Only', 'ship.free': 'away from free delivery', 'ship.done': 'Free delivery ✓',
      'form.name': 'Name', 'form.phone': 'Mobile', 'form.notes': 'Notes (optional)'
    }
  };
  var lang = 'ar';
  window.RS_DICT = DICT;
  window.RS_LANG = function () { return lang; };
  window.RS_T = function (key) {
    var d = DICT[lang] || DICT.ar;
    if (d && d[key] != null) return d[key];
    return DICT.ar[key] != null ? DICT.ar[key] : key;
  };
  /* العربي هو الافتراضي، والإنجليزي بيقلب الصفحة LTR */
  window.RS_setLang = function (l) {
    lang = (l === 'en') ? 'en' : 'ar';
    if (typeof document !== 'undefined' && document.documentElement) {
      document.documentElement.lang = lang;
      document.documentElement.dir = (lang === 'en') ? 'ltr' : 'rtl';
    }
    return lang;
  };
})();
