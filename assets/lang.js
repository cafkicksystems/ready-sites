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
    'افتحه ←':'Open it ←','افتحه من موبايلك ←':'Open it on your phone ←',
    'افتح النموذج الحقيقي بتاع المجال ده ↗':'Open the real demo for this trade ↗','رجوع للرئيسية':'Back to home',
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
  /* النسخة الجديدة من الموقع (ديسمبر ٢٠٢٦): نصوص الرئيسية والكتالوج بالإنجليزي. */
  var D2={"Readysite — استوديو مواقع": "Readysite — a web studio","الكتالوج — Readysite": "Catalog — Readysite","مواقع بتتبني مرة واحدة، صح": "Websites built once, built right","الكتالوج": "Catalog","افتح الكتالوج": "Open the catalog","استوديو مواقع · القاهرة": "Web studio · Cairo","موقع واحد،": "One website,","معمول صح،": "built right,","وبيفضل شغّال.": "and it keeps working.","ريدِي سايتس استوديو بيعمل مواقع للمحلات والعيادات والمكاتب وأي حد محتاج مكان على النت. بنختار الشكل معاك، بنكتب المحتوى، وبنبني الموقع اللي بيبيع شغلك.": "Ready Sites is a small studio that builds websites for shops, clinics, offices, and anyone who needs a place online. We choose the look with you, write the content, and build the site that sells your work.","شوف شغلنا": "See our work","مجال في الكتالوج": "fields in the catalog","كل نوع": "Every trade", " له موقع شغال تفتحه من موبايلك": "has a site you can open on your phone","عربي وإنجليزي في نفس الموقع": "Arabic and English on one site","كافيه ومطعم": "Café and restaurant","متجر ملابس": "Clothing store","مركز تجميل": "Beauty centre","مغسلة دراي كلين": "Laundry and dry clean","شقق للإيجار": "Apartments for rent","صيدلية": "Pharmacy","مواقع شغالة على النت، مش صور في بورتفوليو.": "Sites running live, not pictures in a portfolio.","كل واحد فيهم بيتفتح، فيه منتجات وأسعار وصور، وبيستقبل طلبات أو حجوزات. دوس على أي واحد وشوفه لوحده.": "Each one opens, with products, prices and photos, and takes orders or bookings. Open any of them on its own.","كتالوج مفتوح. اختار مجال شغلك، وشوف الموقع قبل ما تكتب حرف.": "An open catalog. Pick your field and see the site before you type a letter.","مش خانة تكتب فيها اسم مجالك. كتاب مفتوح فيه كل المجالات، بتقلّب فيه وتشوف شكل الموقع اللي على مقاس شغلك، وبعدين تحط اسمك وتمشي.": "Not a box where you type your field. An open book with every field in it: flip through, see the site cut to fit your work, then add your name and go.","شوف شغل حقيقي": "See real work","الفهرس": "Contents","الموقع": "The site","+ ١٢ مجال كمان": "+ 12 more fields","تلات خطوات، ومش محتاج تفتح برنامج ولا تدفع قبل ما تشوف.": "Three steps, nothing to install, and nothing to pay before you see it.","تفتح الكتالوج": "Open the catalog","١٧ مجال، وكل واحد له شكل جاهز بمنتجاته وأسعاره المبدئية. تختار اللي يشبه شغلك.": "17 fields, each with a ready look and starter products and prices. Pick the one closest to your work.","تشوفه حي على تليفونك": "See it live on your phone","الموقع بيفتح قدامك بمنتجات وأسعار حقيقية، وتغيّر الاسم والألوان وتشوف النتيجة في نفس اللحظة.": "The site opens in front of you with real products and prices, and you change the name and the colours and watch it happen.","تستلمه شغّال": "Get it running","لينك جاهز تبعته للزباين، وصفحة تعدّل منها المنتجات والأسعار بنفسك، والدومين لو عايزه.": "A link ready to send to customers, a page where you edit products and prices yourself, and a domain if you want one.","لمين": "Who it is for","لمحل، لعيادة، لمكتب، ولأي حد عايز يبقى له مكان على النت.": "For a shop, a clinic, an office, and anyone who wants a place online.","الكتالوج فيه ١٧ مجال جاهز. ومجالك مش موجود؟ بنعمله من الصفر بنفس الطريقة: تصميم، محتوى، وموقع بيشتغل.": "The catalog has 17 ready fields. Yours not there? We build it from scratch the same way: design, content, and a site that works.","مكتب ومقاولات": "Office and contracting","شركة صغيرة": "Small company","شغلك يستاهل موقع شكله محترم.": "Your work deserves a site that looks the part.","ابعت سؤال واحد على واتساب، أو افتح الكتالوج وشوف بنفسك الأول.": "Send one question on WhatsApp, or open the catalog and see for yourself first.","كلمنا على واتساب": "Message us on WhatsApp","Readysite · مواقع للمشاريع الصغيرة في مصر": "Readysite · websites for small businesses in Egypt","دخول أصحاب المواقع": "Site owner sign in","٠٤": "04","٠٥": "05","٠٦": "06","٠٧": "07","كتاب مفتوح": "An open book","فيه مجال شغلك.": "with your field in it.","مفيش خانة تكتب فيها مجالك. تقلّب في الفهرس، تختار اللي على مقاس شغلك، والموقع بيفتح جنبه على طول — قبل ما تكتب اسمك أو أي حاجة.": "No box to type your field. Flip through the index, pick what fits your work, and the site opens beside it right away, before you type your name or anything.","المجال المختار": "Selected field","ده موقع حقيقي من المنصة، بيتغيّر مع كل مجال تختاره.": "This is a real site from the platform, and it changes with every field you pick.","اكتب الاسم وتشوفه في المعاينة": "Type the name and watch it in the preview","كمّل واعمل الموقع": "Continue and build the site","المعاينة مش بتنشر حاجة. المحل نفسه بيتعمل لما تكمّل.": "The preview publishes nothing. The site itself is created when you continue.","بعد ما تختار": "After you pick","الاسم والألوان والمنتجات، كله بيتظبط بعد كده.": "The name, the colours, the products: all of it is set after that.","تختار من الفهرس": "Pick from the index","كل مجال له شكل جاهز بمنتجاته وأسعاره المبدئية، وتقدر تغيّر كل حاجة فيه.": "Every field has a ready look with starter products and prices, and you can change all of it.","تحط اسمك وتشوفه": "Add your name and see it","الاسم بيظهر في اللوجو والعنوان وسطر الطلب في نفس اللحظة.": "The name shows in the logo, the header and the order line at the same moment.","تكمّل وتستلم": "Continue and get it","لينك للزباين، وصفحة تعديل بتغيّر منها المنتجات والأسعار من موبايلك.": "A link for customers, and an editing page where you change products and prices from your phone.","أربع مواقع": "Four sites","شغّالة": "live","كل واحد فيهم بيتفتح على النت، فيه منتجات وأسعار وسلة، وألوان وتصميم مختلف. دوس على أي واحد وشوفه في تاب لوحده.": "Each one opens on the web with products, prices and a cart, in its own colours and layout. Open any of them in its own tab.","شغلك يستاهل موقع يليق بيه.": "Your work deserves a site that fits it.","افتح الكتالوج وشوف موقعك شغّال قبل ما تقرر. لو عجبك، بنكمّل على طول.": "Open the catalog and see your site running before you decide. If you like it, we carry on the same day.","الموقع واللينك بتوعك انت، من أول يوم.": "The site and the link are yours from day one.","مفيش نسبة على طلباتك. كل طلب بيوصلك على واتساب، وفيه زرار يفتحلك العميل برسالة جاهزة.": "No commission on your orders. Every order reaches you on WhatsApp, with a button that opens the customer with a ready message.","تعدّل المنتجات والأسعار والصور من موبايلك في أي وقت.": "Change products, prices and photos from your phone any time.","افتح الكتالوج ←": "Open the catalog ←"};
  for(var d2k in D2) D[d2k]=D2[d2k];

  var D3={"مواقع جاهزة، بشكل شغل استوديو": "Ready-made sites that look studio-built", "موقعك جاهز،": "Your site is ready,", "وشكله شغل": "and it looks", "استوديو.": "studio-built.", "اتفرج على الأنشطة كلها في صفحة واحدة، اختار شكل موقعك، وبعد كده اكتب اسم المحل. الصفحة تطلع بمنيو أو خدمات وأسعار، وتقدر تغيّرها بنفسك.": "Flip through every trade on one page, pick the look you want, and only then type your shop name. The page comes with a menu, or services and prices, that you can change yourself.", "موقع شغّال دلوقتي": "A site running right now", "خدمات وأسعار ومواعيد": "Services, prices and hours", "اللي بتاخده": "What you get", "موقع كامل، مش صفحة تعريف.": "A full site, not an about page.", "كل ده بييجي مع الموقع من أول يوم، ومش محتاج مبرمج بعده.": "All of it comes with the site from day one, and you need no developer after it.", "صفحة موقعك": "Your site page", "بتفتح على أي موبايل في ثانية، بلينك واحد تقدر تبعته في أي مكان.": "It opens on any phone in a second, from one link you can send anywhere.", "منيو أو خدماتك بأسعارك": "Your menu or services, at your prices", "منتجاتك أو خدماتك بصورها وأسعارها وأقسامها، مكتوبة ومترتبة زي ما تحب.": "Your products or services with their photos, prices and sections, written and ordered the way you like.", "الشكل اللي انت اخترته": "The look you picked", "الألوان والخطوط والترتيب اللي شفتهم في الكتالوج، مش قالب ثابت للكل.": "The colours, fonts and layout you saw in the catalog, not one fixed template for everyone.", "لينك واحد تبعته": "One link to send", "لينك قصير باسم شغلك، تبعته على واتساب أو تحطه في البايو.": "A short link in your business name, to send on WhatsApp or put in your bio.", "تعدّل بنفسك": "Edit it yourself", "تغيّر الأسعار والمنتجات والصور من موبايلك، من غير ما تستنى حد.": "Change prices, products and photos from your phone, without waiting for anyone.", "عربي وإنجليزي": "Arabic and English", "الموقع بيتكلم لغتين، والزائر يختار اللي يريحه من زرار واحد.": "The site speaks two languages, and the visitor picks one with a single button.", "لينك جاهز تبعته للزباين، وتعدّل المنتجات والأسعار بنفسك من موبايلك، والدومين لو عايزه.": "A link ready to send to customers, products and prices you edit yourself from your phone, and a domain if you want one."};
  for(var d3k in D3) D[d3k]=D3[d3k];

  var D4={"كمّل معانا على واتساب": "Finish with us on WhatsApp", "اسم المحل (تشوفه في المعاينة)": "Shop name (you will see it in the preview)", "المعاينة مش بتنشر حاجة. لو الشكل عجبك، بنبني الموقع ونسلمهولك على إيميلك.": "The preview publishes nothing. If you like the look, we build the site and hand it to you on your email.", "تكمّل وتستلم": "Talk to us on WhatsApp", "بنبني الموقع ونسلمهولك على إيميلك، وتعدّل المنتجات والأسعار بنفسك بعد كده.": "We build the site and hand it to you on your email; after that you edit products and prices yourself."};
  for(var d4k in D4) D[d4k]=D4[d4k];

  var D5={"دوّر على مجالك": "Search your trade", "مفيش مجال بالاسم ده في الفهرس — اكتبه تحت وإحنا نعمله.": "No trade by that name in the index — type it below and we will build it.", "مجالي مش هنا — اكتبه": "My trade is not here — type it", "اكتب مجال شغلك": "Type your trade", "مثال: محل سمك، مكتب محاماة، حضانة": "For example: fish shop, law office, nursery", "اللي مش هنا بنعمله من الصفر، بنفس الطريقة.": "What is not here we build from scratch, the same way.", "مش في الفهرس — بنبنيه من الصفر بنفس الطريقة.": "Not in the index — we build it from scratch the same way."};
  for(var d5k in D5) D[d5k]=D5[d5k];

  var D6={"أربع محلات نموذجية شغّالة — افتحها من موبايلك.": "Four demo shops, running — open them on your phone.", "دي مواقع عملناها بنفسنا على المنصة، مش مواقع عملاء. كل واحد بيتفتح، فيه منتجات وأسعار وصور، وألوان وتصميم مختلف. دوس على أي واحد وشوفه في تاب لوحده.": "These are sites we built ourselves on the platform, not client sites. Each one opens, with products, prices and photos, in its own colours and layout. Open any of them in its own tab.", "أربع محلات نموذجية شغالة على المنصة، افتح أي واحد منهم وشوفه من موبايلك.": "Four demo shops running on the platform. Open any of them on your phone.", "أربعة منهم هنا، والباقي بيفتح من الكتالوج.": "Four of them here, the rest open from the catalog.","شوف الأول،": "Look first,", "وبعدين ابدأ.": "then start.", "اتفرج على الأنواع في الفهرس، اختار اللي يشبه شغلك، وشوف شكله حي على تليفونك. وبعد كده بس تكتب اسم محلك وتبعتهولنا.": "Browse the trades in the index, pick the one closest to your work, and see it live on your phone. Only then do you type your shop name and send it to us."};
  for(var d6k in D6) D[d6k]=D6[d6k];

  /* الصفحات اللي فيها فهرس وكتالوج: لينكات النافبار وزرار الواتساب وخطوة الواتساب */
  var D8={"اتفرج على الأنواع": "Browse the trades", "كمّل على واتساب": "Continue on WhatsApp", "تكلمنا على واتساب": "Message us on WhatsApp", "بنبني الموقع ونسلمهولك على إيميلك. ولو عايز تعدّل بنفسك بعد كده، بنفعّلهولك.": "We build the site and hand it over on your email. If you want to edit it yourself later, we turn that on for you."};
  for(var d8k in D8) D[d8k]=D8[d8k];

  var D7={"النماذج": "Samples", "أربع محلات نموذجية شغالة، افتح أي واحد منهم من موبايلك.": "Four demo shops, running — open any of them on your phone.", "دي نماذج عملناها بأنشطة مختلفة، مش محلات زباين. كل واحدة صفحة بتفتح، فيها أصناف وأسعار وصور، وبشكل مختلف.": "Demo sites we built across different trades, not client shops. Each one opens with items, prices and photos, in its own look.", "افتحه من موبايلك": "Open it on your phone"};
  for(var d7k in D7) D[d7k]=D7[d7k];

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
