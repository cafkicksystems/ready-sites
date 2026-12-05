/* ready-sites — shared data layer, templates and theme presets */
(function () {
  const SB = {
    url: 'https://qsowtwpnpgbvfhdpeeox.supabase.co',
    key: 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P',
    async rpc(fn, body) {
      const res = await fetch(this.url + '/rest/v1/rpc/' + fn, {
        method: 'POST',
        headers: { apikey: this.key, Authorization: 'Bearer ' + this.key, 'Content-Type': 'application/json' },
        body: JSON.stringify(body || {})
      });
      if (!res.ok) { let t = ''; try { t = await res.text(); } catch (e) {} throw new Error(fn + ' ' + res.status + ' ' + t); }
      const txt = await res.text();
      return txt ? JSON.parse(txt) : null;
    },
    createShop(template, name, theme) { return this.rpc('shop_create', { p_template: template, p_name: name, p_theme: theme }); },
    saveShop(slug, key, shop, products) { return this.rpc('shop_save', { p_slug: slug, p_key: key, p_shop: shop, p_products: products }); },
    getShop(slug) { return this.rpc('shop_public', { p_slug: slug }); },
    admin(slug, key) { return this.rpc('shop_admin', { p_slug: slug, p_key: key }); },
    createOrder(slug, o) {
      return this.rpc('order_create', { p_slug: slug, p_customer: o.customer, p_phone: o.phone, p_address: o.address, p_notes: o.notes, p_items: o.items, p_total: o.total });
    },
    setStatus(slug, key, id, status) { return this.rpc('order_status', { p_slug: slug, p_key: key, p_order: id, p_status: status }); },
    delOrder(slug, key, id) { return this.rpc('order_delete', { p_slug: slug, p_key: key, p_order: id }); }
  };
  window.SB = SB;

  const px = (id) => 'https://images.pexels.com/photos/' + id + '/pexels-photo-' + id + '.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop';
  window.px = px;

  /* look presets: style + colors + layout + font */
  const PRESETS = {
    modern: { name: 'مودرن', primary: '#1f6f5c', bg: '#ffffff', surface: '#f3f6f6', text: '#0f172a', muted: '#5b6770', radius: 18, hero: 'image', font: 'cairo', layout: 'grid', dark: false },
    classic: { name: 'كلاسيك', primary: '#8a4b2a', bg: '#fbf6ef', surface: '#ffffff', text: '#2b2118', muted: '#7a6a58', radius: 8, hero: 'solid', font: 'tajawal', layout: 'grid', dark: false },
    night: { name: 'ليلي', primary: '#d4af37', bg: '#0f1115', surface: '#191d25', text: '#f4f4f5', muted: '#a1a1aa', radius: 14, hero: 'image', font: 'cairo', layout: 'grid', dark: true },
    fresh: { name: 'فاتح', primary: '#0e9488', bg: '#f2fdfb', surface: '#ffffff', text: '#0f2b2a', muted: '#4d6b69', radius: 24, hero: 'split', font: 'tajawal', layout: 'grid', dark: false },
    bold: { name: 'جرافيك', primary: '#e11d48', bg: '#ffffff', surface: '#fff5f6', text: '#1f0a0f', muted: '#6b4a52', radius: 6, hero: 'gradient', font: 'cairo', layout: 'list', dark: false },
    warm: { name: 'دافئ', primary: '#c2410c', bg: '#fff8f1', surface: '#ffffff', text: '#26140b', muted: '#7c5a45', radius: 16, hero: 'image', font: 'tajawal', layout: 'grid', dark: false }
  };
  window.PRESETS = PRESETS;

  const TEMPLATES = {
    barber: {
      label: 'حلاق / صالون', emoji: '✂️', preset: 'modern', accent: '#1f6f5c', hero: px(7518728),
      defaults: { name: 'صالون الأناقة', tagline: 'قص وتصفيف على أعلى مستوى', phone: '01000000000', hours: '10 ص - 11 م', address: 'شارع الهرم، الجيزة' },
      categories: ['قص', 'دقن', 'عناية', 'منتجات'],
      products: [
        { name: 'قص شعر', price: 120, category: 'قص', image: px(7447129), descr: 'قص وتصفيف مع تشطيب' },
        { name: 'قص + دقن', price: 170, category: 'قص', image: px(4625624), descr: 'الباكدج الكامل' },
        { name: 'حلاقة دقن', price: 60, category: 'دقن', image: px(7518727), descr: 'تحديد وتشطيب بالموس' },
        { name: 'غسيل وتصفيف', price: 80, category: 'عناية', image: px(7447128), descr: 'غسيل بشامبو + سيشوار' },
        { name: 'صبغة شعر', price: 250, category: 'قص', image: px(4981479), descr: 'صبغة كاملة بلون من اختيارك' },
        { name: 'ماسك وتنظيف بشرة', price: 150, category: 'عناية', image: px(3993133), descr: 'تنظيف عميق + ماسك' },
        { name: 'أدوات حلاقة', price: 320, category: 'منتجات', image: px(7697208), descr: 'طقم أدوات احترافي' },
        { name: 'زيت شعر', price: 90, category: 'منتجات', image: px(3993311), descr: 'زيت مغذي للشعر' }
      ]
    },
    cafe: {
      label: 'كافيه / مطعم', emoji: '☕', preset: 'warm', accent: '#8a4b2a', hero: px(29255517),
      defaults: { name: 'كافيه الركن', tagline: 'قهوة مختصة وأكل طازة', phone: '01000000000', hours: '8 ص - 1 ص', address: 'شارع 9، المعادي' },
      categories: ['مشروبات', 'ساندوتشات', 'حلويات'],
      products: [
        { name: 'قهوة تركي', price: 40, category: 'مشروبات', image: px(39152139), descr: 'على الرمل' },
        { name: 'كابتشينو', price: 65, category: 'مشروبات', image: px(2013798), descr: 'حجم كبير' },
        { name: 'إسبريسو دبل', price: 50, category: 'مشروبات', image: px(12975714), descr: 'شوت مزدوج' },
        { name: 'عصير برتقال', price: 45, category: 'مشروبات', image: px(8679355), descr: 'طازة 100%' },
        { name: 'كرواسون', price: 35, category: 'حلويات', image: px(30853716), descr: 'بالزبدة' },
        { name: 'ساندوتش جبنة', price: 70, category: 'ساندوتشات', image: px(10681098), descr: 'توست محمص' },
        { name: 'برجر لحم', price: 120, category: 'ساندوتشات', image: px(27373214), descr: 'مع بطاطس' },
        { name: 'تشيز كيك', price: 60, category: 'حلويات', image: px(8813992), descr: 'قطعة' }
      ]
    },
    shop: {
      label: 'سوبر ماركت', emoji: '🛒', preset: 'fresh', accent: '#2a5f9e', hero: px(18121624),
      defaults: { name: 'سوبر ماركت البركة', tagline: 'كل احتياجات البيت لحد باب البيت', phone: '01000000000', hours: '8 ص - 12 م', address: 'فيصل، الجيزة' },
      categories: ['بقالة', 'خضار وفاكهة', 'ألبان', 'منظفات'],
      products: [
        { name: 'أرز 1 كجم', price: 35, category: 'بقالة', image: px(38781904), descr: 'أرز مصري فاخر' },
        { name: 'زيت زيتون 1 لتر', price: 180, category: 'بقالة', image: px(31275833), descr: 'عصرة أولى' },
        { name: 'لبن 1 لتر', price: 32, category: 'ألبان', image: px(3136127), descr: 'طازة' },
        { name: 'بيض (طبق)', price: 75, category: 'ألبان', image: px(6845644), descr: '30 بيضة' },
        { name: 'عيش بلدي', price: 10, category: 'بقالة', image: px(30596423), descr: 'طازة يومي' },
        { name: 'موز', price: 28, category: 'خضار وفاكهة', image: px(18312159), descr: 'كيلو' },
        { name: 'طماطم', price: 15, category: 'خضار وفاكهة', image: px(7656978), descr: 'كيلو' },
        { name: 'منظف أرضيات', price: 55, category: 'منظفات', image: px(5217779), descr: 'برائحة الليمون' }
      ]
    }
  };
  window.TEMPLATES = TEMPLATES;

  window.money = function (n, cur) { return (Number(n) || 0).toLocaleString('ar-EG') + ' ' + (cur || 'ج.م'); };
  window.esc = function (s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  };
  function lum(hex) {
    const h = String(hex || '#000').replace('#', '');
    const f = h.length === 3 ? h.split('').map(c => c + c).join('') : h;
    const r = parseInt(f.substr(0, 2), 16) || 0, g = parseInt(f.substr(2, 2), 16) || 0, b = parseInt(f.substr(4, 2), 16) || 0;
    return (0.299 * r + 0.587 * g + 0.114 * b) / 255;
  }
  window.themeOf = function (t) {
    t = t || {};
    const base = PRESETS[t.preset] || PRESETS.modern;
    return Object.assign({}, base, t, { name: base.name });
  };
  window.applyTheme = function (t) {
    const th = themeOf(t);
    const r = document.documentElement.style;
    r.setProperty('--p', th.primary);
    r.setProperty('--on-p', lum(th.primary) > 0.62 ? '#111827' : '#ffffff');
    r.setProperty('--bg', th.bg);
    r.setProperty('--surface', th.surface);
    r.setProperty('--text', th.text);
    r.setProperty('--muted', th.muted);
    r.setProperty('--radius', th.radius + 'px');
    r.setProperty('--border', th.dark ? 'rgba(255,255,255,.10)' : 'rgba(15,23,42,.09)');
    r.setProperty('--shadow', th.dark ? '0 10px 30px rgba(0,0,0,.45)' : '0 10px 30px rgba(15,23,42,.08)');
    document.documentElement.setAttribute('data-font', th.font || 'cairo');
    document.documentElement.setAttribute('data-dark', th.dark ? '1' : '0');
    document.body.setAttribute('data-hero', th.hero || 'image');
    return th;
  };
  window.qs = function (k) { return new URLSearchParams(location.search).get(k); };
  window.slugFromPath = function () {
    const m = location.pathname.match(/\/s\/([a-z0-9\-]+)/i);
    return m ? m[1] : qs('site');
  };
})();
