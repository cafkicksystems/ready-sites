/* مبدّل اللغة للصفحات الثابتة: الرئيسية، شغلنا، ابدأ محلك، كلمنا.
   بيشتغل على نصوص الصفحة نفسها (مش على بيانات المحلات)، وبيحفظ الأصل عشان الرجوع لـ AR. */
(function(){
  var D = {
    'لكل نشاط لوحده: كافيهات ومطاعم، سوبر ماركت، صيدليات، عيادات ومراكز طبية، أسنان، معامل تحاليل، مدارس وحضانات، فنادق، مخازن وتوزيع، مصانع، مقاولات وعقارات، نقل وشحن، ورش سيارات، صالونات وجيمات، مغاسل':'Built for each trade: cafés and restaurants, supermarkets, pharmacies, clinics and medical centres, dental, labs, schools and nurseries, hotels, warehousing and distribution, factories, contracting and real estate, transport and shipping, auto workshops, salons and gyms, laundries',
    'بنبني كل حاجة شغلك محتاجها، من أول الموقع لحد النظام اللي بيمسك الشغل.':'We build everything a business needs to run, from the site people see to the system that keeps the work moving.',
    'مواقع شخصية':'Personal websites',
    'متاجر أونلاين':'Online stores',
    'تطبيقات':'Apps',
    'أنظمة ERP':'ERP systems',
    'اللي الناس بتشوفه، واللي إنت بتمسك بيه الشغل.':'What people see, and what you run the work with.',
    'موقع يليق':'A website that fits', 'بمحلك.':'your shop.',
    'ريدِي سايتس بتعمل مواقع جاهزة للمشاريع الصغيرة في مصر. زباينك يشوفوا منتجاتك أو يحجزوا من لينك واحد، وإنت تعدّل الأسعار والمواعيد من موبايلك.':'Ready Sites builds websites for small businesses in Egypt. Customers can browse or book from one link, and you can update prices and hours from your phone.',
    'اختار نشاطك واكتب الاسم. هتشوف القالب الحقيقي بمنتجات وأسعار مبدئية تقدر تغيّرها بعدين.':'Choose your business and type its name. You’ll see the actual template, with starter products and prices you can change later.',
    'نوع النشاط':'Business type', 'اكتب اسم محلك':'Type your shop name', 'معاينة موقعك':'Your site preview',
    'اتفرّج على الموقع زي زباينك. المعاينة مش بتنشر المحل أو تبعت طلبات.':'See the site the way your customers will. The preview does not publish your shop or send orders.',
    'المعاينة مش متاحة دلوقتي. حدّث الصفحة وجرّب تاني.':'The preview is unavailable right now. Refresh to try again.',

    'ريدِي':'Ready','سايتس':'Sites',
    'ريدِي سايتس — موقع محلك جاهز':'Ready Sites — your shop page, ready',
    'شغلنا — ريدِي سايتس':'Work — Ready Sites',
    'ابدأ محلك — ريدِي سايتس':'Start your shop — Ready Sites',
    'كلمنا — ريدِي سايتس':'Contact — Ready Sites',
    'صفحة عربية':'Arabic page','طلبات على واتساب':'Orders on WhatsApp','حجز مواعيد':'Booking','أسعار بتعدّلها بنفسك':'Prices you edit yourself',
    'من غير كود':'No code','بتفتح في ثانية':'Opens in a second','داشبورد على الموبايل':'Dashboard on your phone','لينك واحد تبعته':'One link to send',
    '١':'1','٢':'2','٣':'3',
    'صالون الأناقة':'Elegance Salon','حلويات السعادة':'Sweet Happiness','مغسلة النخبة':'Elite Laundry',
    'شغّال جوه الموبايل. اسكرول فيه بإيدك، أو ':' is running inside the phone. Scroll it yourself, or ',
    'شوفه في تاب لوحده':'open it in its own tab',
    'ريدِي سايتس · مواقع جاهزة للمشاريع الصغيرة في مصر':'Ready Sites · ready-made websites for small businesses in Egypt',
    'الرئيسية':'Home','شغلنا':'Work','ابدأ محلك':'Start now','كلمنا':'Contact','ابدأ محلك ←':'Start now ←',
    'واتساب':'WhatsApp','دخول أصحاب المحلات':'Shop owner sign in','الخصوصية':'Privacy','الشروط':'Terms',
    '،':',','·':'·',
    '٠١':'01','٠٢':'02','٠٣':'03','←':'←',
    'موقع متجر جاهز، من غير برمجة ولا استضافة':'A ready shop site, no code and no hosting',
    'شوف محلك ':'See your shop ','من جوه':'from the inside','قبل ما تقرر.':'before you decide.',
    'اختار نشاطك':'Pick your kind of shop',' والموبايل بيفتح على محل شغّال':' and the phone opens a live shop',
    'حلاق وصالون':'Barber and salon','حلويات ومخبوزات':'Bakery and sweets','كافيه ومطعم':'Cafe and restaurant','مغسلة':'Laundry',
    'الموبايل اللي جنبك مش صورة. اختار نشاطك، والموبايل بيفتح على محل حقيقي شغّال على المنصة، تلف فيه وتسكرول زي عميلك بالظبط.':'That phone is not a picture. Pick your kind of shop and it opens a real shop running on the platform. Scroll through it the way your customer will.',
    'شوف الشغل كله ←':'See all the work ←',
    'الموبايل مقفول':'Phone locked',
    'اختار نشاطك من تحت، والموبايل بيفتح على محل شغّال من المنصة.':'Pick your kind of shop below and the phone opens a live shop from the platform.',
    'مش صورة ولا فيديو. أول ما تختار نشاط، الموبايل بيفتح على محل حقيقي من المنصة، وتسكرول فيه بإيدك.':'Not a picture and not a video. Pick a kind of shop and the phone opens a real shop from the platform, and you scroll it yourself.',
    'إحنا مين':'Who we are',
    'بنعمل لمحلك صفحة جاهزة، تفتح على الموبايل في ثانية.':'We build your shop a ready page that opens on a phone in a second.',
    'منتجاتك وأسعارك وصورك في صفحة واحدة، فيها سلة وطلبات توصل على واتساب، وداشبورد على تليفونك تعدّل منه المنتجات والأسعار والمواعيد في أي وقت. من غير برمجة ولا استضافة.':'Your products, prices and photos on one page, with a cart and orders that reach you on WhatsApp, plus a dashboard on your phone where you change products, prices and opening hours any time. No code and no hosting.',
    'محلك يستاهل صفحة تليق بيه.':'Your shop deserves a page that fits it.',
    'اكتب اسم محلك وشوفه شغّال قبل ما تقرر. لو عجبك، بنكمّل في نفس اليوم.':'Type your shop name and see it live before you decide. If you like it, we finish the same day.',
    'الشغل':'The work',
    'أربع محلات شغّالة ':'Four shops running ','دلوقتي':'right now',' على المنصة.':' on the platform.',
    'مش نماذج مرسومة. كل واحد فيهم صفحة بتفتح، فيها منتجات وأسعار وسلة، وألوان وتصميم مختلف. دوس على أي واحد وشوفه في تاب لوحده.':'Not drawings of mockups. Each one is a page that opens, with products, prices and a cart, in its own colours and layout. Open any of them in its own tab.',
    'خدمات وأسعار وحجز ميعاد':'Services, prices and booking','منيو وطلبات وتوصيل':'Menu, orders and delivery','منيو وصور وأسعار':'Menu, photos and prices','خدمات وأسعار وطلب':'Services, prices and orders',
    'افتحه ←':'Open it ←','رجوع للرئيسية':'Back to home',
    'اكتب اسم محلك، ':'Type your shop name, ','وشوفه على طول.':'and see it right away.',
    'الصفحة اللي جنبك مش صورة. دي صفحة حقيقية من المنصة، والاسم بيتغيّر فيها في نفس اللحظة اللي بتكتب فيها.':'The page next to you is not a picture. It is a real page from the platform, and the name changes in it as you type.',
    'اسم المحل':'Shop name',
    'المحل نفسه بيتعمل لما تكمّل. الكتابة هنا بتغيّر الاسم في المعاينة بس.':'The shop itself is created when you continue. Typing here only changes the name in the preview.',
    'كمّل واعمل المحل':'Continue and create the shop',
    'شغّالة':'Live','العنوان':'Address','المواعيد':'Hours','الطلب':'Order',
    'فرع حلويات السعادة · المهندسين، الجيزة':'Sweet Happiness branch · Mohandessin, Giza',
    'من ٩ ص لـ ١٢ م':'9 am to 12 am',
    'اطلب من حلويات السعادة أو على واتساب':'Order from Sweet Happiness or on WhatsApp',
    'صفحة محلك على ريدِي سايتس':'Your shop page on Ready Sites',
    'الاسم اللي كتبته هو اللي بيظهر في اللوجو والعنوان وسطر الطلب. غيّره فوق وشوفه بيتغيّر هنا.':'The name you typed is the one that shows in the logo, the address and the order line. Change it above and watch it change here.',
    'إزاي بيشتغل':'How it works',
    'تلات خطوات، ومش محتاج تفتح برنامج.':'Three steps, and nothing to install.',
    'اختار نشاطك':'Pick your kind of shop',
    'حلاق، كافيه، ملابس، صيدلية، جيم وغيرهم. كل نشاط جاي بمنتجاته وصوره.':'Barber, cafe, clothes, pharmacy, gym and more. Every kind comes with its products and photos.',
    'اختار الشكل':'Pick the look',
    'شوف المعاينة الحية لكل تصميم، وغيّر الألوان والترتيب قبل ما تحفظ.':'See every design live, and change the colours and the order before you save.',
    'خد لينكك':'Get your link',
    'لينك للزباين، ولينك داشبورد سري تستقبل منه الطلبات وتعدّل المنتجات.':'One link for customers, and a private dashboard link where orders arrive and you edit products.',
    'المجالات':'The kinds of shop',
    '١٧ مجال، ولكل واحد أكتر من تصميم.':'17 kinds of shop, each with more than one design.',
    'اختار اللي يشبه محلك، والباقي بيتظبط في الداشبورد بعدين.':'Pick the one closest to your shop, and the rest you adjust in the dashboard later.',
    'ملابس وموضة':'Clothes and fashion','إلكترونيات وموبايلات':'Electronics and phones','مخبز وحلويات':'Bakery and sweets','ورد وهدايا':'Flowers and gifts','صيدلية وعناية':'Pharmacy and care','مركز تجميل وسبا':'Beauty and spa','جيم ولياقة':'Gym and fitness','عيادة أسنان':'Dental clinic','مغسلة وخدمات سيارات':'Car wash and services','استوديو تصوير':'Photo studio','مغسلة ودراي كلين':'Laundry and dry clean','خياط وتفصيل':'Tailoring','حلاق / صالون':'Barber / salon','كافيه / مطعم':'Cafe / restaurant','سوبر ماركت':'Supermarket','شقق وفيلات للإيجار':'Apartments and villas for rent','عربيات للإيجار':'Cars for rent',
    'محلك يستاهل صفحة تليق بيه.':'Your shop deserves a page that fits it.',
    'المحل واللينك والداشبورد بتوعك انت، من أول يوم.':'The shop, the link and the dashboard are yours from day one.',
    'مفيش نسبة على طلباتك، وكل طلب بيوصلك على واتساب.':'No commission on your orders, and every order reaches you on WhatsApp.',
    'تعدّل المنتجات والأسعار والتصميم من الموبايل في أي وقت.':'Change products, prices and the design from your phone any time.',
    'ولو عايز دومين خاص، بنوصلك بيه.':'And if you want your own domain, we set that up with you.',
    'سؤال واحد على واتساب وبنرد عليك. مش لازم تسجّل عشان تسأل.':'One question on WhatsApp and we answer. You do not need an account to ask.',
    'افتح واتساب':'Open WhatsApp',
    'ابدأ محلك من هنا ←':'Start your shop here ←'
  };
  var ATTR = {'placeholder':'','aria-label':''};
  var DK={}; for(var kk in D) DK[kk.trim()]=D[kk];
  var lang='ar';
  try{ lang = (new URLSearchParams(location.search).get('lang') || localStorage.getItem('rs_lang') || 'ar'); }catch(e){}
  lang = (lang==='en') ? 'en' : 'ar';
  function tr(s){
    if(lang!=='en') return s;
    var k=s.trim(); if(!k) return s;
    if(!/[\u0600-\u06FF]/.test(k)) return s;
    var v=DK[k]; if(v===undefined) return s;
    return s.replace(k, v);
  }
  var orig=new WeakMap(), oattr=new WeakMap();
  function walk(){
    var w=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT,{acceptNode:function(n){
      var p=n.parentNode&&n.parentNode.nodeName; if(p==='SCRIPT'||p==='STYLE') return NodeFilter.FILTER_REJECT;
      return NodeFilter.FILTER_ACCEPT; }});
    var n; while((n=w.nextNode())){
      if(!orig.has(n)) orig.set(n,n.nodeValue);
      n.nodeValue = tr(orig.get(n));
    }
    var els=document.querySelectorAll('[aria-label],[title],[placeholder],[alt]');
    for(var i=0;i<els.length;i++){ var el=els[i];
      if(!oattr.has(el)) oattr.set(el,{});
      var m=oattr.get(el);
      ['aria-label','title','placeholder','alt'].forEach(function(a){
        if(!el.hasAttribute(a)) return;
        if(m[a]===undefined) m[a]=el.getAttribute(a);
        var v=m[a]; if(lang==='en'&&D[v.trim()]!==undefined) el.setAttribute(a,D[v.trim()]); else el.setAttribute(a,v);
      });
    }
    var lnk=document.querySelectorAll('[data-en-href]');
    for(var q=0;q<lnk.length;q++){ var a=lnk[q];
      if(!a.dataset.arHref) a.dataset.arHref=a.getAttribute('href');
      a.setAttribute('href', lang==='en' ? a.dataset.enHref : a.dataset.arHref); }
    document.documentElement.lang = (lang==='en'?'en':'ar');
    document.documentElement.dir  = (lang==='en'?'ltr':'rtl');
    document.title = tr(document.title);
    var sw=document.getElementById('langsw');
    if(sw){ [].forEach.call(sw.querySelectorAll('button'),function(b){ b.classList.toggle('on', b.dataset.lang===lang); }); }
    document.dispatchEvent(new CustomEvent('rslang'));
  }
  window.RSLANG={ get lang(){return lang;}, t:function(ar){ return lang==='en' ? (D[ar]!==undefined?D[ar]:ar) : ar; } };
  function boot(){
    var sw=document.getElementById('langsw');
    if(sw){ sw.addEventListener('click',function(e){ var b=e.target.closest('button[data-lang]'); if(!b) return;
      lang=b.dataset.lang; try{ localStorage.setItem('rs_lang',lang); }catch(err){}
      var u=new URL(location.href); u.searchParams.set('lang',lang); history.replaceState(null,'',u); walk(); }); }
    walk();
  }
  if(document.readyState==='loading') document.addEventListener('DOMContentLoaded',boot); else boot();
})();
