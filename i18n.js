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
      'toast.added': 'اتضاف للسلة', 'toast.addedBook': 'اتضاف للحجز',
      'shop.searchUnits': 'دور على وحدة',
      'form.notesPhBk': 'وقت مناسب؟ ملاحظات على الحجز؟', 'form.notesPhOrder': 'وقت مناسب؟ ملاحظات على الطلب؟',
      'rt.pickDates': 'اختار تاريخ الاستلام والتسليم عشان تشوف المتاح', 'rt.badRange': 'تاريخ التسليم لازم يكون بعد الاستلام',
      'rt.from': 'الاستلام', 'rt.to': 'التسليم', 'rt.pick': 'اختار التواريخ', 'rt.badDate': 'تاريخ غلط',
      'rt.min': 'أقل مدة', 'rt.bookedOn': 'محجوز', 'rt.avail': 'متاح', 'rt.book': 'احجز', 'rt.booked': 'محجوز',
      'rt.unavail': 'مش متاح', 'rt.pickAvail': 'اختار تواريخ متاحة', 'rt.bookedNear': 'محجوز قريب:',

      'demo.b': 'نموذج تجريبي', 'demo.t': 'ده محل للعرض، الطلبات هنا للتجربة ومش بتوصل لحد',
      'svc.q': 'هتطلب إزاي؟', 'svc.take': 'تيك أواي', 'svc.in': 'في المحل', 'svc.table': 'رقم الترابيزة',
      'cart.view': 'عرض السلة', 'cart.book': 'عرض الحجز', 'cart.empty': 'تفريغ السلة',
      'cart.items': 'عدد القطع', 'cart.total': 'الإجمالي', 'cart.send': 'اطلب أوردر',
      'cart.back': 'رجوع', 'add': 'أضف للسلة', 'soldout': 'خلص دلوقتي',
      'checkout.delivery': 'توصيل للعنوان', 'checkout.pickup': 'استلام من المحل',
      'checkout.confirm': 'تأكيد الطلب', 'cod.extra': 'زيادة الدفع عند الاستلام',
      'ship.left': 'باقي', 'ship.free': 'وتوصيلك مجاني', 'ship.done': 'توصيلك مجاني ✓',
      'contact': 'تواصل معنا', 'builtWith': 'اتعمل بـ',
      'book': 'احجز', 'addShort': 'أضف', 'cart.clear': 'تفريغ', 'cart.clearCart': 'تفريغ السلة', 'cart.clearBook': 'تفريغ الحجز', 'sheet.services': 'عدد الخدمات',
      'form.required': 'الحقول اللي عليها * مطلوبة.', 'form.mode': 'طريقة الاستلام', 'form.pay': 'طريقة الدفع',
      'form.area': 'المنطقة', 'form.addrPh': 'الشارع، رقم العمارة، الدور، وأقرب علامة',
      'form.useLoc': 'استخدم موقعي الحالي', 'form.locNote': 'لو استخدمت موقعك هنكتب أقرب عنوان ليه، وتقدر تعدّله قبل التأكيد.',
      'pay.cod': 'عند الاستلام +', 'pay.transfer': 'تحويل أو محفظة', 'pay.codNote': 'الزيادة دي بتتحسب على الدفع عند الاستلام بس.',
      'coupon.code': 'كود الخصم (اختياري)', 'coupon.apply': 'تطبيق', 'coupon.hint': 'لو معاك كود خصم اكتبه هنا', 'cancel': 'إلغاء',
      'done.booked': 'تم استلام حجزك', 'done.placed': 'تم استلام طلبك', 'done.bookNo': 'رقم الحجز', 'done.orderNo': 'رقم الطلب',
      'done.pickup': 'الاستلام من المحل', 'done.deliverTo': 'التوصيل على:', 'done.willCall': 'هنكلمك على', 'done.track': 'تابع طلبك',
      'err.name': 'اكتب اسمك', 'err.phone': 'اكتب رقم موبايل صح', 'err.gone': 'حاجة في السلة مش متاحة دلوقتي — شيلناها',
      'err.closed': 'المحل مقفول مؤقتًا — جرب تاني بعدين', 'err.closed2': 'المحل مقفول مؤقتًا — مش بناخد طلبات دلوقتي',
      'err.sold': 'المنتج ده خلص دلوقتي — جرب حاجة تانية', 'err.send': 'مش عارفين نبعت، جرب تاني',
      'err.area': 'اختار منطقة التوصيل من القايمة', 'err.coupon': 'كود الخصم مش صح أو مش ساري — شيله وجرب تاني',
      'err.changed': 'حاجة في السلة اتغيرت عند المحل — بنحدث القايمة، جرب تاني',
      'done.ok': 'تمام', 'checkout.confirmBook': 'تأكيد الحجز',
            'bk.titleForm': 'بيانات الحجز', 'bk.titleDone': 'تم الحجز', 'bk.titlePick': 'اختار ميعادك',
      'bk.doneH': 'تم استلام حجزك', 'bk.code': 'رقم الحجز', 'bk.callBefore': 'هنكلمك على', 'bk.callAfter': 'للتأكيد.',
      'bk.wa': 'ابعته واتساب للمحل', 'bk.waMsg': 'حجز رقم {code} من {shop}', 'bk.waAt': 'الساعة',
      'bk.notesAria': 'ملاحظات', 'bk.notesPh': 'أي حاجة تحب تقولها للمحل',
      'bk.confirm': 'تأكيد الحجز', 'bk.changeTime': 'تغيير الميعاد', 'bk.change': 'تغيير', 'bk.saving': 'بنحجز...',
      'bk.chosenSvc': 'الخدمة المختارة', 'bk.pickSvc': 'الخدمات (اختار واحدة أو أكتر)',
      'bk.svcOne': 'خدمة', 'bk.svcMany': 'خدمات', 'bk.pickSvcFirst': 'اختار خدمة الأول',
      'bk.day': 'اليوم', 'bk.closed': 'مقفول', 'bk.staff': 'الموظف', 'bk.anyStaff': 'أي حد متاح', 'bk.slot': 'الميعاد',
      'bk.pickForSlots': 'اختار خدمة عشان تشوف المواعيد.', 'bk.noSlots': 'مفيش مواعيد فاضية اليوم ده. جرّب يوم تاني.',
      'bk.next': 'متابعة', 'bk.pickSlotBtn': 'اختار ميعاد',
      'bk.sumSvc': 'الخدمات', 'bk.sumSlot': 'الميعاد', 'bk.sumDur': 'المدة', 'bk.sumPickSlot': 'اختار الميعاد',
      'bk.errFull': 'الميعاد ده اتحجز، اختار ميعاد تاني', 'bk.errBusy': 'محاولات كتير، استنى شوية وجرب تاني',
      'bk.errPast': 'الميعاد فات، اختار ميعاد جديد', 'bk.errFar': 'الميعاد ده بعيد، اختار يوم أقرب',
      'bk.errClosed': 'المحل مقفول في الميعاد ده، اختار يوم أو وقت تاني', 'bk.errSlot': 'الميعاد مش متاح، اختار تاني',
      'bk.errGen': 'مش عارفين نحجز، جرب تاني',
            'done.fee': 'منها {x} توصيل', 'discount': 'خصم',
      'msg.booking': 'حجز رقم {code} من {shop}', 'msg.order': 'طلب رقم {code} من {shop}',
      'msg.pickup': 'الاستلام من المحل', 'msg.addr': 'العنوان: {x}', 'msg.total': 'الإجمالي: {x}',
      'msg.from': 'من', 'msg.to': 'إلى',
            'cart.emptyOrder': 'السلة فاضية', 'cart.emptyBook': 'لسه مفيش حاجة في الحجز', 'cart.pickMenu': 'اختار من القائمة',
      'cart.unitPrice': 'سعر القطعة', 'cart.lineTotal': 'الإجمالي', 'cart.delivery': 'التوصيل',
      'cart.minOrder': 'الأصناف {c} — ناقصك {b} للحد الأدنى {a}',
      'qty.minus': 'نقص', 'qty.plus': 'زود',
      'pickup.fromShop': 'الاستلام من المحل: ', 'pickup.note': 'هنكلمك لتأكيد الاستلام من المحل.',
      'when.pickup': 'وقت الاستلام', 'when.delivery': 'وقت التوصيل', 'when.aria': 'وقت الطلب', 'when.asap': 'في أقرب وقت',
      'coupon.ph': 'كود الخصم', 'coupon.applied': 'الكود اشتغل: خصم {x}',
      'coupon.min': 'الكود ده للطلبات من {x} وأكتر', 'coupon.bad': 'الكود مش صح أو مش ساري', 'coupon.applyBtn': 'تطبيق',
      'form.name': 'الاسم', 'form.phone': 'الموبايل', 'form.notes': 'ملاحظات (اختياري)'
    },
    en: {
      'shop.browse': 'Browse products', 'shop.services': 'See services', 'shop.units': 'See units',
      'shop.search': 'Search products', 'shop.searchSvc': 'Search services',
      'shop.sort': 'Sort', 'shop.sortLow': 'Lowest price', 'shop.sortHigh': 'Highest price',
      'shop.hours': 'Opening hours', 'shop.address': 'Address', 'cat.all': 'All',
      'toast.added': 'Added to cart', 'toast.addedBook': 'Added to booking',
      'shop.searchUnits': 'Search units',
      'form.notesPhBk': 'Good time to call? Notes on the booking', 'form.notesPhOrder': 'Good time to call? Notes on the order',
      'rt.pickDates': 'Pick pickup and return dates to see availability', 'rt.badRange': 'Return date must be after pickup',
      'rt.from': 'Pickup', 'rt.to': 'Return', 'rt.pick': 'Pick dates', 'rt.badDate': 'Wrong date',
      'rt.min': 'Minimum', 'rt.bookedOn': 'Booked', 'rt.avail': 'Available', 'rt.book': 'Book', 'rt.booked': 'Booked',
      'rt.unavail': 'Unavailable', 'rt.pickAvail': 'Pick available dates', 'rt.bookedNear': 'Booked nearby:',

      'demo.b': 'Demo shop', 'demo.t': 'A sample store, orders here are for testing and reach no one',
      'svc.q': 'How are you ordering?', 'svc.take': 'Takeaway', 'svc.in': 'Dine in', 'svc.table': 'Table number',
      'cart.view': 'View cart', 'cart.book': 'View booking', 'cart.empty': 'Empty cart',
      'cart.items': 'Items', 'cart.total': 'Total', 'cart.send': 'Place order',
      'cart.back': 'Back', 'add': 'Add to cart', 'soldout': 'Sold out',
      'checkout.delivery': 'Deliver to address', 'checkout.pickup': 'Pick up from shop',
      'checkout.confirm': 'Confirm order', 'cod.extra': 'Cash on delivery fee',
      'ship.left': 'Only', 'ship.free': 'away from free delivery', 'ship.done': 'Free delivery ✓',
      'contact': 'Contact us', 'builtWith': 'Made with',
      'book': 'Book now', 'addShort': 'Add', 'cart.clear': 'Empty', 'cart.clearCart': 'Clear cart', 'cart.clearBook': 'Empty booking', 'sheet.services': 'Services',
      'form.required': 'Fields marked * are required.', 'form.mode': 'Delivery method', 'form.pay': 'Payment method',
      'form.area': 'Area', 'form.addrPh': 'Street, building number, floor, and a nearby landmark',
      'form.useLoc': 'Use my current location', 'form.locNote': 'We will write the nearest address to your location; you can edit it before confirming.',
      'pay.cod': 'Cash on delivery +', 'pay.transfer': 'Transfer or wallet', 'pay.codNote': 'This fee applies to cash on delivery only.',
      'coupon.code': 'Discount code (optional)', 'coupon.apply': 'Apply', 'coupon.hint': 'Type your discount code here', 'cancel': 'Cancel',
      'done.booked': 'Your booking is confirmed', 'done.placed': 'Your order is confirmed', 'done.bookNo': 'Booking number', 'done.orderNo': 'Order number',
      'done.pickup': 'Pick up from the shop', 'done.deliverTo': 'Delivering to', 'done.willCall': 'We will call you on', 'done.track': 'Track your order',
      'err.name': 'Please write your name', 'err.phone': 'Please write a valid mobile number', 'err.gone': 'An item is no longer available — we removed it',
      'err.closed': 'The shop is closed right now — try again later', 'err.closed2': 'The shop is closed — we are not taking orders right now',
      'err.sold': 'That item just sold out — try something else', 'err.send': 'We could not send it, please try again',
      'err.area': 'Choose your delivery area from the list', 'err.coupon': 'That discount code is not valid — remove it and try again',
      'err.changed': 'Something in your cart changed at the shop — we are refreshing the menu, try again',
      'done.ok': 'Done', 'checkout.confirmBook': 'Confirm booking',
            'bk.titleForm': 'Your details', 'bk.titleDone': 'Booked', 'bk.titlePick': 'Pick your time',
      'bk.doneH': 'Booking received', 'bk.code': 'Booking number', 'bk.callBefore': "We'll call you on", 'bk.callAfter': 'to confirm.',
      'bk.wa': 'Send it to the shop on WhatsApp', 'bk.waMsg': 'Booking {code} from {shop}', 'bk.waAt': 'at',
      'bk.notesAria': 'Notes', 'bk.notesPh': 'Anything you want the shop to know',
      'bk.confirm': 'Confirm booking', 'bk.changeTime': 'Change time', 'bk.change': 'Change', 'bk.saving': 'Booking...',
      'bk.chosenSvc': 'Selected service', 'bk.pickSvc': 'Services (pick one or more)',
      'bk.svcOne': 'service', 'bk.svcMany': 'services', 'bk.pickSvcFirst': 'Pick a service first',
      'bk.day': 'Day', 'bk.closed': 'Closed', 'bk.staff': 'Staff', 'bk.anyStaff': 'Anyone available', 'bk.slot': 'Time',
      'bk.pickForSlots': 'Pick a service to see the times.', 'bk.noSlots': 'No free times that day. Try another day.',
      'bk.next': 'Continue', 'bk.pickSlotBtn': 'Pick a time',
      'bk.sumSvc': 'Services', 'bk.sumSlot': 'Time', 'bk.sumDur': 'Duration', 'bk.sumPickSlot': 'Pick a time',
      'bk.errFull': 'That time was just taken, pick another one', 'bk.errBusy': 'Too many tries, wait a moment and retry',
      'bk.errPast': 'That time has passed, pick a new one', 'bk.errFar': 'That time is too far ahead, pick a nearer day',
      'bk.errClosed': 'The shop is closed at that time, pick another day or time', 'bk.errSlot': 'That time is not available, pick another',
      'bk.errGen': "We couldn't book it, try again",
            'done.fee': '{x} of that is delivery', 'discount': 'Discount',
      'msg.booking': 'Booking {code} from {shop}', 'msg.order': 'Order {code} from {shop}',
      'msg.pickup': 'Pickup from the shop', 'msg.addr': 'Address: {x}', 'msg.total': 'Total: {x}',
      'msg.from': 'from', 'msg.to': 'to',
            'cart.emptyOrder': 'Your cart is empty', 'cart.emptyBook': 'Nothing in the booking yet', 'cart.pickMenu': 'Pick from the menu',
      'cart.unitPrice': 'Unit price', 'cart.lineTotal': 'Total', 'cart.delivery': 'Delivery',
      'cart.minOrder': 'Items {c} - {b} to go to reach the {a} minimum',
      'qty.minus': 'Decrease quantity', 'qty.plus': 'Increase quantity',
      'pickup.fromShop': 'Pick up from the shop: ', 'pickup.note': "We'll call you to confirm pickup from the shop.",
      'when.pickup': 'Pickup time', 'when.delivery': 'Delivery time', 'when.aria': 'Order time', 'when.asap': 'As soon as possible',
      'coupon.ph': 'Discount code', 'coupon.applied': 'Code applied: {x} off',
      'coupon.min': 'That code needs an order of {x} or more', 'coupon.bad': 'That code is wrong or expired', 'coupon.applyBtn': 'Apply',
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
