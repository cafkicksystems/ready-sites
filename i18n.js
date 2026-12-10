/* قاموس نصوص المتجر. العربي هو الأصل والإنجليزي ترجمة، والمفتاح الناقص بيرجع للعربي
   عشان صفحة إنجليزي ما تطلعش فاضية في نص. الحاجات بتاعة صاحب المحل (اسم المحل،
   المنتجات، العناوين) مش هنا ومش بتترجم. */
(function () {
  var DICT = {
    ar: {
      'cart.titleOrder': "طلبك", 'cart.titleBook': "حجزك", 'cart.formOrder': "بيانات الطلب", 'cart.formBook': "بيانات الحجز", 'cart.doneOrder': "تم الطلب", 'cart.doneBook': "تم الحجز",
      'cart.aria': "عرض السلة", 'cart.btnAria': "السلة", 'close.aria': "إغلاق", 'err.grid': "مش قادرين نجيب منتجات المحل دلوقتي", 'retry': "جرّب تاني", 'trying': "بنحاول...", 'err.deadTitle': "مش قادرين نفتح المحل", 'err.deadH': "مش قادرين نفتح المحل دلوقتي", 'err.deadP': "النت فصل أو السيرفر اتأخر. المحل موجود، جرّب تاني.", 'back.home': "للرئيسية", 'err.nfTitle': "الموقع مش موجود", 'err.nfDesc': "الصفحة مش موجودة.", 'err.nfSub': "اتأكد إن اللينك صح، أو كلّم صاحب المحل.", 'contact.call': "اتصل بنا", 'gate.off': "الطلب أونلاين مش متاح دلوقتي — تقدر تشوف الأصناف والأسعار زي ما هي.", 'closed.t': "المحل مقفول مؤقتًا", 'closed.p': "مش بناخد طلبات دلوقتي", 'closed.open': "بنفتح", 'wa.orderAria': "اطلب على واتساب", 'wa.name': "واتساب", 'gal.title': "صور المحل", 'search.aria': "بحث", 'sort.aria': "ترتيب", 'rvw.title': "تقييمات العملاء", 'cross.title': "بيتباع معاه", 'cross.add': "أضف", 'rvw.avgTitle': "متوسط التقييم من ٥", 'rvw.count': "تقييم", 'rvw.countOne': "تقييم", 'rvw.countTwo': "تقييمان", 'rvw.countFew': "تقييمات", 'rvw.countMany': "تقييماً", 'rvw.anon': "عميل", 'sold': "خلص", 'choose': "اختار", 'vrs.aria': "اختار الخيار", 'empty.search': "مفيش نتيجة للبحث ده", 'empty.cat': "مفيش منتجات هنا لسه", 'sending': "بنبعت...", 'addr.detail': "اكتب العنوان بالتفصيل: الشارع ورقم العمارة", 'when.early': "الوقت ده قريب أوي — أقرب ميعاد بعد ", 'when.earlyUnit': " دقيقة", 'when.far': "اختار وقت أقرب من أسبوع", 'coupon.min': "كود الخصم للطلبات من ", 'coupon.minUp': " وأكتر", 'mode.unavail': "الطريقة دي مش متاحة في المحل ده — جرّب التوصيل أو الاستلام", 'sold.toast': "خلص: ", 'sold.something': "حاجة في السلة", 'sold.toastEnd': " — شيلهم من السلة وجرب تاني", 'listSep': "، ", 'min.toast': "الحد الأدنى للطلب ", 'min.toastShort': " — ناقصك ", 'social.facebook': "فيسبوك", 'social.instagram': "إنستجرام", 'social.tiktok': "تيك توك", 'social.x': "إكس", 'social.youtube': "يوتيوب",
      'shop.browse': 'تصفح المنتجات', 'shop.services': 'شوف الخدمات', 'shop.units': 'شوف الوحدات', 'shop.call': 'اتصل',
      'shop.search': 'دور على منتج', 'shop.searchSvc': 'دور على خدمة',
      'shop.sort': 'الترتيب', 'shop.sortLow': 'الأقل سعر', 'shop.sortHigh': 'الأعلى سعر',
      'shop.hours': 'مواعيد العمل', 'shop.address': 'العنوان', 'cat.all': 'الكل',
      'toast.added': 'اتضاف للسلة', 'toast.addedBook': 'اتضاف للحجز',
      'shop.searchUnits': 'دور على وحدة',
      'form.notesPhBk': 'وقت مناسب؟ ملاحظات على الحجز؟', 'form.notesPhOrder': 'وقت مناسب؟ ملاحظات على الطلب؟',
      'rt.pickDates': 'اختار تاريخ الاستلام والتسليم عشان تشوف المتاح', 'rt.badRange': 'تاريخ التسليم لازم يكون بعد الاستلام',
      'rt.from': 'الاستلام', 'rt.to': 'التسليم', 'rt.pick': 'اختار التواريخ', 'rt.badDate': 'تاريخ غلط',
      'rt.min': 'أقل مدة', 'rt.bookedOn': 'محجوز', 'rt.avail': 'متاح', 'rt.book': 'احجز', 'rt.booked': 'محجوز',
      'rt.unavail': 'مش متاح', 'rt.pickAvail': 'اختار تواريخ متاحة', 'rt.minPick': 'اخترت {u} والحد الأدنى {m}', 'rt.pickDates': 'اختار التواريخ', 'rt.bookedNear': 'محجوز قريب:',

      'demo.b': 'نموذج تجريبي', 'demo.t': 'ده محل للعرض، الطلبات هنا للتجربة ومش بتوصل لحد',
      'svc.q': 'هتطلب إزاي؟', 'svc.take': 'تيك أواي', 'svc.in': 'في المحل', 'svc.table': 'رقم الترابيزة', 'svc.opt': 'اختياري',
      'menu.bar': 'اطلب على واتساب', 'menu.ask': 'عايز أطلب من', 'menu.take': 'تيك أواي', 'menu.dine': 'قاعد في المحل', 'menu.table': 'ترابيزة',
      'menu.takes': 'الطلب بياخد حوالي', 'menu.prepIn': 'التحضير حوالي', 'menu.mins': 'دقيقة',
      /* صفحة تتبع الطلب */ 't.brand': "ريدِي سايتس", 't.h1': "متابعة الطلب أو الحجز", 't.sub': "اكتب رقم الطلب أو الحجز اللي خدته، ورقم موبايلك زي ما كتبته، وشوف وصل لفين.", 't.codeLbl': "رقم الطلب أو الحجز", 't.phLbl': "رقم الموبايل", 't.go': "شوف الطلب", 't.live': "الصفحة بتتحدّث لوحدها — سيبها مفتوحة.", 't.cancelNote': "الطلب ده اتلغى. لو محتاج تعرف السبب كلم المحل.", 't.again': "متابعة طلب تاني", 't.againBk': "متابعة حجز تاني", 't.docTitle': "متابعة الطلب — ريدِي سايتس", 't.docOrder': "طلب", 't.docBooking': "حجز", 't.docRental': "حجز إيجار", 't.unit': "الوحدة", 't.dates': "التواريخ", 't.duration': "المدة", 't.cur': "ج.م", 't.st1': "تم استلام الطلب", 't.st1s': "وصلنا طلبك", 't.st2': "بيتجهز", 't.st2s': "المحل شغال عليه", 't.st3': "جاهز", 't.st3s': "مستني الاستلام أو المندوب", 't.st4': "تم التسليم", 't.st4s': "بالهنا والشفا", 't.pNew': "جديد", 't.pPrep': "بيتجهز", 't.pReady': "جاهز", 't.pDone': "تم التسليم", 't.pCancel': "ملغي", 't.order': "الطلب", 't.dinein': "في المحل", 't.table': "ترابيزة", 't.pickup': "الاستلام", 't.fromShop': "من المحل", 't.deliverTo': "التوصيل على", 't.deliveryFee': "التوصيل", 't.codFee': "زيادة الدفع عند الاستلام", 't.total': "الإجمالي", 't.waAsk': "استفسار عن طلب رقم", 't.waAskB': "استفسار عن حجز رقم", 't.waFrom': "من", 't.waShop': "كلم المحل على واتساب", 't.seeShop': "شوف المحل", 't.pay': "الدفع", 't.pickPay': "اختار طريقة الدفع وارفع صورة الإيصال", 't.payAwait': "بانتظار تأكيد الدفع", 't.payOk': "الدفع متأكد", 't.payNo': "الإيصال مرفوض، ارفع صورة تانية", 't.rejectWhy': "سبب الرفض:", 't.transfer': "حوّل", 't.on': "على", 't.receipt': "صورة الإيصال", 't.upload': "ارفع الإيصال", 't.badType': "الصورة لازم تكون JPG أو PNG أو WebP", 't.bigFile': "الصورة كبيرة، خليها أقل من ٥ ميجا", 't.pickFirst': "اختار طريقة الدفع الأول", 't.uploading': "بنرفع...", 't.uploaded': "اترفع", 't.linkFail': "مش عارفين نربط الإيصال بالطلب، جرّب تاني", 't.uploadFail': "الرفع فشل، جرّب تاني", 't.bNew': "جديد", 't.bConfirmed': "مؤكد", 't.bCancel': "ملغي", 't.bBlocked': "محجوز", 't.service': "الخدمة", 't.when': "الميعاد", 't.with': "مع", 't.notes': "ملاحظات", 't.min': "دقيقة", 't.cancelBk': "إلغاء الحجز", 't.cancelConfirm': "تلغي الحجز ده؟", 't.cancelling': "بنلغي...", 't.pastTime': "الميعاد فات، كلم المحل.", 't.cancelFail': "مش عارفين نلغي دلوقتي — كلم المحل.", 't.revTitle': "قيّم طلبك", 't.revSub': "رأيك بيوصل للمحل، وهو اللي بيقرر ينشره على صفحته أو لأ.", 't.starAria': "نجوم", 't.revPh': "اكتب رأيك (اختياري)", 't.revSend': "ابعت التقييم", 't.revSending': "بنبعت...", 't.revThanks': "شكرًا! تقييمك وصل للمحل.", 't.revNoOrder': "مش عارفين نلاقي الطلب ده", 't.revNotDone': "التقييم بيتفتح بعد ما تستلم الطلب", 't.revExists': "انت قيّمت الطلب ده قبل كده", 't.revPick': "اختار عدد النجوم", 't.revFail': "مش عارفين نبعت التقييم دلوقتي", 't.needCode': "اكتب رقم الطلب زي ما خدته", 't.needPhone': "اكتب رقم موبايلك", 't.searching': "بندور...", 't.busy': "محاولات كتير على المحل ده في وقت قصير — استنى شوية وجرب تاني.", 't.notFound': "مفيش طلب أو حجز بالرقم ده. اتأكد من رقم الطلب ورقم الموبايل وجرب تاني.", 't.linkBad': "اللينك ده مش بتاع محل موجود — افتح صفحة المحل ودوس على «متابعة طلب أو حجز» من تحت.", 't.lookupFail': "مش عارفين نجيب الطلب دلوقتي — جرب تاني", 't.chNew': "طلبك رجع جديد عند المحل", 't.chPrep': "طلبك بدأ يتجهز", 't.chReady': "طلبك جاهز دلوقتي", 't.chDone': "طلبك اتسلم — بالهنا والشفا", 't.chCancel': "الطلب اتلغى — كلم المحل لو فيه حاجة", 't.chOther': "حالة طلبك اتغيرت",
      'cart.view': 'عرض السلة', 'cart.book': 'عرض الحجز', 'cart.empty': 'تفريغ السلة',
      'cart.items': 'عدد القطع', 'cart.total': 'الإجمالي', 'cart.send': 'اطلب أوردر',
      'cart.back': 'رجوع', 'add': 'أضف للسلة', 'soldout': 'خلص دلوقتي',
      'checkout.delivery': 'توصيل', 'checkout.pickup': 'استلام', 'checkout.dinein': 'في المحل',
      'dinein.hint': 'اكتب رقم الترابيزة اللي قاعد عليها', 'err.table': 'اكتب رقم الترابيزة',
      'checkout.confirm': 'تأكيد الطلب', 'cod.extra': 'زيادة الدفع عند الاستلام',
      'ship.left': 'باقي', 'ship.free': 'وتوصيلك مجاني', 'ship.done': 'توصيلك مجاني ✓',
      'contact': 'تواصل معنا', 'builtWith': 'اتعمل بـ', 'foot.track': 'متابعة طلب أو حجز',
      'book': 'احجز', 'addShort': 'أضف', 'cart.clear': 'تفريغ', 'cart.clearCart': 'تفريغ السلة', 'cart.clearBook': 'تفريغ الحجز', 'sheet.services': 'عدد الخدمات',
      'form.required': 'الحقول اللي عليها * مطلوبة.', 'form.mode': 'هتطلب إزاي؟', 'form.pay': 'طريقة الدفع',
      'form.area': 'المنطقة', 'form.addrPh': 'الشارع، رقم العمارة، الدور، وأقرب علامة',
      'form.useLoc': 'استخدم موقعي الحالي', 'form.locNote': 'لو استخدمت موقعك هنكتب أقرب عنوان ليه، وتقدر تعدّله قبل التأكيد.',
      'pay.cod': 'عند الاستلام +', 'pay.cod0': 'عند الاستلام', 'push.title': 'طلب جديد', 'push.body': 'طلب جديد #{x}', 'ask.product': 'اسأل عن الصنف على واتساب', 'ask.text': 'بسأل عن {p} من {s}', 'ret.title': 'الاستبدال والاسترجاع', 'ret.body': 'شروط الاستبدال والاسترجاع بتتفق مع المحل قبل الطلب. اسأل على واتساب وهنقولك مدة الاستبدال وشروط الاسترجاع للصنف اللي اخترته.', 'ret.short': 'الاستبدال والاسترجاع بتتفق مع المحل قبل الطلب — تقدر تسأل على واتساب.', 'ret.ask': 'عايز أعرف شروط الاستبدال والاسترجاع', 'ret.askLabel': 'اسأل عن الاستبدال والاسترجاع', 'pay.transfer': 'تحويل أو محفظة', 'pay.codNote': 'الزيادة دي بتتحسب على الدفع عند الاستلام بس.',
      'pay.to': 'حوّل على {h} — فودافون كاش أو إنستاباي.',
      'pay.wait': 'بانتظار تأكيد الدفع',
      'pay.send': 'حوّل على', 'pay.amount': 'المبلغ', 'pay.copy': 'انسخ', 'pay.copied': 'اتنسخ',
      'pay.how': 'حوّل المبلغ على الرقم اللي فوق (فودافون كاش أو إنستاباي) وارفع صورة التحويل. الطلب مايتأكدش غير لما المحل يراجع الإيصال.',
      'pay.upload': 'ارفع صورة التحويل', 'pay.uploading': 'بنرفع الصورة…', 'pay.uploaded': 'تم رفع الإيصال ✓',
      'pay.uploadedWait': 'وصل الإيصال. طلبك بانتظار تأكيد الدفع من المحل.',
      'pay.uploadFail': 'الصورة ماوصلتش. جرب تاني.', 'pay.badType': 'ارفع صورة (JPG أو PNG).',
      'coupon.code': 'كود الخصم (اختياري)', 'coupon.apply': 'تطبيق', 'coupon.hint': 'لو معاك كود خصم اكتبه هنا', 'cancel': 'إلغاء',
      'done.booked': 'تم استلام حجزك', 'done.placed': 'تم استلام طلبك', 'done.bookNo': 'رقم الحجز', 'done.orderNo': 'رقم الطلب',
      'done.pickup': 'الاستلام من المحل', 'done.dinein': 'قاعد في المحل', 'done.deliverTo': 'التوصيل على:', 'done.willCall': 'هنكلمك على', 'done.track': 'تابع طلبك', 'done.trackBk': 'تابع حجزك',
      'err.name': 'اكتب اسمك', 'err.phone': 'اكتب رقم موبايل صح', 'err.gone': 'حاجة في السلة مش متاحة دلوقتي — شيلناها',
      'err.busyPhone': 'طلبات كتير من الرقم ده في وقت قصير. استنى ١٠ دقايق وجرب تاني، أو ابعت طلبك للمحل على واتساب من الزرار الأخضر.',
      'err.busyShop': 'المحل واصل له طلبات كتير دلوقتي. جرب تاني بعد شوية، أو كلمه على واتساب من الزرار الأخضر.',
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
      'err.wrongKind': 'المحل ده بيستقبل حجوزات مش طلبات — افتح صفحة الحجز', 'bk.errWrongKind': 'المحل ده بيستقبل طلبات مش حجوزات',
      'rt.errWrongKind': 'المحل ده مش بيأجّر وحدات — الطلب أو الحجز بيتم من صفحة المحل العادية',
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
      'qty.minus': 'نقص', 'qty.plus': 'زود', 'qty.max': 'أقصى كمية للصنف {n}',
      'pickup.fromShop': 'الاستلام من المحل: ', 'pickup.note': 'هنكلمك لتأكيد الاستلام من المحل.',
      'when.pickup': 'وقت الاستلام', 'when.delivery': 'وقت التوصيل', 'when.aria': 'وقت الطلب', 'when.asap': 'في أقرب وقت',
      'coupon.ph': 'كود الخصم', 'coupon.applied': 'الكود اشتغل: خصم {x}',
      'coupon.min': 'الكود ده للطلبات من {x} وأكتر', 'coupon.bad': 'الكود مش صح أو مش ساري', 'coupon.applyBtn': 'تطبيق',
            'rt.cartFirst': 'اختار التواريخ والوحدة الأول', 'rt.dur': 'المدة', 'rt.changeDates': 'تغيير التواريخ',
      'rt.errBooked': 'التواريخ دي اتحجزت، اختار تواريخ تانية', 'rt.errMin': 'أقل مدة {n} {u}', 'rt.errPast': 'التاريخ فات، اختار تاريخ جديد',
      'geo.unsupported': 'المتصفح مش بيدعم تحديد الموقع، اكتب العنوان', 'geo.locating': 'بنجيب موقعك...',
      'geo.filled': 'اتكتب العنوان من موقعك، عدّله لو محتاج',
      'geo.denied': 'لازم تسمح للمتصفح بالوصول لموقعك، أو اكتب العنوان', 'geo.failed': 'مش عارفين نجيب موقعك، اكتب العنوان',
      'form.name': 'الاسم', 'form.phone': 'الموبايل', 'form.notes': 'ملاحظات (اختياري)',
      /* صفحة استعادة/تغيير الباسورد — صفحة صاحب المحل، عربي وإنجليزي */
      'rs.docTitle': 'باسورد جديد — ريدِي سايتس', 'rs.title': 'باسورد جديد', 'rs.askTitle': 'استعادة الباسورد',
      'rs.subSetLink': 'اكتب باسورد جديد لحسابك، وبعدها هتقدر تدخل بيه.',
      'rs.subSetUser': 'انت داخل بالفعل بحساب {e} — الباسورد اللي هتكتبه هو باسورد الحساب ده.',
      'rs.emailLbl': 'الإيميل', 'rs.pwLbl': 'الباسورد الجديد', 'rs.pwPh': '8 حروف على الأقل',
      'rs.go': 'كمّل', 'rs.save': 'احفظ الباسورد', 'rs.send': 'ابعت اللينك', 'rs.busy': '...',
      'rs.askSub': 'اكتب إيميلك وهنبعتلك لينك تحدده منه.',
      'rs.sent': 'بعتنالك لينك على {e} — افتحه من الإيميل',
      'rs.badEmail': 'اكتب إيميل صح', 'rs.shortPw': 'الباسورد لازم 8 حروف على الأقل',
      'rs.samePw': 'الباسورد الجديد زي القديم — اكتب واحد مختلف',
      'rs.rateLimited': 'محاولات كتير على نفس الحساب — استنى دقيقة وجرب تاني',
      'rs.fail': 'مش عارفين نكمل دلوقتي — جرب تاني',
      'rs.savedAll': 'اتحفظ الباسورد ✓ — طلّعنا كل الأجهزة من الحساب. ادخل بالباسورد الجديد.',
      'rs.savedSome': 'اتحفظ الباسورد ✓ — بس مش عارفين نطلّع الأجهزة التانية من الحساب دلوقتي. ادخل وغيّره تاني.',
      'rs.sessionDead': 'الجلسة اللي كانت مفتوحة انتهت. اكتب إيميلك تحت وهنبعتلك لينك جديد.', 'rs.linkBadTitle': 'اللينك مش صالح',
      'rs.linkBadSub': 'اللينك ده مش صالح أو انتهت صلاحيته. اكتب إيميلك تحت وهنبعتلك لينك جديد.',
      'rs.linkBadMsg': 'اللينك القديم مش هينفع تاني — اطلب واحد جديد من هنا.',
      'rs.notYou': 'مش حسابك؟ اطلع من الحساب ده', 'rs.backDash': 'رجوع للداشبورد', 'rs.langAria': 'اللغة'
    },
    en: {
      'cart.titleOrder': "Your order", 'cart.titleBook': "Your booking", 'cart.formOrder': "Order details", 'cart.formBook': "Booking details", 'cart.doneOrder': "Order placed", 'cart.doneBook': "Booked",
      'cart.aria': "View cart", 'cart.btnAria': "Cart", 'close.aria': "Close", 'err.grid': "We cannot load the products right now", 'retry': "Try again", 'trying': "Trying...", 'err.deadTitle': "We cannot open the shop", 'err.deadH': "We cannot open the shop right now", 'err.deadP': "The connection dropped or the server is slow. The shop is there, try again.", 'back.home': "to home", 'err.nfTitle': "Page not found", 'err.nfDesc': "That page does not exist.", 'err.nfSub': "Check the link, or contact the shop owner.", 'contact.call': "Call us", 'gate.off': "Online ordering isn't available right now. You can still browse the items and prices.", 'closed.t': "The shop is closed for now", 'closed.p': "we are not taking orders right now", 'closed.open': "opens", 'wa.orderAria': "Order on WhatsApp", 'wa.name': "WhatsApp", 'gal.title': "Shop photos", 'search.aria': "Search", 'sort.aria': "Sort", 'rvw.title': "Customer reviews", 'cross.title': "Goes well with", 'cross.add': "Add", 'rvw.avgTitle': "Average rating out of 5", 'rvw.count': "reviews", 'rvw.countOne': "review", 'rvw.countTwo': "reviews", 'rvw.countFew': "reviews", 'rvw.countMany': "reviews", 'rvw.anon': "Customer", 'sold': "Sold out", 'choose': "Choose", 'vrs.aria': "Choose an option", 'empty.search': "No results for that search", 'empty.cat': "No products here yet", 'sending': "Sending...", 'addr.detail': "Write the full address: street and building number", 'when.early': "That time is too soon — the earliest is ", 'when.earlyUnit': " minutes later", 'when.far': "Pick a time within a week", 'coupon.min': "The coupon works on orders from ", 'coupon.minUp': " and up", 'mode.unavail': "That method is not available at this shop — try delivery or pickup", 'sold.toast': "Sold out: ", 'sold.something': "something in the cart", 'sold.toastEnd': " — remove them from the cart and try again", 'listSep': ", ", 'min.toast': "Minimum order ", 'min.toastShort': " — you are short ", 'social.facebook': "Facebook", 'social.instagram': "Instagram", 'social.tiktok': "TikTok", 'social.x': "X", 'social.youtube': "YouTube",
      'shop.browse': 'Browse products', 'shop.services': 'See services', 'shop.units': 'See units', 'shop.call': 'Call',
      'shop.search': 'Search products', 'shop.searchSvc': 'Search services',
      'shop.sort': 'Sort', 'shop.sortLow': 'Lowest price', 'shop.sortHigh': 'Highest price',
      'shop.hours': 'Opening hours', 'shop.address': 'Address', 'cat.all': 'All',
      'toast.added': 'Added to cart', 'toast.addedBook': 'Added to booking',
      'shop.searchUnits': 'Search units',
      'form.notesPhBk': 'Good time to call? Notes on the booking', 'form.notesPhOrder': 'Good time to call? Notes on the order',
      'rt.pickDates': 'Pick pickup and return dates to see availability', 'rt.badRange': 'Return date must be after pickup',
      'rt.from': 'Pickup', 'rt.to': 'Return', 'rt.pick': 'Pick dates', 'rt.badDate': 'Wrong date',
      'rt.min': 'Minimum', 'rt.bookedOn': 'Booked', 'rt.avail': 'Available', 'rt.book': 'Book', 'rt.booked': 'Booked',
      'rt.unavail': 'Unavailable', 'rt.pickAvail': 'Pick available dates', 'rt.minPick': '{u} chosen, minimum {m}', 'rt.pickDates': 'Pick your dates', 'rt.bookedNear': 'Booked nearby:',

      'demo.b': 'Demo shop', 'demo.t': 'A sample store, orders here are for testing and reach no one',
      'svc.q': 'How are you ordering?', 'svc.take': 'Takeaway', 'svc.in': 'Dine in', 'svc.table': 'Table number', 'svc.opt': 'optional',
      'menu.bar': 'Order on WhatsApp', 'menu.ask': 'I would like to order from', 'menu.take': 'Takeaway', 'menu.dine': 'Dining in', 'menu.table': 'table',
      'menu.takes': 'An order takes about', 'menu.prepIn': 'ready in about', 'menu.mins': 'minutes',
      /* order tracking page */ 't.brand': "Ready Sites", 't.h1': "Track your order or booking", 't.sub': "Enter the order or booking number you got and your phone number to see where it is.", 't.codeLbl': "Order or booking number", 't.phLbl': "Your phone number", 't.go': "Track it", 't.live': "This page updates by itself, leave it open.", 't.cancelNote': "This order was cancelled. Call the shop if you need to know why.", 't.again': "Track another order", 't.againBk': "Track another booking", 't.docTitle': "Track your order — Ready Sites", 't.docOrder': "Order", 't.docBooking': "Booking", 't.docRental': "Rental booking", 't.unit': "Unit", 't.dates': "Dates", 't.duration': "Duration", 't.cur': "EGP", 't.st1': "Order received", 't.st1s': "We got your order", 't.st2': "Preparing", 't.st2s': "The shop is on it", 't.st3': "Ready", 't.st3s': "Waiting for pickup or a courier", 't.st4': "Delivered", 't.st4s': "Enjoy", 't.pNew': "New", 't.pPrep': "Preparing", 't.pReady': "Ready", 't.pDone': "Delivered", 't.pCancel': "Cancelled", 't.order': "Order", 't.dinein': "Dine in", 't.table': "table", 't.pickup': "Pickup", 't.fromShop': "From the shop", 't.deliverTo': "Delivering to", 't.deliveryFee': "Delivery", 't.codFee': "Cash on delivery fee", 't.total': "Total", 't.waAsk': "Question about order", 't.waAskB': "Question about booking", 't.waFrom': "from", 't.waShop': "Message the shop on WhatsApp", 't.seeShop': "View the shop", 't.pay': "Payment", 't.pickPay': "Choose a payment method and upload the receipt", 't.payAwait': "Waiting for payment confirmation", 't.payOk': "Payment confirmed", 't.payNo': "Receipt rejected, upload another one", 't.rejectWhy': "Rejected because:", 't.transfer': "Transfer", 't.on': "to", 't.receipt': "Receipt image", 't.upload': "Upload the receipt", 't.badType': "The image must be JPG, PNG or WebP", 't.bigFile': "The image is too large, keep it under 5 MB", 't.pickFirst': "Choose a payment method first", 't.uploading': "Uploading...", 't.uploaded': "Uploaded", 't.linkFail': "We could not attach the receipt to the order, try again", 't.uploadFail': "The upload failed, try again", 't.bNew': "New", 't.bConfirmed': "Confirmed", 't.bCancel': "Cancelled", 't.bBlocked': "Booked", 't.service': "Service", 't.when': "Time", 't.with': "With", 't.notes': "Notes", 't.min': "min", 't.cancelBk': "Cancel booking", 't.cancelConfirm': "Cancel this booking?", 't.cancelling': "Cancelling...", 't.pastTime': "That time has passed, call the shop.", 't.cancelFail': "We could not cancel now, call the shop.", 't.revTitle': "Rate your order", 't.revSub': "Your feedback reaches the shop, and the shop decides whether to show it.", 't.starAria': "stars", 't.revPh': "Write your review (optional)", 't.revSend': "Send review", 't.revSending': "Sending...", 't.revThanks': "Thank you, your review reached the shop.", 't.revNoOrder': "We could not find that order", 't.revNotDone': "Rating opens after the order is delivered", 't.revExists': "You already rated this order", 't.revPick': "Pick a number of stars", 't.revFail': "We could not send the review now", 't.needCode': "Enter the order number as you got it", 't.needPhone': "Enter your phone number", 't.searching': "Looking...", 't.busy': "Too many tries on this shop in a short time, wait a moment and try again.", 't.notFound': "No order or booking with that number. Check the order number and your phone number and try again.", 't.linkBad': "This link does not belong to a shop that exists. Open the shop page and use the track link at the bottom.", 't.lookupFail': "We could not load the order now, try again", 't.chNew': "Your order is back to new at the shop", 't.chPrep': "Your order is being prepared", 't.chReady': "Your order is ready now", 't.chDone': "Your order was delivered, enjoy", 't.chCancel': "The order was cancelled, call the shop if you need to", 't.chOther': "Your order status changed",
      'cart.view': 'View cart', 'cart.book': 'View booking', 'cart.empty': 'Empty cart',
      'cart.items': 'Items', 'cart.total': 'Total', 'cart.send': 'Place order',
      'cart.back': 'Back', 'add': 'Add to cart', 'soldout': 'Sold out',
      'checkout.delivery': 'Delivery', 'checkout.pickup': 'Pickup', 'checkout.dinein': 'Dining in',
      'dinein.hint': 'The table you are sitting at', 'err.table': 'Enter the table number',
      'checkout.confirm': 'Confirm order', 'cod.extra': 'Cash on delivery fee',
      'ship.left': 'Only', 'ship.free': 'away from free delivery', 'ship.done': 'Free delivery ✓',
      'contact': 'Contact us', 'builtWith': 'Made with', 'foot.track': 'Track an order or booking',
      'book': 'Book now', 'addShort': 'Add', 'cart.clear': 'Empty', 'cart.clearCart': 'Clear cart', 'cart.clearBook': 'Empty booking', 'sheet.services': 'Services',
      'form.required': 'Fields marked * are required.', 'form.mode': 'Delivery method', 'form.pay': 'Payment method',
      'form.area': 'Area', 'form.addrPh': 'Street, building number, floor, and a nearby landmark',
      'form.useLoc': 'Use my current location', 'form.locNote': 'We will write the nearest address to your location; you can edit it before confirming.',
      'pay.cod': 'Cash on delivery +', 'pay.cod0': 'Cash on delivery', 'push.title': 'New order', 'push.body': 'New order #{x}', 'ask.product': 'Ask about this on WhatsApp', 'ask.text': 'A question about {p} at {s}', 'ret.title': 'Returns and exchanges', 'ret.body': 'Exchange and return terms are agreed with the shop before you order. Ask on WhatsApp and we will tell you the exchange window and return terms for the item you picked.', 'ret.short': 'Returns and exchanges are agreed with the shop before ordering — you can ask on WhatsApp.', 'ret.ask': 'I want to know the exchange and return terms', 'ret.askLabel': 'Ask about returns', 'pay.transfer': 'Transfer or wallet', 'pay.codNote': 'This fee applies to cash on delivery only.',
      'pay.to': 'Send to {h} - Vodafone Cash or InstaPay.',
      'pay.wait': 'Waiting for the shop to confirm your payment',
      'pay.send': 'Send to', 'pay.amount': 'Amount', 'pay.copy': 'Copy', 'pay.copied': 'Copied',
      'pay.how': 'Transfer the amount to the number above (Vodafone Cash or InstaPay), then upload a photo of the transfer. The order is confirmed once the shop checks the receipt.',
      'pay.upload': 'Upload the transfer photo', 'pay.uploading': 'Uploading...', 'pay.uploaded': 'Receipt uploaded ✓',
      'pay.uploadedWait': 'Receipt received. Your order is waiting for the shop to confirm the payment.',
      'pay.uploadFail': 'The photo did not upload. Try again.', 'pay.badType': 'Upload an image (JPG or PNG).',
      'coupon.code': 'Discount code (optional)', 'coupon.apply': 'Apply', 'coupon.hint': 'Type your discount code here', 'cancel': 'Cancel',
      'done.booked': 'Your booking is confirmed', 'done.placed': 'Your order is confirmed', 'done.bookNo': 'Booking number', 'done.orderNo': 'Order number',
      'done.pickup': 'Pick up from the shop', 'done.dinein': 'Dining in', 'done.deliverTo': 'Delivering to', 'done.willCall': 'We will call you on', 'done.track': 'Track your order', 'done.trackBk': 'Track your booking',
      'err.name': 'Please write your name', 'err.phone': 'Please write a valid mobile number', 'err.gone': 'An item is no longer available — we removed it',
      'err.busyPhone': 'Too many orders from this number just now. Wait 10 minutes and try again, or send your order to the shop on WhatsApp with the green button.',
      'err.busyShop': 'The shop is getting a lot of orders right now. Try again in a little while, or message it on WhatsApp with the green button.',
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
      'err.wrongKind': 'This shop takes bookings, not orders', 'bk.errWrongKind': 'This shop takes orders, not bookings',
      'rt.errWrongKind': 'This shop does not rent units, order or book from its normal page',
      'bk.errPast': 'That time has passed, pick a new one', 'bk.errFar': 'That time is too far ahead, pick a nearer day',
      'bk.errClosed': 'The shop is closed at that time, pick another day or time', 'bk.errSlot': 'That time is not available, pick another',
      'bk.errGen': "We couldn't book it, try again",
            'done.fee': '{x} of that is delivery', 'discount': 'Discount',
      'msg.booking': 'Booking {code} from {shop}', 'msg.order': 'Order {code} from {shop}',
      'msg.pickup': 'Pickup from the shop', 'msg.addr': 'Address: {x}', 'msg.total': 'Total: {x}',
      'msg.from': 'from', 'msg.to': 'to',
            'cart.emptyOrder': 'Your cart is empty', 'cart.emptyBook': 'Nothing in the booking yet', 'cart.pickMenu': 'Pick from the menu',
      'cart.unitPrice': 'Unit price', 'cart.lineTotal': 'Total', 'cart.delivery': 'Delivery',
      'cart.minOrder': 'Items {c}: {b} more to reach the {a} minimum',
      'qty.minus': 'Decrease quantity', 'qty.plus': 'Increase quantity', 'qty.max': 'The most for one item is {n}',
      'pickup.fromShop': 'Pick up from the shop: ', 'pickup.note': "We'll call you to confirm pickup from the shop.",
      'when.pickup': 'Pickup time', 'when.delivery': 'Delivery time', 'when.aria': 'Order time', 'when.asap': 'As soon as possible',
      'coupon.ph': 'Discount code', 'coupon.applied': 'Code applied: {x} off',
      'coupon.min': 'That code needs an order of {x} or more', 'coupon.bad': 'That code is wrong or expired', 'coupon.applyBtn': 'Apply',
            'rt.cartFirst': 'Pick the unit and the dates first', 'rt.dur': 'Duration', 'rt.changeDates': 'Change dates',
      'rt.errBooked': 'Those dates were just booked, pick others', 'rt.errMin': 'Minimum stay {n} {u}', 'rt.errPast': 'That date has passed, pick a new one',
      'geo.unsupported': "This browser can't share your location, type the address", 'geo.locating': 'Getting your location...',
      'geo.filled': 'Address filled from your location, edit it if needed',
      'geo.denied': 'Allow location access in your browser, or type the address', 'geo.failed': "We couldn't get your location, type the address",
      'form.name': 'Name', 'form.phone': 'Mobile', 'form.notes': 'Notes (optional)',
      /* password reset page */
      'rs.docTitle': 'New password — Ready Sites', 'rs.title': 'New password', 'rs.askTitle': 'Reset your password',
      'rs.subSetLink': 'Type a new password for your account, then you can sign in with it.',
      'rs.subSetUser': 'You are signed in as {e}. The password you type will be the password for this account.',
      'rs.emailLbl': 'Email', 'rs.pwLbl': 'New password', 'rs.pwPh': 'At least 8 characters',
      'rs.go': 'Continue', 'rs.save': 'Save the password', 'rs.send': 'Send the link', 'rs.busy': '...',
      'rs.askSub': 'Type your email and we will send you a link to set a new one.',
      'rs.sent': 'We sent a link to {e} — open it from your email',
      'rs.badEmail': 'Type a valid email', 'rs.shortPw': 'The password needs at least 8 characters',
      'rs.samePw': 'That is the same as the old password — type a different one',
      'rs.rateLimited': 'Too many tries on this account — wait a minute and try again',
      'rs.fail': 'We cannot continue right now — try again',
      'rs.savedAll': 'Password saved ✓ — we signed out every device. Sign in with the new password.',
      'rs.savedSome': 'Password saved ✓ — but we could not sign out the other devices now. Sign in and change it again.',
      'rs.sessionDead': 'That session has ended. Type your email below and we will send you a new link.', 'rs.linkBadTitle': 'That link is not valid',
      'rs.linkBadSub': 'This link is not valid or has expired. Type your email below and we will send a new one.',
      'rs.linkBadMsg': 'The old link will not work again — ask for a new one here.',
      'rs.notYou': 'Not your account? Sign out of it', 'rs.backDash': 'Back to the dashboard', 'rs.langAria': 'Language'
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
  /* وحدة المدة (ليلة/يوم/ساعة/أسبوع/شهر) وعدّها بالعربي الصح: واحدة، مثنى، ٣-١٠، ١١+
     مشتركة بين صفحة المحل وصفحة المتابعة عشان الرقم ما يتكتبش بصيغتين */
  window.RS_unitWord = function (w) {
    w = w || 'ليلة';
    if (lang !== 'en') return w;
    var m = { 'ليلة': 'night', 'يوم': 'day', 'ساعة': 'hour', 'أسبوع': 'week', 'شهر': 'month' };
    return m[w] || w;
  };
  window.RS_unitWordN = function (n, w) {
    n = Number(n) || 0; w = w || 'ليلة';
    if (lang === 'en') {
      var e = { 'ليلة': 'night', 'يوم': 'day', 'ساعة': 'hour', 'أسبوع': 'week', 'شهر': 'month' }[w] || w;
      return n === 1 ? ('1 ' + e) : (n + ' ' + e + 's');
    }
    var F = { 'ليلة': ['ليلة واحدة', 'ليلتان', 'ليالٍ', 'ليلة'], 'يوم': ['يوم واحد', 'يومان', 'أيام', 'يوم'],
              'ساعة': ['ساعة واحدة', 'ساعتان', 'ساعات', 'ساعة'], 'أسبوع': ['أسبوع واحد', 'أسبوعان', 'أسابيع', 'أسبوع'],
              'شهر': ['شهر واحد', 'شهران', 'أشهر', 'شهر'] }[w];
    if (!F) return n + ' ' + w;
    if (n === 1) return F[0];
    if (n === 2) return F[1];
    if (n >= 3 && n <= 10) return n + ' ' + F[2];
    return n + ' ' + F[3];
  };
  window.RS_setLang = function (l) {
    lang = (l === 'en') ? 'en' : 'ar';
    if (typeof document !== 'undefined' && document.documentElement) {
      document.documentElement.lang = lang;
      document.documentElement.dir = (lang === 'en') ? 'ltr' : 'rtl';
    }
    return lang;
  };
})();
