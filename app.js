
/* رقم واتساب زر الديمو: مكان واحد بس. فاضي = الزر مش بيظهر خالص (مفيش لينك ميت) */
window.RS_DEMO_WA = '201501015999';
/* ready-sites — shared data layer, templates and theme presets */
(function () {
  const URL_ = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
  const KEY_ = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';
  const SKEY = 'rs_session_v1';
  /* Turnstile: بوابة الحساب. المفتاح العام مش سر — السر في إعدادات Supabase، والتحقق عندهم.
     الصفحة كلها بتحمّل app.js، فالموديول ده بيخدم نافذة الداشبورد و/start و/reset. */
  const TS_KEY = '0x4AAAAAAGrBBuiDBNeqSGT8';
  const CAP = {
    _load: null, _w: new Map(),
    load() {
      if (this._load) return this._load;
      this._load = new Promise((res, rej) => {
        if (window.turnstile) return res(window.turnstile);
        const s = document.createElement('script');
        s.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
        s.async = true; s.defer = true;
        s.onload = () => (window.turnstile ? res(window.turnstile) : rej(new Error('captcha_script')));
        s.onerror = () => rej(new Error('captcha_script'));
        document.head.appendChild(s);
      });
      return this._load;
    },
    /* بتركّب الودجت جوه العنصر وترجّع وظيفة بتقرا التوكن الحالي */
    async mount(el) {
      if (!el) return () => '';
      /* الصفحة بتعيد رسم الفورم، فالعنصر بيتغير. لو اتركب قبل كده على نفس العنصر
         مبنركبش تاني، وإلا بيبقى فيه ودجتين فوق بعض والتوكن بيتقرا من واحد مش التاني. */
      if (el.dataset.capMount) return el.__capGet || (() => '');
      el.dataset.capMount = '1';
      try {
        const ts = await this.load();
        if (!el.dataset.capId) {
          el.dataset.capId = ts.render(el, { sitekey: TS_KEY, language: 'ar', theme: 'dark' });
        }
        /* التوكن اللي بيتبعت فعلاً هو اللي في الخانة المخفية، فبنقراه من هناك الأول */
        el.__capGet = () => {
          try {
            const i = el.querySelector('input[name="cf-turnstile-response"]');
            if (i && i.value) return i.value;
            return ts.getResponse(el.dataset.capId) || '';
          } catch (e) { return ''; }
        };
        return el.__capGet;
      } catch (e) { return () => ''; }
    },
    reset(el) { try { if (el && el.dataset.capId) window.turnstile.reset(el.dataset.capId); } catch (e) {} },
    /* توكن لمرة واحدة في لحظة الضغط. الودجت اللي بيتركّب مع رسم الصفحة بيضيع لما الصفحة
       تعيد رسم الجزء اللي فيه، فبنركّب واحد طازه في نفس اللحظة ونشغّله بنفس الضغطة */
    async tokenOnce(el, ms) {
      if (!el) return '';
      try {
        const ts = await this.load();
        if (el.dataset.capId) { try { ts.remove(el.dataset.capId); } catch (e) {} el.dataset.capId = ''; }
        el.dataset.capId = ts.render(el, { sitekey: TS_KEY, language: 'ar', theme: 'dark', execution: 'execute' });
        try { ts.execute(el.dataset.capId); } catch (e) {}
        const t0 = Date.now(), hard = ms || 25000;
        while (Date.now() - t0 < hard) {
          const i = el.querySelector('input[name="cf-turnstile-response"]');
          const t = (i && i.value) || ts.getResponse(el.dataset.capId) || '';
          if (t) return t;
          await new Promise(r => setTimeout(r, 300));
        }
      } catch (e) {}
      return '';
    },
    /* التوكن بيوصل بعد ثانية أو اتنين من الرسم، فبنستنى بدل ما نبعت طلب ناقص */
    async wait(getter, ms) {
      /* التوكن بيوصل عادة في أول ثانية. لو الودجت مش بيدي توكن خالص (نطاق مش مسجّل عند
         Cloudflare مثلًا) الانتظار الطويل مش بيجيب حاجة — بيسيب الزرار معطّل و«...» ٢٥ ثانية
         وصاحب المحل فاكر إن الصفحة بايظة. بنستنى ٣ ثواني وبنكمّل، والسيرفر هو اللي يقرر. */
      const t0 = Date.now(), hard = Math.min(ms || 12000, 3000);
      while (Date.now() - t0 < hard) {
        const t = getter();
        if (t) return t;
        await new Promise(r => setTimeout(r, 250));
      }
      return '';
    }
  };
  window.RS_CAP = CAP;
  /* owner login: Supabase Auth (email + password), session kept in this browser only */
  const AUTH = {
    get() { try { return JSON.parse(localStorage.getItem(SKEY) || 'null'); } catch (e) { return null; } },
    save(j) {
      const s = { access_token: j.access_token, refresh_token: j.refresh_token, expires_at: Math.floor(Date.now() / 1000) + (j.expires_in || 3600), email: (j.user && j.user.email) || (this.get() || {}).email || '', uid: (j.user && j.user.id) || this.uidFromToken(j.access_token) || '' };
      localStorage.setItem(SKEY, JSON.stringify(s)); this.changed(); return s;
    },
    /* معرّف المستخدم الثابت من توكن الوصول: الإيميل ممكن يتغيّر أو يتعاد استخدامه،
       والمعرّف لأ. الجلسات القديمة اللي اتخزنت قبل كده مالهاش uid، فبنقراه من التوكن. */
    uidFromToken(tok) {
      try {
        const p = String(tok || '').split('.')[1] || '';
        const pad = p.replace(/-/g, '+').replace(/_/g, '/');
        const j = JSON.parse(atob(pad + '==='.slice((pad.length + 3) % 4)));
        return String(j.sub || '');
      } catch (e) { return ''; }
    },
    uid() { const s = this.get(); if (!s) return ''; return s.uid || this.uidFromToken(s.access_token) || ''; },
    /* الجلسة اتغيّرت (دخول، خروج، أو توكن اتجدد): الصفحات اللي بتعرض داتا حساب
       لازم تعرف فورًا وتشيل اللي عندها بدل ما تفضل شايفة داتا حساب تاني */
    changed() { try { window.dispatchEvent(new CustomEvent('rs:auth-change')); } catch (e) {} },
    clear() { try { localStorage.removeItem(SKEY); } catch (e) {} this.changed(); },
    email() { const s = this.get(); return s ? s.email : ''; },
    async call(path, body, cap) {
      const b = cap ? Object.assign({}, body, { captcha_token: cap, gotrue_meta_security: { captcha_token: cap } }) : body;
      const res = await fetch(URL_ + '/auth/v1/' + path, { method: 'POST', headers: { apikey: KEY_, 'Content-Type': 'application/json' }, body: JSON.stringify(b) });
      let j = {}; try { j = await res.json(); } catch (e) {}
      if (!res.ok) { const err = new Error(j.msg || j.error_description || j.message || ('auth ' + res.status)); err.code = j.error_code || j.code || ''; err.status = res.status; throw err; }
      return j;
    },
    async signUp(email, password, cap) {
      /* التأكيد بيتبعت على /welcome: الصفحة دي هي اللي بتقرا اللينك وتحفظ الجلسة،
         عشان صاحب المحل مايتلخبطش بين لينك التأكيد ولينك استرجاع الباسورد */
      const j = await this.call('signup?redirect_to=' + encodeURIComponent(location.origin + '/confirm'), { email: email, password: password }, cap);
      if (!j.access_token) { const e = new Error('confirm email'); e.code = 'confirm'; throw e; }
      return this.save(j);
    },
    async resend(email) {
      const res = await fetch(URL_ + '/auth/v1/resend', { method: 'POST', headers: { apikey: KEY_, 'Content-Type': 'application/json' },
        body: JSON.stringify({ type: 'signup', email: email, redirect_to: location.origin + '/confirm' }) });
      if (!res.ok) { let j = {}; try { j = await res.json(); } catch (e) {} const err = new Error(j.msg || j.message || ('auth ' + res.status)); err.code = j.error_code || ''; err.status = res.status; throw err; }
      return true;
    },
    async signIn(email, password, cap) { return this.save(await this.call('token?grant_type=password', { email: email, password: password }, cap)); },
    async token() {
      const s = this.get(); if (!s) return null;
      if (s.expires_at - Math.floor(Date.now() / 1000) > 60) return s.access_token;
      try { return this.save(await this.call('token?grant_type=refresh_token', { refresh_token: s.refresh_token })).access_token; }
      catch (e) { if (e.status && e.status < 500) this.clear(); return null; }
    },
    /* a stored session can outlive the account: ask the server before showing a signed-in screen */
    async verify() {
      const s = this.get(); if (!s) return false;
      const tok = await this.token(); if (!tok) return false;
      try {
        const res = await fetch(URL_ + '/auth/v1/user', { headers: { apikey: KEY_, Authorization: 'Bearer ' + tok } });
        if (res.status === 401 || res.status === 403) { this.clear(); return false; }
        return true;
      } catch (e) { return true; }
    },
    async recover(email, cap) {
      const body = { email: email, redirect_to: location.origin + '/reset' };
      if (cap) { body.captcha_token = cap; body.gotrue_meta_security = { captcha_token: cap }; }
      const res = await fetch(URL_ + '/auth/v1/recover', { method: 'POST', headers: { apikey: KEY_, 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
      if (!res.ok) { let j = {}; try { j = await res.json(); } catch (e) {} const err = new Error(j.msg || j.error_description || ('auth ' + res.status)); err.code = j.error_code || ''; err.status = res.status; throw err; }
      return true;
    },
    async setPassword(pw) {
      const tok = await AUTH.token();
      if (!tok) { const e = new Error('login'); e.status = 401; throw e; }
      const res = await fetch(URL_ + '/auth/v1/user', { method: 'PUT', headers: { apikey: KEY_, Authorization: 'Bearer ' + tok, 'Content-Type': 'application/json' }, body: JSON.stringify({ password: pw }) });
      if (!res.ok) { let j = {}; try { j = await res.json(); } catch (e) {} const err = new Error(j.msg || j.error_description || ('auth ' + res.status)); err.code = j.error_code || ''; err.status = res.status; throw err; }
      return true;
    },
    /* returns 'ok' | 'expired' | false: an expired recovery link comes back with an
       error in the hash (otp_expired), and that must not look like a good link */
    adoptHash() {
      const raw = (location.hash || '').replace(/^#/, '') || (location.search || '').replace(/^\?/, '');
      if (!raw) return false;
      const q = new URLSearchParams(raw);
      const at = q.get('access_token'), rt = q.get('refresh_token');
      if (!at) {
        const err = q.get('error_code') || q.get('error') || '';
        if (err) { try { history.replaceState(null, '', location.pathname); } catch (e) {} return 'expired'; }
        return false;
      }
      AUTH.save({ access_token: at, refresh_token: rt || '', expires_in: Number(q.get('expires_in') || 3600) });
      try { history.replaceState(null, '', location.pathname); } catch (e) {}
      return 'ok';
    },
    /* a link's token has to still be good: ask the server before showing a password form */
    async linkOk() {
      const tok = await AUTH.token(); if (!tok) return false;
      try {
        const res = await fetch(URL_ + '/auth/v1/user', { headers: { apikey: KEY_, Authorization: 'Bearer ' + tok } });
        if (res.status === 401 || res.status === 403) { this.clear(); return false; }
      } catch (e) { return true; }
      /* لينك اتستخدم قبل كده: التوكن اللي جواه بيفضل شغال ساعة بعد ما الباسورد يتغير،
         فبنرفض أي توكن أقدم من آخر تغيير باسورد لنفس الحساب */
      try {
        const iat = this.issuedAt(tok);
        if (iat) {
          const r = await fetch(URL_ + '/rest/v1/rpc/rs_link_still_valid', {
            method: 'POST',
            headers: { apikey: KEY_, Authorization: 'Bearer ' + tok, 'Content-Type': 'application/json' },
            body: JSON.stringify({ p_issued_at: new Date(iat * 1000).toISOString() })
          });
          if (r.ok) {
            const ok = await r.json();
            if (ok === false) { this.clear(); return false; }
          }
        }
      } catch (e) { /* the check must never lock a real owner out of a fresh link */ }
      return true;
    },
    /* وقت إصدار التوكن من غير أي مكتبة: الهيدر والحمولة base64url */
    issuedAt(tok) {
      try {
        const part = String(tok).split('.')[1] || '';
        const pad = part.replace(/-/g, '+').replace(/_/g, '/');
        const json = JSON.parse(atob(pad + '==='.slice((pad.length + 3) % 4)));
        return Number(json.iat) || 0;
      } catch (e) { return 0; }
    },
    /* بعد ما الباسورد يتغير: سجّل الوقت عشان نفس اللينك ما يفتحش تاني */
    async markPasswordReset() {
      try {
        const tok = await AUTH.token(); if (!tok) return false;
        const res = await fetch(URL_ + '/rest/v1/rpc/rs_password_reset_mark', {
          method: 'POST',
          headers: { apikey: KEY_, Authorization: 'Bearer ' + tok, 'Content-Type': 'application/json' },
          body: '{}'
        });
        return res.ok;
      } catch (e) { return false; }
    },
    /* a password change has to end every other session, not only this browser */
    async signOutEverywhere() {
      const s = this.get(); this.clear();
      if (!s) return true;
      try {
        const res = await fetch(URL_ + '/auth/v1/logout?scope=global', { method: 'POST', headers: { apikey: KEY_, Authorization: 'Bearer ' + s.access_token } });
        return res.ok;
      } catch (e) { return false; }
    },
    async signOut() {
      const s = this.get(); this.clear();
      if (s) { try { await fetch(URL_ + '/auth/v1/logout', { method: 'POST', headers: { apikey: KEY_, Authorization: 'Bearer ' + s.access_token } }); } catch (e) {} }
    }
  };
  /* phone photo -> resized jpeg -> storage; returns a public url */
  async function shrinkImage(file) {
    /* ملف اسمه .jpg ومش صورة حقيقية كان بيعدي: createImageBitmap بيرمي، والكود كان بيرجّع
       الملف زي ما هو فيترفع ويطلع مكان الصورة مربع مكسور. دلوقتي بنرفضه من الأول. */
    const bad = () => { const e = new Error('decode'); e.code = 'type'; return e; };
    /* صور الآيفون بتطلع HEIC ومتصفحات كتير مش بتفكها: بنقول للمالك يعمل إيه بدل
       رسالة عامة، قبل ما نجرب نفكها أصلاً */
    if (/heic|heif/i.test(file.type || '') || /\.heic$|\.heif$/i.test(file.name || '')) {
      const e = new Error('heic'); e.code = 'heic'; throw e;
    }
    let bmp;
    try { bmp = await createImageBitmap(file); } catch (e) { throw bad(); }
    if (!bmp || !bmp.width || !bmp.height) throw bad();
    const max = 1000;
    const k = Math.min(1, max / Math.max(bmp.width, bmp.height));
    const w = Math.max(1, Math.round(bmp.width * k)), h = Math.max(1, Math.round(bmp.height * k));
    const c = document.createElement('canvas'); c.width = w; c.height = h;
    c.getContext('2d').drawImage(bmp, 0, 0, w, h);
    const blob = await new Promise(r => c.toBlob(r, 'image/jpeg', 0.8));
    if (!blob) throw bad();
    return blob;
  }
  const SB = {
    url: URL_, key: KEY_, auth: AUTH,
    async rpc(fn, body, authed) {
      let bearer = KEY_;
      if (authed) { bearer = await AUTH.token(); if (!bearer) { const e = new Error('login required'); e.status = 401; throw e; } }
      const res = await fetch(this.url + '/rest/v1/rpc/' + fn, {
        method: 'POST',
        headers: { apikey: this.key, Authorization: 'Bearer ' + bearer, 'Content-Type': 'application/json' },
        body: JSON.stringify(body || {})
      });
      if (!res.ok) {
        let t = ''; try { t = await res.text(); } catch (e) {}
        /* جلسة صالحة لحساب مش موجود: السيرفر بيرد 401 أو FK على users.
           الاتنين مش هينفع معاهم إعادة المحاولة، فلازم نطلّع اللي داخل. */
        const dead = res.status === 401 || (res.status === 409 && /23503/.test(t) && /users|owner_user/.test(t));
        if (authed && dead) authExpired();
        const e = new Error(fn + ' ' + res.status + ' ' + t); e.status = res.status;
        if (authed && dead) e.deadSession = true;
        throw e;
      }
      const txt = await res.text();
      return txt ? JSON.parse(txt) : null;
    },
    /* إنشاء محل من غير حساب هو اللي بيتفارم بالبوتات، فالبوابة على السيرفر:
       /api/create-shop بيتحقق من توكن Cloudflare الأول وبعدين بينادي shop_create بتوكن صاحب المحل */
    async createShop(template, name, theme, capToken, action) {
      const bearer = await AUTH.token();
      if (!bearer) { const e = new Error('login required'); e.status = 401; throw e; }
      const r = await fetch('/api/create-shop', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + bearer },
        body: JSON.stringify({ token: capToken || '', template: template || '', name: name || '', theme: theme || {}, action: action || '' }) });
      let j = null; try { j = await r.json(); } catch (e) { j = null; }
      if (!j) { const e = new Error('create_failed'); throw e; }
      if (j.error === 'captcha_failed' || j.error === 'captcha_required') { const e = new Error('captcha'); e.code = 'captcha'; throw e; }
      return j;
    },
    saveShop(slug, shop, products) { return this.rpc('shop_save', { p_slug: slug, p_shop: shop, p_products: products }, true); },
    /* الأرقام اختيار على المحل نفسه، مش على الثيم: عشان كده ليها نداء لوحدها */
    numStyleSet(slug, style) { return this.rpc('shop_num_style_set', { p_slug: slug, p_style: style }, true); },
    /* نوع النشاط بعد الإنشاء: القاعدة هي اللي بتقرر مسموح ولا مرفوض (db/shop-kind-set.sql) */
    kindSet(slug, template) { return this.rpc('shop_kind_set', { p_slug: slug, p_template: template }, true); },
    getShop(slug) { return this.rpc('shop_public', { p_slug: slug }); },
    setHandle(slug, handle) { return this.rpc('shop_handle_set', { p_slug: slug, p_handle: handle }, true); },
    /* منيو بس من غير سلة: بيشغلها ويطفيها صاحب المحل */
    setMenu(slug, on) { return this.rpc('shop_menu_set', { p_slug: slug, p_on: !!on }, true); },
    settings() { return this.rpc('settings_public', {}); },
    shopPay(slug) { return this.rpc('shop_pay', { p_slug: slug }); },
    orderPayProof(code, phone, path, method) { return this.rpc('order_pay_proof', { p_code: code, p_phone: phone, p_path: path, p_method: method || '' }); },
    payVerify(slug, id, ok, reason) { return this.rpc('order_pay_verify', { p_slug: slug, p_id: id, p_ok: !!ok, p_reason: reason || '' }, true); },
    shipSet(slug, freeOver) { return this.rpc('shop_ship_set', { p_slug: slug, p_free_over: Number(freeOver) || 0 }, true); },
    /* cash-on-delivery surcharge: owner only, the server clamps it */
    codSet(slug, fee) { return this.rpc('shop_cod_set', { p_slug: slug, p_fee: Number(fee) || 0 }, true); },
    paySet(slug, methods, handle, note) { return this.rpc('shop_pay_set', { p_slug: slug, p_methods: methods || [], p_handle: handle || '', p_note: note || '' }, true); },
    payQueue(slug) { return this.rpc('shop_pay_queue', { p_slug: slug }, true); },
    /* اشتراك تنبيهات الجهاز: صاحب المحل بس هو اللي يقدر يسجله أو يشيله */
    pushSave(slug, endpoint, p256dh, auth, ua) { return this.rpc('push_sub_save', { p_slug: slug, p_endpoint: endpoint, p_p256dh: p256dh, p_auth: auth, p_ua: ua || '' }, true); },
    pushDrop(endpoint) { return this.rpc('push_sub_drop', { p_endpoint: endpoint }, true); },
    /* حالة تذكيرات الحجوزات لصاحب المحل: قراءة بس، وبتعدّي على نفس بوابة صاحب المحل في القاعدة */
    reminderHealth(slug) { return this.rpc('booking_reminder_health', { p_slug: slug, p_hours: 24 }, true); },
    /* العميل بينادي الدالة بعد الطلب، وهي اللي توقّظ جهاز صاحب المحل */
    async notifyOwner(code, phone, slug, title, text) {
      try{ const r=await fetch('/api/push-notify',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({code,phone,slug,title,text})}); return await r.json(); }catch(e){ return null; }
    },
    /* a receipt is other people's payment data: it goes into a private bucket under the
       order code, and only the owning shop can ever read it back, with its own token */
    async uploadReceipt(code, phone, file) {
      const ext = file.type === 'image/png' ? 'png' : (file.type === 'image/webp' ? 'webp' : 'jpg');
      /* الرقم في المسار: سياسة الرفع بقت بتطلب كود + رقم، فمش أي حد يعرف كود يقدر يرفع.
         أول جزء من المسار فضل الكود زي ما هو، عشان قراءة الإيصال وحذفه لصاحب المحل ما تتغيرش. */
      const ph = String(phone || '').replace(/\D/g, '');
      const path = String(code).toUpperCase() + '/' + ph + '-' + Date.now() + '.' + ext;
      const res = await fetch(this.url + '/storage/v1/object/receipts/' + path, {
        method: 'POST',
        headers: { apikey: this.key, Authorization: 'Bearer ' + this.key, 'Content-Type': file.type || 'image/jpeg' },
        body: file
      });
      if (!res.ok) { let tx = ''; try { tx = await res.text(); } catch (e) {} const er = new Error('upload ' + res.status + ' ' + tx); er.status = res.status; throw er; }
      return path;
    },
    async receiptBlob(path) {
      const bearer = await AUTH.token(); if (!bearer) { const e = new Error('login required'); e.status = 401; throw e; }
      const res = await fetch(this.url + '/storage/v1/object/receipts/' + path, { headers: { apikey: this.key, Authorization: 'Bearer ' + bearer } });
      if (!res.ok) { const e = new Error('receipt ' + res.status); e.status = res.status; throw e; }
      return await res.blob();
    },
    leadCreate(p) { return this.rpc('lead_create', { p: p, p_hp: HP() }); },
    /* آخر حالة لاختيارات صاحب المحل على حسابه (صف واحد لكل مستخدم)، مش سجل بيطول */
    leadUpsert(p) { return this.rpc('lead_upsert', { p: p }, true); },
    /* قراءة الاختيارات المحفوظة على الحساب — الصفحة بتحتاجها عشان ترجّع الزائر لاختياراته */
    leadGet() { return this.rpc('lead_get', {}, true); },
    async uploadImage(file, slug) {
      if (!file || !/^image\//.test(file.type || '')) { const e = new Error('type'); e.code = 'type'; throw e; }
      /* phone photos are often 4-10 MB; the browser shrinks them before upload, so only
         refuse something absurd. The real limit is checked after shrinking, below. */
      if (file.size > 60 * 1024 * 1024) { const e = new Error('huge'); e.code = 'huge'; throw e; }
      const blob = await shrinkImage(file);
      if (!/^image\/(jpeg|png)$/.test(blob.type || '')) { const e = new Error('type'); e.code = 'type'; throw e; }
      if (blob.size > 4 * 1024 * 1024) { const e = new Error('size'); e.code = 'size'; throw e; }
      const tok = await AUTH.token();
      if (!tok) { const e = new Error('login'); e.status = 401; throw e; }
      const ext = blob.type === 'image/png' ? 'png' : 'jpg';
      const path = String(slug).replace(/[^a-z0-9-]/gi, '') + '/' + Date.now().toString(36) + Math.random().toString(36).slice(2, 7) + '.' + ext;
      const res = await fetch(URL_ + '/storage/v1/object/shop-images/' + path, {
        method: 'POST',
        headers: { apikey: KEY_, Authorization: 'Bearer ' + tok, 'Content-Type': blob.type, 'cache-control': 'public, max-age=31536000' },
        body: blob
      });
      if (!res.ok) { let t = ''; try { t = await res.text(); } catch (e) {} if (res.status === 401) authExpired(); const e = new Error('upload ' + res.status + ' ' + t); e.status = res.status; throw e; }
      return URL_ + '/storage/v1/object/public/shop-images/' + path;
    },
    /* كارت المشاركة: من نفس صورة الغلاف بنعمل قص عريض 1200×630 في المتصفح قبل الرفع،
       عشان واتساب يفتح كارت مرتب بدل ما يقص الصورة بنفسه على مزاجه. */
    async uploadOg(file, slug) {
      const img = await new Promise((res, rej) => {
        const i = new Image();
        const u = URL.createObjectURL(file);
        i.onload = () => { URL.revokeObjectURL(u); res(i); };
        i.onerror = () => { URL.revokeObjectURL(u); const e = new Error('image'); e.code = 'type'; rej(e); };
        i.src = u;
      });
      const W = 1200, H = 630;
      const cv = document.createElement('canvas'); cv.width = W; cv.height = H;
      const ctx = cv.getContext('2d');
      const sc = Math.max(W / img.naturalWidth, H / img.naturalHeight);
      const w = img.naturalWidth * sc, h = img.naturalHeight * sc;
      ctx.drawImage(img, (W - w) / 2, (H - h) / 2, w, h);
      const blob = await new Promise(res => cv.toBlob(res, 'image/jpeg', 0.86));
      if (!blob) { const e = new Error('canvas'); e.code = 'type'; throw e; }
      const tok = await AUTH.token();
      if (!tok) { const e = new Error('login'); e.status = 401; throw e; }
      const path = String(slug).replace(/[^a-z0-9-]/gi, '') + '/og-' + Date.now().toString(36) + Math.random().toString(36).slice(2, 6) + '.jpg';
      const res = await fetch(URL_ + '/storage/v1/object/shop-images/' + path, {
        method: 'POST',
        headers: { apikey: KEY_, Authorization: 'Bearer ' + tok, 'Content-Type': 'image/jpeg', 'cache-control': 'public, max-age=31536000' },
        body: blob
      });
      if (!res.ok) { const e = new Error('og ' + res.status); e.status = res.status; throw e; }
      return URL_ + '/storage/v1/object/public/shop-images/' + path;
    },
    /* ملفات المحل: الحذف مسموح لصاحب المحل وحده، فالملف لازم يتمسح قبل ما الصف يختفي */
    async deleteFiles(bucket, paths) {
      const list = (paths || []).filter(Boolean);
      if (!list.length) return 0;
      const tok = await AUTH.token(); if (!tok) throw new Error('login');
      const res = await fetch(URL_ + '/storage/v1/object/' + bucket, {
        method: 'DELETE',
        headers: { apikey: KEY_, Authorization: 'Bearer ' + tok, 'Content-Type': 'application/json' },
        body: JSON.stringify({ prefixes: list })
      });
      if (!res.ok) throw new Error('delete ' + res.status);
      let done = []; try { done = await res.json(); } catch (e) {}
      return Array.isArray(done) ? done.length : 0;
    },
    /* مسار الصورة جوه bucket shop-images، من الرابط العام */
    imagePath(url) {
      const m = String(url || '').match(/\/storage\/v1\/object\/public\/shop-images\/(.+)$/);
      return m ? m[1] : '';
    },
    admin(slug) { return this.rpc('shop_admin', { p_slug: slug }, true); },
    mine() { return this.rpc('shop_mine', {}, true); },
    claim(slug, key) { return this.rpc('shop_claim', { p_slug: slug, p_key: key }, true); },
    /* deleting a shop needs its exact name typed, and only the owner can do it */
    /* حذف المحل لازم ياخد ملفاته معاه. سياسات الـ bucket بتسمح لصاحب المحل وحده
       بالحذف، والصلاحية دي بتختفي بمجرد ما صف المحل يتمسح - فالصور والإيصالات
       بتتمسح الأول، والمحل ما يتمسحش غير لما نتأكد إن الـ bucket فضي. */
    async deleteShopFiles(slug) {
      const tok = await AUTH.token(); if (!tok) throw new Error('login');
      const hdr = { apikey: KEY_, Authorization: 'Bearer ' + tok, 'Content-Type': 'application/json' };
      const list = async (bucket, prefix) => {
        const res = await fetch(URL_ + '/storage/v1/object/list/' + bucket, {
          method: 'POST', headers: hdr, body: JSON.stringify({ prefix: prefix, limit: 1000 })
        });
        if (!res.ok) throw new Error('list ' + res.status);
        const rows = await res.json();
        return (rows || []).filter(o => o && o.id && o.name).map(o => prefix.replace(/\/$/, '') + '/' + o.name);
      };
      const remove = async (bucket, paths) => {
        if (!paths.length) return;
        const res = await fetch(URL_ + '/storage/v1/object/' + bucket, {
          method: 'DELETE', headers: hdr, body: JSON.stringify({ prefixes: paths })
        });
        if (!res.ok) throw new Error('delete ' + res.status);
      };
      const files = await this.rpc('shop_files', { p_slug: slug }, true);
      const codes = ((files && files.codes) || []).map(c => String(c).toUpperCase());
      const imgs = await list('shop-images', slug + '/');
      const recs = [];
      for (const c of codes) recs.push(...(await list('receipts', c + '/')));
      await remove('shop-images', imgs);
      await remove('receipts', recs);
      /* قراءة تانية: أي ملف فضل يعني نقف ونسب المحل زي ما هو */
      let left = (await list('shop-images', slug + '/')).length;
      for (const c of codes) left += (await list('receipts', c + '/')).length;
      if (left > 0) { const e = new Error('files_left'); e.left = left; throw e; }
      return { ok: true, images: imgs.length, receipts: recs.length };
    },
    /* the browser sends only product ids and quantities; the server prices the order */
    /* كم محاولة طلب اتقفلت بسقف الحماية في آخر 24 ساعة (للمالك بس) */
    blockedCount(slug) { return this.rpc('shop_blocked_count', { p_slug: slug }, true); },
    createOrder(slug, o) {
      return this.rpc(o.seen_total==null?'order_create_attempt':'order_create_attempt_v2', { ...(o.seen_total==null?{}:{p_seen_total:o.seen_total}), p_attempt:o.attempt, p_slug: slug, p_customer: o.customer, p_phone: o.phone, p_address: o.address, p_notes: o.notes, p_items: o.items, p_pickup: !!o.pickup, p_area: o.area || null, p_when: o.when || null, p_coupon: o.coupon || null, p_pay_method: o.pay_method || 'cash', p_mode: o.mode || null, p_table: o.table || null, p_hp: HP() });
    },
    /* discount codes: the browser only sends the code, the server prices the discount */
    couponCheck(slug, code, sub) { return this.rpc('coupon_check', { p_slug: slug, p_code: code, p_sub: sub }); },
    coupons(slug) { return this.rpc('coupon_list', { p_slug: slug }, true); },
    couponSave(slug, c) { return this.rpc('coupon_save', { p_slug: slug, p: c }, true); },
    couponDelete(slug, id) { return this.rpc('coupon_delete', { p_slug: slug, p_id: id }, true); },
    /* reviews: the customer rates a delivered order, the owner decides what is published */
    dineInSet(slug, on) { return this.rpc('shop_dine_in_set', { p_slug: slug, p_on: !!on }, true); },
    tablesGet(slug) { return this.rpc('shop_tables_get', { p_slug: slug }); },
    tablesSet(slug, n) { return this.rpc('shop_table_count_set', { p_slug: slug, p_count: Number(n)||0 }, true); },
    reviewCreate(slug, r) { return this.rpc('review_create', { p_slug: slug, p_code: r.code, p_phone: r.phone, p_rating: r.rating, p_text: r.text || '', p_name: r.name || '' }); },
    /* نفس التقييم بس للمواعيد والإيجار: بيتفتح بعد ما الحاجة تحصل، والمالك هو اللي بينشر */
    reviewCreateBooking(slug, r) { return this.rpc('review_create_booking', { p_slug: slug, p_code: r.code, p_phone: r.phone, p_rating: r.rating, p_text: r.text || '' }); },
    reviewCreateRental(slug, r) { return this.rpc('review_create_rental', { p_slug: slug, p_code: r.code, p_phone: r.phone, p_rating: r.rating, p_text: r.text || '' }); },
    reviewList(slug) { return this.rpc('review_list', { p_slug: slug }, true); },
    reviewSet(slug, id, approved) { return this.rpc('review_set', { p_slug: slug, p_id: id, p_approved: !!approved }, true); },
    reviewDelete(slug, id) { return this.rpc('review_delete', { p_slug: slug, p_id: id }, true); },
    reviewReply(slug, id, text) { return this.rpc('review_reply', { p_slug: slug, p_id: id, p_text: text || '' }, true); },
    setStatus(slug, id, status) { return this.rpc('order_status', { p_slug: slug, p_order: id, p_status: status }, true); },
    delOrder(slug, id) { return this.rpc('order_delete', { p_slug: slug, p_order: id }, true); },
    /* customer side: order number + last 4 digits of the phone */
    trackOrder(code, phone, slug) { return this.rpc('order_track', { p_code: code, p_phone: phone, p_slug: slug || null }); },
    bookingPaid(slug, id, paid) { return this.rpc('booking_paid', { p_slug: slug, p_id: id, p_paid: !!paid }, true); },
    bookingTrack(code, phone, slug) { return this.rpc('booking_track', { p_code: code, p_phone: phone, p_slug: slug || null }); },
    bookingCancel(code, phone, slug, reason) { return this.rpc('booking_cancel', { p_code: code, p_phone: phone, p_slug: slug || null, p_reason: reason || null }); },
    /* حجز مدفوع اتلغى من العميل: قايمة لصاحب المحل لحد ما يقرر، وعلامة إنه شافه واتصرف */
    paidCancels(slug) { return this.rpc('booking_paid_cancels', { p_slug: slug }, true); },
    paidCancelDone(slug, id, kind, refunded) { return this.rpc('booking_paid_cancel_done', { p_slug: slug, p_id: id, p_kind: kind || 'booking', p_refunded: refunded === true ? true : (refunded === false ? false : null) }, true); },
    paidCancelsHandled(slug) { return this.rpc('booking_paid_cancels_handled', { p_slug: slug }, true); },
    /* إلغاء حجز الوحدة من العميل — نفس حق المواعيد */
    rentalCancel(code, phone, slug, reason) { return this.rpc('rental_cancel', { p_code: code, p_phone: phone, p_slug: slug || null, p_reason: reason || null }); },
    /* rentals: units booked by date range */
    rentalPublic(slug) { return this.rpc('rental_public', { p_slug: slug }); },
    rentalTrack(code, phone, slug) { return this.rpc('rental_track', { p_code: code, p_phone: phone, p_slug: slug || null }); },
    rentalBook(slug, b) {
      return this.rpc('rental_book', { p_slug: slug, p_unit: b.unit, p_from: b.from, p_to: b.to, p_customer: b.customer, p_phone: b.phone, p_notes: b.notes });
    },
    rentalAdmin(slug) { return this.rpc('rental_admin', { p_slug: slug }, true); },
    rentalStatus(slug, id, status) { return this.rpc('rental_status', { p_slug: slug, p_id: id, p_status: status }, true); },
    rentalDelete(slug, id) { return this.rpc('rental_delete', { p_slug: slug, p_id: id }, true); },
    rentalBlock(slug, b) { return this.rpc('rental_block', { p_slug: slug, p_unit: b.unit, p_from: b.from, p_to: b.to, p_note: b.note }, true); },
    /* booking verticals: appointments with a time, a duration and a staff member */
    bookingPublic(slug) { return this.rpc('booking_public', { p_slug: slug }); },
    bookingCreate(slug, b) { return this.rpc('booking_create', { p_slug: slug, p_service: b.service, p_date: b.date, p_time: b.time, p_staff: b.staff || '', p_customer: b.customer, p_phone: b.phone, p_notes: b.notes || '', p_hp: HP() }); },
    bookingCreateMulti(slug, b) { return this.rpc('booking_create_multi', { p_slug: slug, p_services: b.services, p_date: b.date, p_time: b.time, p_staff: b.staff || '', p_customer: b.customer, p_phone: b.phone, p_notes: b.notes || '', p_hp: HP(), p_party: Math.max(Number(b.party)||1,1) }); },
    bookingAdmin(slug) { return this.rpc('booking_admin', { p_slug: slug }, true); },
    bookingStatus(slug, id, status) { return this.rpc('booking_status', { p_slug: slug, p_id: id, p_status: status }, true); },
    bookingMove(slug, id, date, time, staff) { return this.rpc('booking_reschedule', { p_slug: slug, p_id: id, p_date: date, p_time: time, p_staff: staff || '' }, true); },
    bookingPartyAdd(slug, id, extra) { return this.rpc('booking_party_add', { p_slug: slug, p_id: id, p_extra: extra || 1 }, true); },
    bookingDelete(slug, id) { return this.rpc('booking_delete', { p_slug: slug, p_id: id }, true); },
    bookingSettings(slug, settings) { return this.rpc('booking_settings_save', { p_slug: slug, p_settings: settings }, true); },
    /* F-11P: الفتح المقصود ليوم كان مقفول بالإشارة القديمة — بيشيل الأيام دي بس، ومابيضيفش */
    hoursReopen(slug, days) { return this.rpc('shop_hours_reopen', { p_slug: slug, p_days: days }, true); },
    rentalUnblock(slug, id) { return this.rpc('rental_unblock', { p_slug: slug, p_id: id }, true); },
    /* حالة الدفع في الإيجار بنفس شكل المواعيد، عشان الشاشتين يبقوا حاجة واحدة */
    rentalPaid(slug, id, paid) { return this.rpc('rental_paid', { p_slug: slug, p_id: id, p_paid: paid }, true); },
    rentalRefunded(slug, id, refunded) { return this.rpc('rental_refunded', { p_slug: slug, p_id: id, p_refunded: refunded }, true); }
  };
  window.SB = SB;
  /* the session died under the owner: drop it and tell the page, so it can ask for a fresh login
     instead of leaving them with a bare "we can't save" on every try */
  function authExpired() {
    AUTH.clear();
    try { window.dispatchEvent(new CustomEvent('rs:auth-expired')); } catch (e) {}
  }
  /* login / signup modal, resolves when the owner is signed in */
  /* نصوص نافذة الدخول: من القاموس لو الصفحة محمّلة i18n.js، وإلا العربي زي ما هو
     (الصفحة الرئيسية والداشبورد مش محمّلين القاموس لسه) */
  /* القاموس بيرجع المفتاح نفسه لو مش لاقيه — لو حصل كده بنعرض العربي المكتوب جنبه
     بدل ما المستخدم يشوف au.waitTitle على الشاشة */
  const TT = function (k, ar) { try { const v = window.RS_T && RS_T(k); return (v && v !== k) ? v : ar; } catch (e) { return ar; } };
  window.AuthUI = {
    open(opts) {
      opts = opts || {};
      return new Promise(function (resolve, reject) {
        let mode = opts.mode || 'in';
        const wrap = document.createElement('div');
        wrap.id = 'authModal';
        wrap.setAttribute('dir', (window.RS_LANG && RS_LANG() === 'en') ? 'ltr' : 'rtl');
        wrap.style.cssText = 'position:fixed;inset:0;z-index:9999;display:flex;align-items:center;justify-content:center;background:rgba(6,5,4,.74);backdrop-filter:blur(6px) saturate(.9);padding:16px;font-family:inherit';
        document.body.appendChild(wrap);
        var st=document.createElement('style'); st.textContent='#authModal input,#authModal textarea{background:#0b0a09 !important;color:#f4f2ed !important;border:1px solid #2a2724 !important;caret-color:#ff5a1f}'+'#authModal input::placeholder{color:#6f6c68}';wrap.appendChild(st);
        const msgs = {
          'invalid_credentials': TT('au.errCred', 'الايميل أو الباسورد غلط'),
          'user_already_exists': TT('au.errExists', 'الايميل ده مسجل قبل كده، سجل دخول'),
          'weak_password': TT('au.errWeak', 'الباسورد ضعيف، اكتب 8 حروف أو أكتر'),
          'over_request_rate_limit': TT('au.errRate', 'محاولات كتير، استنى شوية وجرب تاني'),
          'over_email_send_rate_limit': TT('au.errRate', 'محاولات كتير، استنى شوية وجرب تاني'),
          'email_address_invalid': TT('au.errEmail', 'الايميل مش صحيح'),
          'confirm': TT('au.errConfirm', 'لازم تأكيد الايميل'),
          'captcha_failed': TT('au.errCaptcha', 'التأكيد الأمني مش مظبوط — علّم الخانة اللي فوق وجرب تاني'),
          'captcha_missing': TT('au.errCaptcha', 'التأكيد الأمني مش مظبوط — علّم الخانة اللي فوق وجرب تاني')
        };
        /* شاشة التأكيد: بعد إنشاء الحساب مفيش جلسة، فلازم نقول إن رسالة اتلزم تتبعت،
           ومكانش ينفع نعرضها كخطأ — صاحب المحل كان هيقفل الصفحة ويفتكر الموقع باظ */
        function paintConfirm(email, waiting) {
          wrap.innerHTML = '<div style="background:#141312;color:#f4f2ed;border:1px solid #2a2724;border-radius:18px;max-width:380px;width:100%;padding:24px;box-shadow:0 24px 70px rgba(0,0,0,.65)">' +
            '<h2 style="margin:0 0 6px;font-size:1.25rem">' + (waiting ? TT('au.waitTitle','حسابك مستني تأكيد') : TT('au.confTitle','فعّل حسابك')) + '</h2>' +
            '<p style="margin:0 0 12px;color:#9c9c9c;font-size:.9rem;line-height:1.6">' +
              (waiting
                ? TT('au.waitBody','الحساب موجود بس الإيميل لسه مش متأكد، فمش هينفع تدخل قبل ما تفتح لينك التأكيد. لو الرسالة مش عندك، ابعت واحدة جديدة.').replace('{e}', '<b dir="ltr">' + email + '</b>')
                : TT('au.confBody','بعتنالك رسالة تأكيد على {e}. افتح اللينك اللي جواها، وبعدها سجّل دخول.').replace('{e}', '<b dir="ltr">' + email + '</b>')) + '</p>' +
            '<p style="margin:0 0 14px;color:#9c9c9c;font-size:.8rem">' + TT('au.confFrom','الرسالة بتيجي من كاف كيك سيستمز على جيميل — لو مش لاقيها شوف السبام.') + '</p>' +
            '<div id="aErr" role="alert" style="color:#4ade80;font-size:.85rem;min-height:1.2em;margin-bottom:8px"></div>' +
            '<button id="aAgain" type="button" style="width:100%;padding:12px;border:0;border-radius:10px;background:#ff5a1f;color:#0b0a09;font:inherit;font-weight:700;cursor:pointer">' + TT('au.confAgain','ابعت الرسالة تاني') + '</button>' +
            '<button id="aToIn" type="button" style="width:100%;margin-top:8px;padding:8px;border:0;background:none;color:var(--muted);font:inherit;font-size:.85rem;cursor:pointer">' + TT('au.toIn','عندي حساب، تسجيل دخول') + '</button>' +
            '</div>';
          try{ [].forEach.call(wrap.querySelectorAll('input'),function(el){el.style.setProperty('background','#0b0a09','important');el.style.setProperty('color','#f4f2ed','important');el.style.setProperty('border','1px solid #2a2724','important');}); }catch(e){}
          wrap.querySelector('#aToIn').onclick = function () { mode = 'in'; paint(); const em = wrap.querySelector('#aEmail'); if (em) em.value = email; };
          wrap.querySelector('#aAgain').onclick = async function () {
            const b = wrap.querySelector('#aAgain'); b.disabled = true; b.textContent = '...';
            try {
              await SB.auth.resend(email);
              const e2 = wrap.querySelector('#aErr'); e2.style.color = '#15803d';
              e2.textContent = TT('au.confSent','بعتنالك الرسالة تاني على {e}').replace('{e}', email);
            } catch (e) {
              const e2 = wrap.querySelector('#aErr'); e2.style.color = '#b91c1c';
              e2.textContent = (e.status === 429) ? TT('au.errRate','محاولات كتير، استنى شوية وجرب تاني') : TT('au.confFail','مش قادرين نبعت دلوقتي — جرب تاني بعد شوية');
            }
            b.disabled = false; b.textContent = TT('au.confAgain','ابعت الرسالة تاني');
          };
        }
        function paint(err) {
          const up = mode === 'up';
          wrap.innerHTML = '<form id="authForm" style="background:#141312;color:#f4f2ed;border:1px solid #2a2724;border-radius:18px;max-width:380px;width:100%;padding:24px;box-shadow:0 24px 70px rgba(0,0,0,.65)">' +
            '<h2 style="margin:0 0 4px;font-size:1.25rem">' + (up ? TT('au.upTitle','إنشاء حساب صاحب محل') : TT('au.inTitle','تسجيل دخول صاحب المحل')) + '</h2>' +
            '<p style="margin:0 0 14px;color:#9c9c9c;font-size:.85rem"><span id="aNote"></span></p>' +
            '<label style="font-size:.8rem">' + TT('au.email','الايميل') + '</label><input id="aEmail" type="email" autocomplete="email" required style="width:100%;box-sizing:border-box;margin:4px 0 10px;padding:11px;border:1px solid #2a2724;background:#0b0a09;color:#f4f2ed;border-radius:10px;font:inherit;direction:ltr;background:#f7f9f9">' +
            '<label style="font-size:.8rem">' + TT('au.pass','الباسورد') + '</label><input id="aPass" type="password" autocomplete="' + (up ? 'new-password' : 'current-password') + '" minlength="8" required style="width:100%;box-sizing:border-box;margin:4px 0 10px;padding:11px;border:1px solid #2a2724;background:#0b0a09;color:#f4f2ed;border-radius:10px;font:inherit;direction:ltr;background:#f7f9f9">' +
            '<div id="aCap" style="margin:0 0 10px"></div>' +
            '<div id="aErr" role="alert" style="color:#ff6b57;font-size:.85rem;min-height:1.2em;margin-bottom:8px"></div>' +
            '<button id="aGo" type="submit" style="width:100%;padding:12px;border:0;border-radius:10px;background:#ff5a1f;color:#0b0a09;font:inherit;font-weight:700;cursor:pointer">' + (up ? TT('au.upBtn','إنشاء الحساب') : TT('au.inBtn','دخول')) + '</button>' +
            (!up ? '<button id="aFg" type="button" style="width:100%;margin-top:2px;padding:6px;border:0;background:none;color:#ff5a1f;font:inherit;font-size:.85rem;font-weight:700;cursor:pointer;text-decoration:none">' + TT('au.forgot','نسيت الباسورد؟') + '</button>' : '') + '<button id="aSw" type="button" style="width:100%;margin-top:8px;padding:8px;border:0;background:none;color:var(--muted);font:inherit;font-size:.85rem;cursor:pointer;text-decoration:none">' + (up ? TT('au.toIn','عندي حساب، تسجيل دخول') : TT('au.toUp','مفيش حساب؟ أنشئ حساب جديد')) + '</button>' +
            (opts.cancel ? '<button id="aX" type="button" style="width:100%;padding:6px;border:0;background:none;color:#8b8b8b;font:inherit;cursor:pointer">' + TT('au.cancel','إلغاء') + '</button>' : '') +
            '</form>';
          /* الصفحة اللي بتفتح النافذة بتبعت مفتاح الرسالة (noteKey) والنص العربي كخطة بديلة */
          wrap.querySelector('#aNote').textContent = opts.noteKey ? TT(opts.noteKey, opts.note || '') : (opts.note || TT('au.note', 'الداشبورد محمي بحسابك، مش بلينك.'));
          try{ [].forEach.call(wrap.querySelectorAll('input'),function(el){el.style.setProperty('background','#0b0a09','important');el.style.setProperty('color','#f4f2ed','important');el.style.setProperty('border','1px solid #2a2724','important');el.style.setProperty('caret-color','#ff5a1f','important');}); }catch(e){}
          wrap.querySelector('#aErr').textContent = err || '';
          var capEl = wrap.querySelector('#aCap'), capTok = () => '';
          if (capEl) CAP.mount(capEl).then(g => { capTok = g; });
          wrap.querySelector('#aSw').onclick = function () { mode = up ? 'in' : 'up'; paint(); };
          const fg = wrap.querySelector('#aFg');
          if (fg) fg.onclick = async function () {
            const email = wrap.querySelector('#aEmail').value.trim();
            if (!email) return paint(TT('au.needEmail','اكتب الإيميل الأول، وبعدين اضغط نسيت الباسورد'));
            fg.disabled = true; fg.textContent = '...';
            try {
              await SB.auth.recover(email, await CAP.wait(capTok, 25000));
              paint(TT('au.linkSent','بعتنالك لينك على {e} — افتحه وحدد باسورد جديد').replace('{e}', email));
              const e2 = wrap.querySelector('#aErr'); if (e2) e2.style.color = '#15803d';
            } catch (e) {
              /* الطلب التاني في نفس الدقيقة بيرجع 429، واللينك الأول بيكون اتبعت فعلًا —
                 فالكلام لازم يقول كده بدل «جرّب تاني» اللي بيخلي صاحب المحل يدوس تاني وتالت */
              if (e && e.code === 'over_email_send_rate_limit') paint(TT('au.linkAlready','بعتنالك لينك قبل شوية — استنى دقيقة، وبص في بريدك (وجرب السبام) قبل ما تطلب واحد تاني'));
              else paint(msgs[e.code] || TT('au.linkFail','مش عارفين نبعت اللينك دلوقتي — جرب تاني'));
            }
          };
          const x = wrap.querySelector('#aX'); if (x) x.onclick = function () { wrap.remove(); reject(new Error('cancelled')); };
          wrap.querySelector('#authForm').onsubmit = async function (e) {
            e.preventDefault();
            const email = wrap.querySelector('#aEmail').value.trim(), pw = wrap.querySelector('#aPass').value;
            if (up && pw.length < 8) return paint(TT('au.shortPw','الباسورد لازم 8 حروف على الأقل'));
            const b = wrap.querySelector('#aGo'); b.disabled = true; b.textContent = '...';
            try {
              /* التوكن بيتحاول، ومش شرط: طول ما الحماية مقفولة في Supabase مفيش داعي
                 نمنع صاحب المحل من التسجيل لمجرد إن الودجت اتأخر أو اتخنق. لو الحماية
                 مفتوحة، السيرفر هو اللي بيرفض ويقول السبب. */
              const ct = await CAP.wait(capTok, 8000);
              if (up) await SB.auth.signUp(email, pw, ct); else await SB.auth.signIn(email, pw, ct);
              wrap.remove(); resolve(SB.auth.get());
            } catch (er) {
              if (up && er.code === 'confirm') { paintConfirm(email); return; }
              if (er.code === 'email_not_confirmed') { paintConfirm(email, true); return; }
              paint(msgs[er.code] || (er.status === 429 ? msgs.over_request_rate_limit : TT('au.errGeneric','حصلت مشكلة، جرب تاني')));
              const em = wrap.querySelector('#aEmail'); if (em) em.value = email;
            }
          };
        }
        paint();
      });
    }
  };


  /* مصيدة الروبوت: خانة مخفية في الفورم. البشر مش بيشوفوها، والسكربتات اللي بتملا كل حاجة بتملاها.
     القيمة بتتبعت للسيرفر والدالة بترفضها هناك — الرفض مش في الصفحة بس. */
  const HP = function () { try { const el = document.getElementById('hp'); return el && el.value ? el.value : null; } catch (e) { return null; } };
  const px = (id) => 'https://images.pexels.com/photos/' + id + '/pexels-photo-' + id + '.jpeg?auto=compress&cs=tinysrgb&w=400&h=400&fit=crop';
  window.px = px;

  /* look presets: style + colors + layout + font */
  /* ١٨ لوحة جاهزة، كل واحدة متصممة لوحدها مش لون متدار حول نفسه.
     قواعد الاتجاه اللي اتفقنا عليه: حواف مربعة (radius 0)، مفيش تدرجات، خطين بس
     (Cairo وTajawal)، والأزرار والأسعار مربعة. الأسماء اللي العميل بيشوفها بالعربي. */
  const P = (o) => Object.assign({ radius: 0, price: 'plain', btn: 'square', ratio: '4 / 5' }, o);
  const PRESETS = {
    modern:  P({ name: 'أخضر',    desc: 'أبيض وأخضر غامق، مرتب وهادي', name_en: 'Green', desc_en: 'Clean white and deep green, tidy and calm',        primary: '#1f5d4c', bg: '#ffffff', surface: '#f4f5f3', text: '#12140f', muted: '#5c6157', hero: 'image', font: 'cairo',   layout: 'grid',     card: 'flat', dark: false }),
    classic: P({ name: 'كلاسيك',  desc: 'ورقي ودفء بني، زي دفاتر المحل', name_en: 'Classic', desc_en: 'Papery brown warmth, like the shop ledger',      primary: '#7a3f22', bg: '#fbf7f0', surface: '#ffffff', text: '#241a12', muted: '#746556', hero: 'solid', font: 'tajawal', layout: 'grid',     card: 'flat', dark: false }),
    night:   P({ name: 'ليلي',    desc: 'خلفية غامقة وذهبي هادي', name_en: 'Night', desc_en: 'Dark backdrop with a soft gold',            primary: '#d8c48a', bg: '#0e1013', surface: '#171a1f', text: '#f3f2ec', muted: '#a2a39d', hero: 'image', font: 'cairo',   layout: 'grid',     card: 'soft', dark: true,  price: 'tag' }),
    fresh:   P({ name: 'فاتح',    desc: 'تركواز فاتح، مناسب للكافيهات', name_en: 'Fresh', desc_en: 'Light turquoise, made for cafes',       primary: '#0d7d70', bg: '#f3fbf9', surface: '#ffffff', text: '#0e2a27', muted: '#4f6a66', hero: 'image', font: 'tajawal', layout: 'grid',     card: 'flat', dark: false, ratio: '1 / 1' }),
    bold:    P({ name: 'جريء',    desc: 'أحمر غامق وقائمة طولية', name_en: 'Bold', desc_en: 'Deep red with a long menu',            primary: '#b81c3a', bg: '#ffffff', surface: '#fdf3f4', text: '#1d0a0e', muted: '#6a4b50', hero: 'solid', font: 'cairo',   layout: 'list',     card: 'flat', dark: false, ratio: '1 / 1', price: 'tag' }),
    warm:    P({ name: 'مجلة',    desc: 'برتقالي محروق وصنف مميز كبير', name_en: 'Magazine', desc_en: 'Burnt orange with one big feature item',       primary: '#a83a10', bg: '#fdf8f1', surface: '#ffffff', text: '#24140a', muted: '#7a5b47', hero: 'image', font: 'tajawal', layout: 'magazine', card: 'flat', dark: false, ratio: '1 / 1' }),
    minimal: P({ name: 'بسيط',    desc: 'أبيض وأسود، الصور هي الحكاية', name_en: 'Minimal', desc_en: 'Black and white, the photos do the talking',       primary: '#131313', bg: '#ffffff', surface: '#f6f6f5', text: '#131313', muted: '#6d6d69', hero: 'solid', font: 'cairo',   layout: 'grid',     card: 'flat', dark: false }),
    ocean:   P({ name: 'أزرق',    desc: 'أزرق بحري ومساحات بيضا', name_en: 'Ocean', desc_en: 'Sea blue with open white space',            primary: '#1d5fa8', bg: '#f5f9fd', surface: '#ffffff', text: '#0c1b2e', muted: '#54657a', hero: 'image', font: 'cairo',   layout: 'grid',     card: 'flat', dark: false }),
    royal:   P({ name: 'ملكي',    desc: 'كحلي غامق وورق دافي', name_en: 'Royal', desc_en: 'Deep navy with warm paper',               primary: '#22335c', bg: '#faf9f5', surface: '#ffffff', text: '#131a2b', muted: '#636b7d', hero: 'image', font: 'tajawal', layout: 'grid',     card: 'flat', dark: false, price: 'tag' }),
    rose:    P({ name: 'وردي',    desc: 'توتي هادي، مناسب للهدايا والتجميل', name_en: 'Rose', desc_en: 'Soft berry, good for gifts and beauty',  primary: '#a81f52', bg: '#fdf6f8', surface: '#ffffff', text: '#2a0f19', muted: '#7a5a65', hero: 'solid', font: 'cairo',   layout: 'grid',     card: 'flat', dark: false, ratio: '1 / 1' }),
    earth:   P({ name: 'ترابي',   desc: 'زيتوني وألوان طبيعية', name_en: 'Earth', desc_en: 'Olive and natural tones',              primary: '#46551f', bg: '#f7f5ee', surface: '#ffffff', text: '#1c2110', muted: '#6a6f57', hero: 'image', font: 'tajawal', layout: 'grid',     card: 'flat', dark: false }),
    /* atelier: الجو الهادي الغالي — أرضية غامقة دافية، نص كريمي، وعناوين سيريف (Amiri).
       الفكرة من مواقع الأزياء الراقية: سطر واحد كبير، زر محدّد بإطار مش مليان، ومساحات واسعة. */
    atelier: P({ name: 'أتيليه', desc: 'غامق دافي وسيريف هادي، للأزياء والهدايا الغالية', name_en: 'Atelier', desc_en: 'Warm dark with a quiet serif, for fashion and fine gifts', primary: '#d9cbb3', bg: '#12100e', surface: '#1a1714', text: '#f4efe7', muted: '#a89f92', hero: 'image', font: 'cairo', display: 'amiri', layout: 'grid', structure: 'b', card: 'flat', dark: true, ratio: '4 / 5', price: 'plain' }),
    /* signal: أسود صريح ولمسة واحدة. البطل في نص الشاشة، والعنوان أكبر حاجة في الصفحة،
       والبرتقالي بيظهر في مكانين بس: الخط اللي تحت العنوان والزر الأساسي. أزرار كبسولة. */
    signal:  P({ name: 'إشارة',  desc: 'أسود صريح ولمسة برتقالي واحدة، بطل في النص', name_en: 'Signal', desc_en: 'Hard black with one orange accent, the hero front and centre', primary: '#ff5a1f', bg: '#000000', surface: '#0b0b0b', text: '#f4f2ed', muted: '#9c968d', hero: 'image', font: 'cairo', layout: 'grid', structure: 'e', card: 'flat', dark: true, ratio: '4 / 5', price: 'plain', btn: 'pill' }),
    /* agency: عكس signal. العنوان بيبدأ من طرف الشاشة وبيكبر لآخر الحد، والمعدن جاي من
       تدرّج على النص نفسه مش من لون زيادة. زرين جانب بعض. */
    agency:  P({ name: 'وكالة',  desc: 'أسود ومعدن، عنوان عريض من طرف الشاشة', name_en: 'Agency', desc_en: 'Black and metal, a wide headline across the screen', primary: '#c8ccd2', bg: '#000000', surface: '#0c0c0d', text: '#f2f2f0', muted: '#8f9298', hero: 'image', font: 'cairo', layout: 'grid', structure: 'f', card: 'flat', dark: true, ratio: '1 / 1', price: 'tag', btn: 'square' }),
    carbon:  P({ name: 'فحمي',    desc: 'أسود فاخر مع ليموني باهت', name_en: 'Carbon', desc_en: 'Rich black with a hint of lime',           primary: '#b6cf74', bg: '#0b0b0b', surface: '#151514', text: '#f7f7f2', muted: '#9d9d97', hero: 'image', font: 'cairo',   layout: 'grid',     card: 'flat', dark: true,  ratio: '1 / 1', price: 'tag' }),
    slate:   P({ name: 'رصاصي',   desc: 'رمادي محايد، بيسيب الصور تتكلم', name_en: 'Slate', desc_en: 'Neutral grey that lets the photos speak',     primary: '#3a3f42', bg: '#f4f4f2', surface: '#ffffff', text: '#1a1c1d', muted: '#6c6f70', hero: 'solid', font: 'cairo',   layout: 'grid',     card: 'flat', dark: false }),
    navy:    P({ name: 'كحلي',    desc: 'كحلي هادي وورق أبيض', name_en: 'Navy', desc_en: 'Calm navy on white paper',              primary: '#1b3a6b', bg: '#f6f8fc', surface: '#ffffff', text: '#0f1826', muted: '#58647a', hero: 'image', font: 'cairo',   layout: 'grid',     card: 'flat', dark: false }),
    plum:    P({ name: 'بنفسجي',  desc: 'بنفسجي غامق، مناسب للتجميل', name_en: 'Plum', desc_en: 'Deep purple, good for beauty',         primary: '#4a2d80', bg: '#f8f6fc', surface: '#ffffff', text: '#1a1230', muted: '#64597c', hero: 'solid', font: 'tajawal', layout: 'grid',     card: 'flat', dark: false, ratio: '1 / 1' }),
    clay:    P({ name: 'طوبي',    desc: 'طوبي غامق وقائمة طولية', name_en: 'Clay', desc_en: 'Deep terracotta with a long menu',            primary: '#98361a', bg: '#fdf5f1', surface: '#ffffff', text: '#28140c', muted: '#7b5c4e', hero: 'image', font: 'cairo',   layout: 'list',     card: 'flat', dark: false, ratio: '1 / 1', price: 'tag' }),
    sand:    P({ name: 'رملي',    desc: 'ذهبي رملي وورق كريمي', name_en: 'Sand', desc_en: 'Sandy gold on creamy paper',             primary: '#8a6a24', bg: '#faf6ec', surface: '#ffffff', text: '#241d10', muted: '#7b7057', hero: 'solid', font: 'tajawal', layout: 'grid',     card: 'flat', dark: false }),
    wine:    P({ name: 'خمري',    desc: 'نبيتي غامق وصنف مميز كبير', name_en: 'Wine', desc_en: 'Deep wine with one big feature item',         primary: '#7d1f33', bg: '#fbf5f6', surface: '#ffffff', text: '#2a1015', muted: '#7a5a61', hero: 'image', font: 'cairo',   layout: 'magazine', card: 'flat', dark: false, ratio: '1 / 1' })
  };
  window.PRESETS = PRESETS;

  const TEMPLATES = {
    barber: {
      cta: 'احجز موعد', needAddr: false,
      label: 'حلاق / صالون', emoji: '✂️', preset: 'modern', accent: '#1f6f5c', hero: px(7518728),
      defaults: { name: 'صالون الأناقة', tagline: 'قص ودقن وعناية — كل خدمة بسعرها.', phone: '01000000000', hours: '10 ص - 11 م', address: 'شارع الهرم، الجيزة' },
      categories: ['قص', 'دقن', 'عناية', 'منتجات'],
      products: [
        { name: 'قص شعر', price: 120, category: 'قص', image: px(7447129), descr: 'قص بالمقص والماكينة، وتصفيف في الآخر.' },
        { name: 'قص + دقن', price: 170, category: 'قص', image: px(4625624), descr: 'قص شعر وحلاقة دقن في زيارة واحدة.' },
        { name: 'حلاقة دقن', price: 60, category: 'دقن', image: px(7518727), descr: 'تحديد الدقن بالموس وتشطيب.' },
        { name: 'غسيل وتصفيف', price: 80, category: 'عناية', image: px(7447128), descr: 'غسيل بشامبو وسيشوار.' },
        { name: 'صبغة شعر', price: 250, category: 'قص', image: px(4981479), descr: 'صبغة بلون تختاره إنت.' },
        { name: 'ماسك وتنظيف بشرة', price: 150, category: 'عناية', image: px(3993133), descr: 'تنظيف بشرة وماسك.' },
        { name: 'أدوات حلاقة', price: 320, category: 'منتجات', image: px(7697208), descr: 'طقم أدوات حلاقة.' },
        { name: 'زيت شعر', price: 90, category: 'منتجات', image: px(3993311), descr: 'زيت مغذّي للشعر.' }
      ]
    },
    cafe: {
      cta: 'اطلب أوردر', needAddr: false,
      label: 'كافيه / مطعم', emoji: '☕', preset: 'warm', accent: '#8a4b2a', hero: px(29255517),
      defaults: { name: 'كافيه الركن', tagline: 'قهوة وساندوتشات وحلويات — كل حاجة بسعرها.', phone: '01000000000', hours: '8 ص - 1 ص', address: 'شارع 9، المعادي' },
      categories: ['مشروبات', 'ساندوتشات', 'حلويات'],
      products: [
        { name: 'قهوة تركي', price: 40, category: 'مشروبات', image: px(39152139), descr: 'قهوة تركي على الرمل.' },
        { name: 'كابتشينو', price: 65, category: 'مشروبات', image: px(2013798), descr: 'إسبريسو وحليب مبخّر برغوة.' },
        { name: 'إسبريسو دبل', price: 50, category: 'مشروبات', image: px(12975714), descr: 'شوتين إسبريسو.' },
        { name: 'عصير برتقال', price: 45, category: 'مشروبات', image: px(8679355), descr: 'عصير برتقال طازة.' },
        { name: 'كرواسون', price: 35, category: 'حلويات', image: px(30853716), descr: 'كرواسون بالزبدة.' },
        { name: 'ساندوتش جبنة', price: 70, category: 'ساندوتشات', image: px(10681098), descr: 'جبنة على توست محمص.' },
        { name: 'برجر لحم', price: 120, category: 'ساندوتشات', image: px(27373214), descr: 'برجر لحم مع بطاطس.' },
        { name: 'تشيز كيك', price: 60, category: 'حلويات', image: px(8813992), descr: 'قطعة تشيز كيك.' }
      ]
    },
    shop: {
      cta: 'اطلب توصيل', needAddr: true,
      label: 'سوبر ماركت', emoji: '🛒', preset: 'fresh', accent: '#2a5f9e', hero: px(18121624),
      defaults: { name: 'سوبر ماركت البركة', tagline: 'بقالة وخضار وألبان، وكل حاجة بسعرها.', phone: '01000000000', hours: '8 ص - 12 م', address: 'فيصل، الجيزة' },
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
/* أسماء الأقسام بالإنجليزي للقوالب. القاعدة: القسم بيظهر باسمه الإنجليزي لو موجود،
   ولو مش موجود بيرجع للعربي زي ما صاحب المحل كتبه — مش لفراغ ومش لترجمة مخترعة. */
window.RS_CAT_EN = {
  /* the rental templates' own categories: a flat is a stay and a car is a trip */
  /* the barber, cafe, bakery and supermarket templates' own categories */
  "قص": "Haircuts", "دقن": "Beard", "عناية": "Care", "منتجات": "Products", "مشروبات": "Drinks", "ساندوتشات": "Sandwiches", "حلويات": "Sweets", "بقالة": "Groceries", "خضار وفاكهة": "Fruit & veg", "ألبان": "Dairy", "منظفات": "Cleaning",
  "شقق": "Apartments", "فيلات": "Villas", "شاليهات": "Chalets", "سيدان": "Sedan", "دفع رباعي": "4x4", "سبورت": "Sports", "SUV": "SUV",
  "أحذية": "Shoes", "أطفال": "Kids", "أظافر": "Nails", "إكسسوار": "Accessories", "اشتراكات": "Memberships", "بسكويت": "Biscuits", "بشرة": "Skin", "بوكيهات": "Bouquets", "تجميل": "Beauty", "تلميع وحماية": "Polish & protection", "تورتات": "Cakes", "حصص": "Classes", "رجال": "Men", "شرقي": "Oriental", "شعر": "Hair", "صوتيات": "Audio", "صيانة": "Maintenance", "عناية بالبشرة": "Skincare", "عناية شخصية": "Personal care", "غسيل": "Wash", "فيتامينات": "Vitamins", "كشف وعلاج": "Checkup & treatment", "كمبيوتر": "Computers", "معجنات": "Pastries", "مكملات": "Supplements", "مكياج": "Makeup", "موبايلات": "Phones", "نباتات": "Plants", "نساء": "Women", "هدايا": "Gifts"};
  window.TEMPLATES = TEMPLATES;
  /* nothing forces the menu any more: every kind gets the cart and the order flow. The list stays
     empty on purpose, and scripts/ci.mjs checks that it is empty and that public.shop_menu_forced
     is the constant-false form, so the pair cannot drift apart again. */
  window.RS_MENU_FORCED = [];

/* more industries */
(function(){
  const T = window.TEMPLATES;
  const IMG = (id) => window.px(id);
  const add = (k, t) => { t.hero = IMG(t.hero); t.products.forEach(p => p.image = IMG(p.image)); T[k] = t; };
  add("clothes", {"label": "ملابس وموضة", "emoji": "👗", "preset": "night", "accent": "#c9a227", "cta": "اطلب توصيل", "needAddr": true, "hero": 35717265, "defaults": {"name": "بوتيك لمسة", "tagline": "هدوم للراجل والست، وكل قطعة بسعرها.", "phone": "01000000000", "hours": "11 ص - 11 م", "address": "مدينة نصر، القاهرة"}, "categories": ["نساء", "رجال", "أحذية", "إكسسوار"], "products": [{"name": "فستان صيفي", "price": 650, "category": "نساء", "image": 19895978, "descr": "قماش خفيف بطبعة ورد"}, {"name": "قميص رجالي", "price": 420, "category": "رجال", "image": 4440576, "descr": "قطن مريح بقصة مضبوطة"}, {"name": "بنطلون جينز", "price": 550, "category": "رجال", "image": 4210863, "descr": "جينز أزرق مرن"}, {"name": "جاكيت جلد", "price": 1450, "category": "رجال", "image": 14902769, "descr": "جلد صناعي فاخر"}, {"name": "تيشيرت أبيض", "price": 180, "category": "رجال", "image": 37704850, "descr": "قطن 100%"}, {"name": "كوتشي أبيض", "price": 900, "category": "أحذية", "image": 1461048, "descr": "خفيف ومريح للمشي"}, {"name": "شنطة يد جلد", "price": 780, "category": "إكسسوار", "image": 27100523, "descr": "تصميم كلاسيك"}, {"name": "إيشارب ملون", "price": 150, "category": "نساء", "image": 34735727, "descr": "قماش ناعم بألوان متعددة"}]});
  add("elec", {"label": "إلكترونيات وموبايلات", "emoji": "📱", "preset": "modern", "accent": "#2563eb", "cta": "اطلب توصيل", "needAddr": true, "hero": 11297769, "defaults": {"name": "تك زون", "tagline": "موبايلات وإكسسوارات، وكل حاجة بسعرها.", "phone": "01000000000", "hours": "10 ص - 11 م", "address": "شارع التحرير، الدقي"}, "categories": ["موبايلات", "صوتيات", "إكسسوار", "كمبيوتر"], "products": [{"name": "موبايل ذكي", "price": 12500, "category": "موبايلات", "image": 9902413, "descr": "شاشة كبيرة وكاميرا قوية"}, {"name": "سماعة بلوتوث", "price": 950, "category": "صوتيات", "image": 11199906, "descr": "عزل ضوضاء وبطارية طويلة"}, {"name": "ساعة ذكية", "price": 1800, "category": "إكسسوار", "image": 5081922, "descr": "تتبع نشاط ورسائل"}, {"name": "لابتوب", "price": 24000, "category": "كمبيوتر", "image": 7888648, "descr": "للشغل والدراسة"}, {"name": "باور بانك", "price": 450, "category": "إكسسوار", "image": 34338614, "descr": "سعة 20000 mAh"}, {"name": "كابل شحن سريع", "price": 120, "category": "إكسسوار", "image": 36012993, "descr": "شحن سريع وتحمل عالي"}, {"name": "سماعة سبيكر", "price": 700, "category": "صوتيات", "image": 1034653, "descr": "صوت واضح ومقاوم للمية"}, {"name": "جراب موبايل", "price": 90, "category": "إكسسوار", "image": 17343190, "descr": "حماية كاملة بأشكال متعددة"}]});
  add("bakery", {"label": "مخبز وحلويات", "emoji": "🎂", "preset": "warm", "accent": "#be185d", "cta": "اطلب توصيل", "needAddr": true, "hero": 30667454, "defaults": {"name": "حلويات السعادة", "tagline": "تورتات وحلويات طازة كل يوم", "phone": "01000000000", "hours": "9 ص - 12 م", "address": "المهندسين، الجيزة"}, "categories": ["تورتات", "شرقي", "معجنات", "بسكويت"], "products": [{"name": "تورتة عيد ميلاد", "price": 450, "category": "تورتات", "image": 7600425, "descr": "كيلو، بتصميم حسب الطلب"}, {"name": "كب كيك", "price": 120, "category": "تورتات", "image": 8482916, "descr": "6 قطع بنكهات مختلفة"}, {"name": "بقلاوة", "price": 220, "category": "شرقي", "image": 37331095, "descr": "علبة نص كيلو بالفستق"}, {"name": "دونتس", "price": 90, "category": "معجنات", "image": 37220991, "descr": "3 قطع بالجلايز"}, {"name": "كوكيز شوكولاتة", "price": 80, "category": "بسكويت", "image": 1626668, "descr": "علبة 8 قطع"}, {"name": "عيش فينو طازة", "price": 25, "category": "معجنات", "image": 33626964, "descr": "يخرج من الفرن كل ساعة"}, {"name": "ماكرون", "price": 180, "category": "بسكويت", "image": 32706248, "descr": "علبة 6 قطع ألوان"}, {"name": "كنافة بالقشطة", "price": 160, "category": "شرقي", "image": 31484420, "descr": "طازة وسخنة"}]});
  add("flowers", {"label": "ورد وهدايا", "emoji": "💐", "preset": "fresh", "accent": "#e11d48", "cta": "اطلب توصيل", "needAddr": true, "hero": 33486193, "defaults": {"name": "ورد الياسمين", "tagline": "بوكيهات وهدايا لكل مناسبة، والسعر قدامك.", "phone": "01000000000", "hours": "10 ص - 10 م", "address": "الشيخ زايد، الجيزة"}, "categories": ["بوكيهات", "نباتات", "هدايا"], "products": [{"name": "بوكيه ورد أحمر", "price": 550, "category": "بوكيهات", "image": 5714431, "descr": "ورد جوري أحمر، متلفّف بوكيه."}, {"name": "بوكيه توليب", "price": 480, "category": "بوكيهات", "image": 20438880, "descr": "توليب في بوكيه جاهز للتقديم."}, {"name": "بوكيه دوار الشمس", "price": 420, "category": "بوكيهات", "image": 22674129, "descr": "دوار الشمس ملفوف بورق كرافت."}, {"name": "بوكس هدية", "price": 350, "category": "هدايا", "image": 36805310, "descr": "هدية في بوكس، جاهزة تتقدم."}, {"name": "ورد ليلي أبيض", "price": 460, "category": "بوكيهات", "image": 17406667, "descr": "ورد ليلي أبيض في بوكيه للمناسبات."}, {"name": "أوركيد في أصيص", "price": 600, "category": "نباتات", "image": 30662236, "descr": "أوركيد في أصيص، للبيت أو المكتب."}, {"name": "دبدوب هدية", "price": 300, "category": "هدايا", "image": 30592654, "descr": "دبدوب مع كارت إهداء."}, {"name": "بالونات هيليوم", "price": 200, "category": "هدايا", "image": 3905855, "descr": "بالونات هيليوم، جاهزة للحفلة."}]});
  add("pharmacy", {"label": "صيدلية وعناية", "emoji": "💊", "preset": "fresh", "accent": "#0d9488", "cta": "اطلب توصيل", "needAddr": true, "hero": 8657365, "defaults": {"name": "صيدلية الشفاء", "tagline": "أدوية ومنتجات عناية، وكل حاجة بسعرها.", "phone": "01000000000", "hours": "24 ساعة", "address": "مصر الجديدة، القاهرة"}, "categories": ["فيتامينات", "عناية بالبشرة", "عناية شخصية", "أطفال"], "products": [{"name": "فيتامينات متعددة", "price": 220, "category": "فيتامينات", "image": 13013778, "descr": "فيتامينات للاستخدام اليومي."}, {"name": "كريم مرطب للوجه", "price": 260, "category": "عناية بالبشرة", "image": 16678687, "descr": "كريم مرطب للوجه، من غير عطر."}, {"name": "شامبو طبيعي", "price": 140, "category": "عناية شخصية", "image": 14615058, "descr": "شامبو طبيعي للشعر الجاف والتالف."}, {"name": "واقي شمس SPF50", "price": 310, "category": "عناية بالبشرة", "image": 16615430, "descr": "واقي شمس بدرجة حماية ٥٠."}, {"name": "فرشاة ومعجون أسنان", "price": 95, "category": "عناية شخصية", "image": 8191884, "descr": "فرشاة ومعجون للعناية اليومية."}, {"name": "معقم يدين", "price": 45, "category": "عناية شخصية", "image": 3999527, "descr": "معقم يدين، زجاجة ٢٥٠ مل."}, {"name": "شنطة إسعافات", "price": 280, "category": "فيتامينات", "image": 5673523, "descr": "شنطة إسعافات للبيت أو العربية."}, {"name": "حفاضات أطفال", "price": 320, "category": "أطفال", "image": 6849259, "descr": "حفاضات أطفال، عبوة اقتصادية."}]});
  add("beauty", {"label": "مركز تجميل وسبا", "emoji": "💅", "preset": "classic", "accent": "#be185d", "cta": "احجزي موعد", "needAddr": false, "hero": 7750091, "defaults": {"name": "مركز لمسة جمال", "tagline": "عناية وجمال، وكل خدمة بسعرها.", "phone": "01000000000", "hours": "10 ص - 10 م", "address": "التجمع الخامس، القاهرة"}, "categories": ["شعر", "أظافر", "بشرة", "مكياج"], "products": [{"name": "قص وتصفيف", "price": 300, "category": "شعر", "image": 4783330, "descr": "قص وتصفيف في زيارة واحدة."}, {"name": "مانيكير", "price": 150, "category": "أظافر", "image": 34930141, "descr": "مانيكير مع طلاء جل."}, {"name": "باديكير", "price": 200, "category": "أظافر", "image": 5619449, "descr": "باديكير وتدليك."}, {"name": "تنظيف بشرة", "price": 350, "category": "بشرة", "image": 3985333, "descr": "تنظيف بشرة في جلسة."}, {"name": "مكياج سواريه", "price": 700, "category": "مكياج", "image": 7984906, "descr": "مكياج لمناسبة، في المركز."}, {"name": "صبغة شعر", "price": 600, "category": "شعر", "image": 29556020, "descr": "صبغة شعر بلون تختاره."}, {"name": "مساج استرخاء", "price": 450, "category": "بشرة", "image": 27925502, "descr": "مساج استرخاء، جلسة ٤٥ دقيقة."}, {"name": "تركيب رموش", "price": 380, "category": "مكياج", "image": 36930354, "descr": "تركيب رموش في جلسة."}]});
  add("gym", {"label": "جيم ولياقة", "emoji": "🏋️", "preset": "night", "accent": "#ef4444", "cta": "احجز واشترك", "needAddr": false, "hero": 9958669, "defaults": {"name": "جيم القوة", "tagline": "اشتراكات وحصص تدريب، لكل المستويات.", "phone": "01000000000", "hours": "6 ص - 12 م", "address": "حدائق الأهرام، الجيزة"}, "categories": ["اشتراكات", "حصص", "مكملات"], "products": [{"name": "اشتراك شهري", "price": 500, "category": "اشتراكات", "image": 9958669, "descr": "اشتراك شهر كامل في الجيم."}, {"name": "تدريب شخصي", "price": 350, "category": "حصص", "image": 4854267, "descr": "جلسة تدريب مع مدرب."}, {"name": "حصة يوجا", "price": 120, "category": "حصص", "image": 29720736, "descr": "حصة يوجا جماعية."}, {"name": "حصة بوكسينج", "price": 150, "category": "حصص", "image": 4398883, "descr": "حصة بوكسينج جماعية."}, {"name": "اشتراك حمام سباحة", "price": 400, "category": "اشتراكات", "image": 2149421, "descr": "اشتراك في حمام السباحة."}, {"name": "دامبلز 10 كجم", "price": 600, "category": "مكملات", "image": 6389886, "descr": "دامبل ١٠ كجم للبيع."}, {"name": "بروتين واي", "price": 1400, "category": "مكملات", "image": 8844557, "descr": "بروتين واي، بيتباع في الجيم."}, {"name": "حصة سبينينج", "price": 130, "category": "حصص", "image": 26655638, "descr": "حصة سبينينج جماعية."}]});
  add("dental", {"label": "عيادة أسنان", "emoji": "🦷", "preset": "fresh", "accent": "#0891b2", "cta": "احجز كشف", "needAddr": false, "hero": 12427085, "defaults": {"name": "عيادة د. أحمد للأسنان", "tagline": "كشف وعلاج وتجميل، والسعر مكتوب.", "phone": "01000000000", "hours": "2 م - 10 م", "address": "الدقي، الجيزة"}, "categories": ["كشف وعلاج", "تجميل", "أطفال"], "products": [{"name": "كشف وفحص", "price": 200, "category": "كشف وعلاج", "image": 3881313, "descr": "كشف وفحص الأسنان."}, {"name": "تنظيف جير", "price": 350, "category": "كشف وعلاج", "image": 3958092, "descr": "تنظيف الجير في جلسة."}, {"name": "تبييض أسنان", "price": 1800, "category": "تجميل", "image": 5622271, "descr": "تبييض في جلسة."}, {"name": "تقويم أسنان", "price": 9000, "category": "تجميل", "image": 6529116, "descr": "تقويم، والخطة بتتحدد بعد الكشف."}, {"name": "حشو عادي", "price": 400, "category": "كشف وعلاج", "image": 7800562, "descr": "حشو للأسنان."}, {"name": "كشف أطفال", "price": 180, "category": "أطفال", "image": 6501922, "descr": "كشف للأطفال."}, {"name": "أشعة بانوراما", "price": 250, "category": "كشف وعلاج", "image": 4266933, "descr": "أشعة بانوراما للأسنان."}, {"name": "استشارة تجميل", "price": 150, "category": "تجميل", "image": 4266940, "descr": "استشارة لتجميل الأسنان."}]});
  add("carwash", {"label": "مغسلة وخدمات سيارات", "emoji": "🚗", "preset": "bold", "accent": "#1d4ed8", "cta": "احجز خدمة", "needAddr": false, "hero": 29504457, "defaults": {"name": "مغسلة النخبة", "tagline": "غسيل وتلميع وصيانة — كل خدمة بسعرها.", "phone": "01000000000", "hours": "9 ص - 11 م", "address": "الشيخ زايد، الجيزة"}, "categories": ["غسيل", "تلميع وحماية", "صيانة"], "products": [{"name": "غسيل خارجي", "price": 120, "category": "غسيل", "image": 6873121, "descr": "غسيل خارجي بالمياه والصابون وتجفيف."}, {"name": "تنظيف داخلي", "price": 250, "category": "غسيل", "image": 5233285, "descr": "تنظيف داخل العربية بالمكنسة والفوط."}, {"name": "تلميع الجسم", "price": 600, "category": "تلميع وحماية", "image": 20042050, "descr": "تلميع وتشميع للبودي."}, {"name": "غسيل موتور", "price": 150, "category": "غسيل", "image": 18180571, "descr": "غسيل الموتور."}, {"name": "تغيير زيت", "price": 500, "category": "صيانة", "image": 10490621, "descr": "تغيير زيت وفلتر."}, {"name": "تغيير كاوتش", "price": 300, "category": "صيانة", "image": 17600886, "descr": "فك وتركيب كاوتش."}, {"name": "حماية سيراميك", "price": 3500, "category": "تلميع وحماية", "image": 10463764, "descr": "طبقة حماية سيراميك على البودي."}, {"name": "ديتيلينج كامل", "price": 1800, "category": "تلميع وحماية", "image": 37809558, "descr": "تنظيف كامل من بره وجوه."}]});
})();

/* ستوديو تصوير: أول نوع بيعرض مش بيبيع. مفيش سلة ولا طلبات، فيه خدمات ومعرض وطلب حجز.
   site_type بيتبعت مع القالب في الداتابيز، والصفحة العامة بتقراه وتختار شكل العرض. */
(function(){
  const T = window.TEMPLATES;
  const IMG = (id) => window.px(id);
  const add = (k, t) => { t.hero = IMG(t.hero); t.products.forEach(p => p.image = IMG(p.image)); T[k] = t; };
  add("studio", {"label": "استوديو تصوير", "emoji": "📸", "siteType": "present", "preset": "atelier", "accent": "#d9cbb3", "cta": "احجز جلسة", "needAddr": false, "hero": 19685615,
    "defaults": {"name": "ستوديو النور", "tagline": "بورتريه ومنتجات وجلسات عائلية", "phone": "01000000000", "hours": "11 ص - 9 م", "address": "المهندسين، الجيزة"},
    "categories": ["بورتريه", "مناسبات", "فاشون"],
    "products": [
      {"name": "جلسة بورتريه", "price": 1200, "category": "بورتريه", "image": 34921744, "descr": "ساعة تصوير و١٠ صور معدلة"},
      {"name": "جلسة عائلية", "price": 1800, "category": "مناسبات", "image": 30697991, "descr": "ساعة ونص، ١٥ صورة"},
      {"name": "جلسة خطوبة", "price": 2500, "category": "مناسبات", "image": 31107093, "descr": "ساعتين وتعديل كامل"},
      {"name": "بورتريه احترافي", "price": 1500, "category": "بورتريه", "image": 37148308, "descr": "لينكدإن وسي في، ٥ صور"},
      {"name": "جلسة فاشون", "price": 2200, "category": "فاشون", "image": 16018052, "descr": "٣ تغييرات لبس وإضاءة استوديو"},
      {"name": "بورتفوليو موديل", "price": 1900, "category": "فاشون", "image": 11844304, "descr": "١٢ صورة معدلة"},
      {"name": "تصوير في الاستوديو", "price": 900, "category": "بورتريه", "image": 30332804, "descr": "ساعة استوديو بغرفة تغيير"},
      {"name": "بورتريه سينمائي", "price": 2000, "category": "بورتريه", "image": 39638058, "descr": "إضاءة درامية وتعديل كامل"}
    ]});
  })();

/* مغسلة وخياط: نوعين جديدين، الأول بياخد طلبات باستلام من البيت، والتاني بيحجز ميعاد قياس.
   مفيش قالب بيتضاف قبل ما يكون ليه فلوس حقيقية في السوق المصري وقائمة خدمات واضحة. */
(function(){
  const T = window.TEMPLATES;
  const IMG = (id) => window.px(id);
  const add = (k, t) => { t.hero = IMG(t.hero); t.products.forEach(p => p.image = IMG(p.image)); T[k] = t; };
  add("laundry", {"label": "مغسلة ودراي كلين", "emoji": "🧺", "preset": "fresh", "accent": "#0e7490", "cta": "اطلب استلام", "needAddr": true, "hero": 4210863,
    "defaults": {"name": "مغسلة النور", "tagline": "غسيل وكوي واستلام من البيت", "phone": "01000000000", "hours": "9 ص - 10 م", "address": "فيصل، الجيزة"},
    "categories": ["غسيل وكوي", "دراي كلين", "مفروشات"],
    "products": [
      {"name": "قميص مكوي", "price": 25, "category": "غسيل وكوي", "image": 4440576, "descr": "غسيل وكوي على الاستاند"},
      {"name": "بنطلون", "price": 30, "category": "غسيل وكوي", "image": 4210863, "descr": "غسيل وكوي"},
      {"name": "بدلة دراي كلين", "price": 120, "category": "دراي كلين", "image": 14902769, "descr": "تنظيف جاف وكوي"},
      {"name": "جاكيت", "price": 80, "category": "دراي كلين", "image": 37704850, "descr": "دراي كلين"},
      {"name": "بطانية", "price": 90, "category": "مفروشات", "image": px(7055750), "descr": "غسيل وتجفيف"},
      {"name": "كوفرتة", "price": 110, "category": "مفروشات", "image": px(5629140), "descr": "غسيل وتعطير"},
      {"name": "غسيل 5 كيلو", "price": 70, "category": "غسيل وكوي", "image": 19895978, "descr": "غسيل عادي، استلام وتسليم"},
      {"name": "سجادة", "price": 150, "category": "مفروشات", "image": px(4107284), "descr": "تنظيف جاف للسجاد"}
    ]});
  add("tailor", {"label": "خياط وتفصيل", "emoji": "🧵", "preset": "classic", "accent": "#7c2d12", "cta": "احجز قياس", "needAddr": false, "hero": 14902769,
    "defaults": {"name": "خياط الأناقة", "tagline": "تفصيل على المقاس بموعد مسبق", "phone": "01000000000", "hours": "11 ص - 9 م", "address": "المهندسين، الجيزة"},
    "categories": ["تفصيل", "تعديل", "أقمشة"],
    "products": [
      {"name": "تفصيل بدلة", "price": 1800, "category": "تفصيل", "image": 14902769, "descr": "بدلة تتفصل على مقاسك."},
      {"name": "تفصيل قميص", "price": 450, "category": "تفصيل", "image": 4440576, "descr": "قميص يتفصل على مقاسك."},
      {"name": "تفصيل فستان", "price": 1200, "category": "تفصيل", "image": 19895978, "descr": "فستان يتفصل على مقاسك."},
      {"name": "تفصيل عباية", "price": 900, "category": "تفصيل", "image": 34735727, "descr": "عباية تتفصل على مقاسك."},
      {"name": "تعديل بنطلون", "price": 80, "category": "تعديل", "image": 4210863, "descr": "تعديل طول أو مقاس البنطلون."},
      {"name": "تضييق قميص", "price": 60, "category": "تعديل", "image": 37704850, "descr": "تضييق قميص على المقاس."},
      {"name": "متر قماش قطني", "price": 120, "category": "أقمشة", "image": 27100523, "descr": "قماش قطني، بيتباع بالمتر."},
      {"name": "تركيب سحاب", "price": 50, "category": "تعديل", "image": 1461048, "descr": "تركيب سحاب في القطعة."}
    ]});
})();

  /* rentals: one fixed unit per product, rented from one date to another */
  (function () {
    const T = window.TEMPLATES;
    const IMG = (id) => window.px(id);
    const add = (k, t) => { t.hero = IMG(t.hero); t.products.forEach(p => p.image = IMG(p.image)); T[k] = t; };
    add("apt", {
      label: "شقق وفيلات للإيجار", emoji: "🏠", preset: "royal", accent: "#1b2a4e",
      cta: "احجز", needAddr: false, rental: true, unitWord: "ليلة", datePair: "stay", hero: 1643383,
      defaults: { name: "شقق النخبة للإيجار", tagline: "شقق وفيلات للإيجار، والسعر مكتوب.", phone: "01000000000", hours: "9 ص - 11 م", address: "المهندسين، الجيزة" },
      categories: ["شقق", "فيلات", "شاليهات"],
      products: [
        { name: "شقة غرفتين، المهندسين", price: 900, category: "شقق", image: 271624, descr: "85م مفروشة، 2 غرفة نوم", minDays: 1 },
        { name: "شقة 3 غرف، مدينة نصر", price: 1200, category: "شقق", image: 1643383, descr: "120م، صالة كبيرة ومطبخ", minDays: 1 },
        { name: "استوديو، المعادي", price: 600, category: "شقق", image: 271816, descr: "استوديو مفروش لشخصين", minDays: 1 },
        { name: "شقة مفروشة، الدقي", price: 850, category: "شقق", image: 1571460, descr: "قريبة من المترو", minDays: 1 },
        { name: "دوبلكس، الشيخ زايد", price: 2000, category: "شقق", image: 1457842, descr: "3 غرف وروف", minDays: 2 },
        { name: "فيلا، الرحاب", price: 3500, category: "فيلات", image: 106399, descr: "4 غرف وحديقة", minDays: 2 },
        { name: "شاليه، العين السخنة", price: 1800, category: "شاليهات", image: 323780, descr: "عالقرن، على البحر", minDays: 3 },
        { name: "شقة طلبة، فيصل", price: 400, category: "شقق", image: 2119713, descr: "غرفة في شقة مشتركة", minDays: 1 }
      ]
    });
    add("car", {
      label: "عربيات للإيجار", emoji: "🚗", preset: "carbon", accent: "#a3e635",
      cta: "احجز", needAddr: false, rental: true, unitWord: "يوم", hero: 170811,
      defaults: { name: "عربيات النخبة للإيجار", tagline: "عربيات للإيجار، والسعر مكتوب.", phone: "01000000000", hours: "9 ص - 11 م", address: "الشيخ زايد، الجيزة" },
      categories: ["سيدان", "SUV", "دفع رباعي", "سبورت"],
      products: [
        { name: "BMW 320i موديل 2022", price: 1800, category: "سيدان", image: 170811, descr: "أوتوماتيك، بنزين", minDays: 1 },
        { name: "مرسيدس C180", price: 2200, category: "سيدان", image: 120049, descr: "سيدان", minDays: 1 },
        { name: "أودي A4", price: 1600, category: "سيدان", image: 244206, descr: "سيدان موديل حديث", minDays: 1 },
        { name: "رينج روفر إيفوك", price: 2500, category: "SUV", image: 116675, descr: "SUV أوتوماتيك", minDays: 1 },
        { name: "بيك أب دوبل كابينة", price: 1400, category: "دفع رباعي", image: 1149137, descr: "4x4 للطرق الصعبة", minDays: 1 },
        { name: "مرسيدس AMG GT", price: 5000, category: "سبورت", image: 112460, descr: "سبورت، رخصة قيادة سارية", minDays: 2 },
        { name: "كورفيت C8", price: 6000, category: "سبورت", image: 358070, descr: "سبورت، تأمين إضافي", minDays: 2 },
        { name: "فيراري 488", price: 7000, category: "سبورت", image: 210019, descr: "سبورت، تأمين إضافي", minDays: 2 }
      ]
    });
  })();

  /* rental dates: plain calendar days (yyyy-mm-dd), no clock, no timezone shifting */
  window.todayISO = function () {
    const d = new Date();
    return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
  };
  window.addDays = function (iso, n) {
    const d = new Date(String(iso) + 'T00:00:00');
    d.setDate(d.getDate() + n);
    return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0');
  };
  window.daysBetween = function (a, b) {
    return Math.round((new Date(String(b) + 'T00:00:00') - new Date(String(a) + 'T00:00:00')) / 86400000);
  };
  window.MO_AR = ['يناير','فبراير','مارس','أبريل','مايو','يونيو','يوليو','أغسطس','سبتمبر','أكتوبر','نوفمبر','ديسمبر'];
  window.fmtDay = function (iso) {
    if (!iso) return '';
    var d = new Date(String(iso) + 'T00:00:00');
    if (window.RS_LANG && window.RS_LANG() === 'en') return d.toLocaleDateString('en-GB', { day: '2-digit', month: 'short' });
    return d.getDate() + ' ' + window.MO_AR[d.getMonth()];
  };
  /* a date written out part by part: day/month/year, no locale marks. The ar-EG short date
     carries RLM between the parts and renders year-first inside an Arabic paragraph. */
  /* اليوم في شاشة المواعيد: من غير سنة وهو في نفس السنة، لأن اسم اليوم جنبه بيقول اليوم،
     واللي في سنة تانية بياخد سنته — يعني الغياب ده قرار مش سهو. */
  window.bkDay = function (iso) {
    if (!iso) return '';
    var y = String(iso).slice(0, 4);
    var now = String(new Date().getFullYear());
    return window.fmtDay(iso) + (y && y !== now ? ' ' + y : '');
  };
  window.dmy = function (ts) {
    if (!ts) return '';
    var d = new Date(ts);
    if (isNaN(d.getTime())) return '';
    if (window.RS_LANG && window.RS_LANG() === 'en') return d.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' });
    return d.getDate() + ' ' + window.MO_AR[d.getMonth()] + ' ' + d.getFullYear();
  };
  window.dmyTime = function (ts) {
    if (!ts) return '';
    var d = new Date(ts);
    if (isNaN(d.getTime())) return '';
    if (window.RS_LANG && window.RS_LANG() === 'en') return d.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' }) + ', ' + window.h12(d.getHours(), d.getMinutes());
    return window.dmy(ts) + '، ' + window.h12(d.getHours(), d.getMinutes());
  };
  /* ranges are [from, to): the last day is the hand-back day, so one booking can start when another ends */
  window.rangeHit = function (a1, a2, b1, b2) { return a1 < b2 && a2 > b1; };

  /* booking verticals: per-template opening hours, slot length and capacity */
  window.BOOK_DEFAULTS = {
    barber:  { open: '10:00', close: '23:00', step: 30, capacity: 1, staff: [] },
    carwash: { open: '09:00', close: '23:00', step: 30, capacity: 2, staff: [] },
    beauty:  { open: '10:00', close: '22:00', step: 30, capacity: 1, staff: [] },
    gym:     { open: '06:00', close: '23:00', step: 60, capacity: 3, staff: [] },
    dental:  { open: '14:00', close: '22:00', step: 30, capacity: 1, staff: [] }
  };
  window.t2m = function (hm) { const p = String(hm || '0:0').split(':'); return (Number(p[0]) || 0) * 60 + (Number(p[1]) || 0); };
  window.m2t = function (n) { n = Math.max(0, Math.round(n)); return String(Math.floor(n / 60)).padStart(2, '0') + ':' + String(n % 60).padStart(2, '0'); };
  /* أرقام وحروف زمنية من عندنا بدل Intl: نفس المخرجات على كل متصفح، وداتا اللغة في المتصفح مش مضمونة */
  var CUR_AR = { 'EGP': 'ج.م', 'SAR': 'ر.س', 'AED': 'د.إ', 'KWD': 'د.ك', 'QAR': 'ر.ق', 'JOD': 'د.أ', 'OMR': 'ر.ع', 'BHD': 'د.ب', 'USD': '$', 'EUR': '€', 'GBP': '£', 'ILS': '₪', 'TRY': '₺' };
  window.curCode = function (c) { var v = String(c == null ? '' : c).trim(), up = v.toUpperCase(); if (/^[A-Z]{3}$/.test(up)) return up; for (var k in CUR_AR) { if (CUR_AR[k] === v) return k; } return 'EGP'; };
  /* العملة بتتكتب بلغة الصفحة: الإنجليزي بيكتب كود العملة (EGP) والعربي بيرجع للرمز (ج.م)،
     نفس اللي صفحة المحل بتعمله، عشان رقمين لنفس المحل ما يختلفوش بين اللوحة والموقع. */
  window.curLabel = function (c) {
    var code = window.curCode(c);
    if (window.RS_LANG && RS_LANG() === 'en') return code;
    return CUR_AR[code] || 'ج.م';
  };
  /* الأرقام: صاحب المحل بيختار ١٢٣ أو 123. القاعدة: الإنجليزي بيظهر 123 دايمًا، والعربي بيظهر اختياره.
     RS_NUM_STYLE بتتحدد من صفحة المتجر بس، عشان أرقام لوحة التحكم تفضل في شكل واحد ومقروءة. */
  window.RS_NUM_STYLE = 'western';
  var AR_DIGITS = '٠١٢٣٤٥٦٧٨٩';
  /* أرقام عربية إسلامية بتيجي من صاحب المحل نفسه: لوحة المفاتيح العربية بتكتبها افتراضي،
     فالمواعيد والأسعار والأرقام المكتوبة بإيده لازم تتحوّل لاتيني في الصفحة الإنجليزي،
     وإلا السطر يطلع «١٠ AM - ٨ PM»: أرقام عربية وحروف إنجليزي في نفس الكلمة. */
  var AR_TO_LAT = /[\u0660-\u0669\u06F0-\u06F9]/g;
  window.latNum = function (s) {
    return String(s == null ? '' : s).replace(AR_TO_LAT, function (d) {
      var c = d.charCodeAt(0);
      return String(c >= 0x06F0 ? c - 0x06F0 : c - 0x0660);
    });
  };
  /* رقم الموبايل بيتكتب من كيبورد عربي كتير: ٠١٠… لازم يتحوّل لاتيني قبل ما نشيل غير الأرقام،
     وإلا الرقم كله يتشال ويبقى المحل من غير تليفون ولا واتساب على صفحته. */
  window.phoneDigits = function (v) {
    var t = window.latNum ? window.latNum(String(v == null ? '' : v)) : String(v == null ? '' : v);
    return t.replace(/\D/g, '');
  };
  window.rsNum = function (s) {
    var v = String(s == null ? '' : s);
    var en = window.RS_LANG && window.RS_LANG() === 'en';
    if (en) return window.latNum(v);
    if (window.RS_NUM_STYLE !== 'arabic') return v;
    return v.replace(/[0-9]/g, function (d) { return AR_DIGITS[+d]; });
  };
  /* الفاصل بيتغير مع الأرقام: أرقام عربية بفاصل عربي (١٬٤٥٠)، وأرقام لاتينية بفاصلة لاتينية (1,450).
     فاصلة لاتينية وسط أرقام عربية بتتقري غلط على صفحة محل. */
  window.grp = function (n) {
    var p = String(Number(n) || 0).split('.');
    var arabic = !(window.RS_LANG && window.RS_LANG() === 'en') && window.RS_NUM_STYLE === 'arabic';
    var th = arabic ? '\u066C' : ',';
    var dec = arabic ? '\u066B' : '.';
    return window.rsNum(p[0].replace(/\B(?=(\d{3})+(?!\d))/g, th) + (p[1] ? dec + p[1] : ''));
  };
  /* الوقت ١٢ ساعة: ص/م في العربي وAM/PM في الإنجليزي — نفس الشكل في صفحة المحل وصفحة المتابعة.
     الداشبورد مش بيغيّر اللغة فبيفضل عربي زي ما هو. */
  window.h12 = function (h, m) { var en = (window.RS_LANG && window.RS_LANG() === 'en'); var ap = en ? (h < 12 ? 'AM' : 'PM') : (h < 12 ? 'ص' : 'م'); var hh = h % 12 || 12; return hh + ':' + String(m).padStart(2, '0') + ' ' + ap; };
  window.fmtTime = function (hm) { var n = t2m(hm); return window.h12(Math.floor(n / 60), n % 60); };
  window.durLabel = function (min) {
    min = Math.max(5, Number(min) || 30);
    const h = Math.floor(min / 60), m = min % 60, A = n => window.grp(n);
    if (h && m) return A(h) + ' ساعة و' + A(m) + ' دقيقة';
    if (h) return h === 1 ? 'ساعة' : A(h) + ' ساعات';
    return A(m) + ' دقيقة';
  };
  window.money = function (n, cur) { return window.grp(n) + ' ' + window.curLabel(cur); };
  window.moneyHtml = function (n, cur) { return '<b class="num">' + window.grp(n) + '</b><small class="cur">' + window.curLabel(cur) + '</small>'; };
  /* Arabic-Indic and Persian digits arrive from Arabic keyboards; convert them before validating or sending */
  window.arDigits = function (v) {
    return String(v == null ? '' : v)
      .replace(/[\u0660-\u0669]/g, function (c) { return String(c.charCodeAt(0) - 0x0660); })
      .replace(/[\u06F0-\u06F9]/g, function (c) { return String(c.charCodeAt(0) - 0x06F0); });
  };
  /* Arabic search tolerance: alef forms, ta marbuta, alef maqsura, tashkeel and tatweel */
  window.arNorm = function (v) {
    return window.arDigits(v)
      .replace(/[\u064B-\u0652\u0670]/g, '')
      .replace(/\u0640/g, '')
      .replace(/[\u0623\u0625\u0622\u0671]/g, '\u0627')
      .replace(/\u0629/g, '\u0647')
      .replace(/\u0649/g, '\u064A')
      .replace(/[\u0624]/g, '\u0648')
      .replace(/[\u0626]/g, '\u064A')
      .replace(/\s+/g, ' ')
      .trim()
      .toLowerCase();
  };
  window.numOf = function (v) {
    const n = Number(window.arDigits(v).replace(/[^\d.\-]/g, ''));
    return isFinite(n) ? n : 0;
  };
  window.esc = function (s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  };

  /* bulk add: the owner pastes rows from a spreadsheet, one product per line.
     Columns: name, price, category, description, separated by a tab (Excel), a semicolon or a comma.
     Bad input never throws: every rejected line comes back with its line number and why. */
  window.parseProductRows = function (text, opts) {
    var o = opts || {};
    var max = o.max || 200, nameMax = o.nameMax || 80, catMax = o.catMax || 40, descMax = o.descMax || 120;
    var lines = String(text == null ? '' : text).split(/\r?\n/);
    var rows = [], errors = [], header = false, seen = 0;
    function cells(line) {
      var sep = line.indexOf('\t') >= 0 ? '\t' : (line.indexOf(';') >= 0 && line.indexOf(',') < 0 ? ';' : ',');
      if (sep !== ',') return line.split(sep);
      var out = [], cur = '', q = false;
      for (var i = 0; i < line.length; i++) {
        var ch = line.charAt(i);
        if (ch === '"') { if (q && line.charAt(i + 1) === '"') { cur += '"'; i++; } else { q = !q; } }
        else if (ch === ',' && !q) { out.push(cur); cur = ''; }
        else { cur += ch; }
      }
      out.push(cur);
      return out;
    }
    function clean(v) { return String(v == null ? '' : v).trim().replace(/^"(.*)"$/, '$1').trim(); }
    for (var n = 0; n < lines.length; n++) {
      /* a blank line is skipped but still counts, so a line number matches what the owner pasted */
      if (lines[n].trim() === '') continue;
      var c = cells(lines[n]).map(clean);
      var name = c[0] || '', rawPrice = c[1] || '';
      var first = seen === 0;
      seen++;
      /* a first row of headings is not a product */
      if (first && (/(اسم|الاسم|name|صنف|منتج|product)/i.test(name) || /(سعر|price)/i.test(rawPrice))) { header = true; continue; }
      if (!name && !rawPrice) continue;
      var digits = window.arDigits(rawPrice).replace(/[^\d.\-]/g, '');
      var price = digits === '' ? NaN : Number(digits);
      if (!name) { errors.push({ line: n + 1, msg: 'مفيش اسم' }); continue; }
      if (name.length > nameMax) { errors.push({ line: n + 1, msg: 'الاسم أطول من ' + nameMax + ' حرف' }); continue; }
      if (!isFinite(price) || price < 0 || price > 999999) { errors.push({ line: n + 1, msg: 'السعر مش رقم صح' }); continue; }
      rows.push({
        line: n + 1, name: name, price: Math.round(price * 100) / 100,
        category: (c[2] || '').slice(0, catMax), descr: (c[3] || '').slice(0, descMax)
      });
    }
    var tooMany = rows.length > max;
    if (tooMany) rows = rows.slice(0, max);
    return { rows: rows, errors: errors, header: header, tooMany: tooMany, max: max };
  };

  /* one line-icon per shop type, drawn here so a card never shows an OS emoji */
  window.VI_ICONS = {
    'barber': '<circle cx="6" cy="6" r="2.6"/><circle cx="6" cy="18" r="2.6"/><path d="M20 3.5 8.4 15.1"/><path d="M14.6 14.9 20 20.5"/><path d="M8.4 8.9 12 12.5"/>',
    'cafe': '<path d="M4 8.5h12V14a4.5 4.5 0 0 1-4.5 4.5H8.5A4.5 4.5 0 0 1 4 14V8.5Z"/><path d="M16 10h1.8a2.7 2.7 0 0 1 0 5.4H16"/><path d="M4 21.5h12"/><path d="M8 3.5v2M12 3.5v2"/>',
    'market': '<path d="M3.5 9.5h17l-1.7 8.6a2 2 0 0 1-2 1.6H7.2a2 2 0 0 1-2-1.6L3.5 9.5Z"/><path d="M8.6 9.5 10.4 4M15.4 9.5 13.6 4"/><path d="M9.5 13v3M14.5 13v3"/>',
    'clothes': '<path d="M9 3.5 5.2 5.3A1.6 1.6 0 0 0 4.3 7.1l.6 2.6a1 1 0 0 0 1 .8h1.3v8.2a1.8 1.8 0 0 0 1.8 1.8h6a1.8 1.8 0 0 0 1.8-1.8V10.5h1.3a1 1 0 0 0 1-.8l.6-2.6a1.6 1.6 0 0 0-.9-1.8L15 3.5a3 3 0 0 1-6 0Z"/>',
    'elec': '<rect x="6.5" y="2.5" width="11" height="19" rx="2.6"/><path d="M10.8 18.6h2.4"/>',
    'bakery': '<path d="M4 20.5v-6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v6"/><path d="M4 16.2c1.2 0 1.6 1.4 2.8 1.4s1.6-1.4 2.8-1.4 1.6 1.4 2.8 1.4 1.6-1.4 2.8-1.4 1.6 1.4 2.8 1.4 1.6-1.4 2-1.4"/><path d="M3 20.5h18"/><path d="M8 12.5V9M12 12.5V8.5M16 12.5V9"/>',
    'flowers': '<circle cx="12" cy="6.8" r="2.1"/><circle cx="16.2" cy="9.9" r="2.1"/><circle cx="14.6" cy="14.9" r="2.1"/><circle cx="9.4" cy="14.9" r="2.1"/><circle cx="7.8" cy="9.9" r="2.1"/><circle cx="12" cy="11.4" r="1.5"/><path d="M12 17V21"/>',
    'pharmacy': '<rect x="4" y="4" width="16" height="16" rx="4.4"/><path d="M12 8.6v6.8M8.6 12h6.8"/>',
    'beauty': '<path d="M9.6 21.5V13.2h4.8v8.3"/><path d="M9.6 13.2V9.4h4.8v3.8"/><path d="M10.9 9.4V4.6h2.2v4.8"/><path d="M8.6 21.5h6.8"/>',
    'gym': '<path d="M6.5 7v10M17.5 7v10"/><path d="M3 9.5v5M21 9.5v5"/><path d="M6.5 12h11"/>',
    'dental': '<path d="M12 5.4C10.6 3.9 9.2 3.3 7.9 3.9 6.1 4.7 5.3 6.4 5.3 8.7c0 1.9.4 3.1.9 5.2.4 1.6.6 3.1.9 4.3.2.9.6 1.3 1.1 1.3.7 0 1-.7 1.3-2.1.3-1.5.6-2.5 2.5-2.5s2.2 1 2.5 2.5c.3 1.4.6 2.1 1.3 2.1.5 0 .9-.4 1.1-1.3.3-1.2.5-2.7.9-4.3.5-2.1.9-3.3.9-5.2 0-2.3-.8-4-2.6-4.8-1.3-.6-2.7 0-4.1 1.5Z"/>',
    'carwash': '<path d="M4.5 17.5v-3.2c0-.5.2-.9.7-1.1l1.6-.7 1.7-3.6c.3-.7 1-1.1 1.7-1.1h5.6c.7 0 1.4.4 1.7 1.1l1.7 3.6 1.6.7c.5.2.7.6.7 1.1v3.2"/><path d="M4.5 17.5h15"/><circle cx="7.5" cy="17.6" r="1.6"/><circle cx="16.5" cy="17.6" r="1.6"/>',
    'apt': '<rect x="3.5" y="5" width="17" height="15.5" rx="2.4"/><path d="M8 3v4M16 3v4M3.5 10h17"/><path d="M9 15.2l2.2 2.2 3.8-3.8"/>',
    'car': '<circle cx="12" cy="12" r="8.6"/><circle cx="12" cy="12" r="2.4"/><path d="M3.6 10.4h5.9M14.5 10.4h5.9M12 14.4V20.6"/>',
    '_': '<path d="M4 9.5h16l-1.2 9a2 2 0 0 1-2 1.8H7.2a2 2 0 0 1-2-1.8L4 9.5Z"/><path d="M8.5 9.5V7a3.5 3.5 0 0 1 7 0v2.5"/>',
    'camera': '<path d="M3.6 8.9h2.8l1.4-2.1h8.4l1.4 2.1h2.8a1.7 1.7 0 0 1 1.7 1.7v7.3a1.7 1.7 0 0 1-1.7 1.7H3.6a1.7 1.7 0 0 1-1.7-1.7v-7.3a1.7 1.7 0 0 1 1.7-1.7Z"/><circle cx="12" cy="13.7" r="3.3"/>',
    'bell': '<path d="M18 9.2a6 6 0 1 0-12 0c0 4.1-1.6 5.3-1.6 5.3h15.2S18 13.3 18 9.2Z"/><path d="M10.3 18.4a1.9 1.9 0 0 0 3.4 0"/>',
  };
  window.viIcon = function (key, cls) {
    const body = window.VI_ICONS[key] || window.VI_ICONS._;
    return '<svg class="vi-ic' + (cls ? ' ' + cls : '') + '" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + body + '</svg>';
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
    /* fontPage: صاحب المحل طلب إن الخط يمسك الصفحة كلها. من غير الطلب ده، العناوين
       بتفضل على خط الستايل — يعني المحلات القديمة ما بتتغيرش لوحدها. */
    document.documentElement.setAttribute('data-display', th.fontPage ? 'font' : (th.display || 'cairo'));
    document.documentElement.setAttribute('data-dark', th.dark ? '1' : '0');
    document.body.setAttribute('data-hero', th.hero || 'image');
    document.body.setAttribute('data-card', th.card || 'soft');
    if (th.structure) document.body.setAttribute('data-structure', th.structure);
    if (th.layout) document.body.setAttribute('data-layout', th.layout);
    r.setProperty('--ratio', th.ratio || '1 / 1');
    document.body.setAttribute('data-ratio', th.ratio ? 'theme' : 'default');
    document.body.setAttribute('data-price', th.price || 'plain');
    document.body.setAttribute('data-btn', th.btn || 'round');
    document.body.setAttribute('data-desc', th.showDesc === false ? '0' : '1');
    document.body.setAttribute('data-tag', th.showTag === false ? '0' : '1');
    return th;
  };
  window.qs = function (k) { return new URLSearchParams(location.search).get(k); };
  window.slugFromPath = function () {
    const m = location.pathname.match(/\/s\/([a-z0-9\-]+)/i);
    return m ? m[1] : qs('site');
  };
})();

/* Same starter data and design for the builder and the live preview. */
window.RS_templateTheme = function (template, preset) {
  const t=TEMPLATES[template], p=PRESETS[preset]||PRESETS.modern;
  return {preset:preset, primary:(t && preset===t.preset && t.accent)||p.primary,
          bg:p.bg, surface:p.surface, text:p.text, muted:p.muted, radius:p.radius,
          hero:p.hero, font:p.font, layout:p.layout, card:p.card, dark:p.dark, ratio:p.ratio,
          price:p.price, btn:p.btn};
};
window.RS_templateContent = function (template, name, theme, phone, lang) {
  const t=TEMPLATES[template];
  /* عنوان القالب مش عنوان المحل: بنسيبه فاضي عشان صاحب المحل يكتب عنوانه،
     وما ينشرش عنوان حد تاني على صفحته */
  const shop=Object.assign({},t.defaults,{address:'',name,phone,whatsapp:phone,theme,hero:t.hero,currency:'ج.م'});
  const products=t.products.map((p,i)=>Object.assign({},p,{sort:i,active:true,minDays:p.minDays||1,fromTemplate:true}));
  /* معاينة إنجليزي: بنود القالب وأسماء الخدمات بالإنجليزي من assets/starter-en.js.
     اللي المكتب ما بعتش له ترجمة بيفضل عربي، ومفيش سطر فاضي. */
  if (lang === 'en') {
    const tag = window.RS_starterTaglineEn ? window.RS_starterTaglineEn(template) : '';
    if (tag) shop.tagline = tag;
    /* ساعات العمل مكتوبة عربي في القوالب ('10 ص - 11 م' و '24 ساعة')،
       وفي المعاينة الإنجليزية بتتقرا إنجليزي */
    const hrs = String(shop.hours || '');
    if (/24\s*ساعة/.test(hrs)) shop.hours = 'Open 24 hours';
    else if (/[صم]/.test(hrs)) shop.hours = hrs.replace(/(\d+)\s*ص/g, '$1 AM').replace(/(\d+)\s*م/g, '$1 PM').replace(/\s*-\s*/g, ' – ');
    products.forEach(p => {
      const en = window.RS_starterEn ? window.RS_starterEn(template, p.name) : '';
      if (en) { p.name_ar = p.name; p.name = en; }
      /* وصف البند: لو له ترجمة من المكتب بنحطها في descr_en، واللي لسه من غير
         ترجمة بيتشال في الواجهة الإنجليزية بدل ما نعرض عربي تحت اسم إنجليزي */
      const dEn = window.RS_starterDescrEn ? window.RS_starterDescrEn(template, p.descr) : '';
      /* بنكتب الاثنين: descr_en لصفحة المحل، و descr نفسه للنُسخ اللي بتترسم
         قبل ما الحقل الإنجليزي يوصلها — وإلا سطر عربي بيفضل تحت اسم إنجليزي */
      if (en) { if (dEn) { p.descr_ar = p.descr; p.descr = dEn; p.descr_en = dEn; } else p.descr = ''; }
      /* شرائح الأقسام: بنحطّ الاسم الإنجليزي جنب العربي على البند نفسه، وصفحة المحل
         بتقراه من category_en (نفس اللي بيعمله الداشبورد). القسم العربي بيفضل زي ما هو
         لأنه مفتاح التجميع والفلترة. */
      const catEn = window.RS_starterCategoryEn ? window.RS_starterCategoryEn(template, p.category) : '';
      if (catEn) p.category_en = catEn;
    });
  }
  return {shop, products};
};

/* رقم المحل الحقيقي: القوالب بتحط 01000000000، وده مش رقم.
   نفس القاعدة اللي بيستخدمها الداشبورد وصفحة المحل، عشان التلاتة ما يختلفوش. */
window.RS_PHONE_REAL = function(shop){
  const n = String((shop && shop.phone) || '').replace(/\D/g, '');
  return n.length >= 8 && n !== '01000000000';
};

/* بوابة الطلب: المحل مايستقبلش طلبات أونلاين وهو لسه على رقم القالب،
   لأن الطلب بيروح لمحل محدش يقدر يوصله. الديمو بيفضل بيفتح طلبات عشان نعرض التمبلت. */
/* ↑ مؤقت ومقصود: دول محلي مازن نفسه، ومش بنوقفهم من غير كلامه.
   بيتشالوا أول ما يحط رقم حقيقي لكل واحد (رقم واحد في «الموبايل» في بيانات المحل). */
/* عنوان القالب: القوالب بتحط عنوان جاهز، وده مش عنوان المحل.
   نفس الخريطة هنا وفي الداشبورد، عشان الاتنين ما يختلفوش. */
window.RS_TPL_ADDR = {
  cafe:'شارع 9، المعادي', barber:'شارع الهرم، الجيزة', shop:'فيصل، الجيزة',
  bakery:'المهندسين، الجيزة', flowers:'الشيخ زايد، الجيزة', pharmacy:'مصر الجديدة، القاهرة',
  beauty:'التجمع الخامس، القاهرة', gym:'حدائق الأهرام، الجيزة', dental:'الدقي، الجيزة',
  carwash:'الشيخ زايد، الجيزة', clothes:'مدينة نصر، القاهرة', elec:'شارع التحرير، الدقي',
  laundry:'فيصل، الجيزة', tailor:'المهندسين، الجيزة', studio:'المهندسين، الجيزة'
};
/* عنوان المحل الحقيقي: مكتوب، ومش عنوان القالب */
window.RS_ADDR_REAL = function(shop){
  const a = String((shop && shop.address) || '').trim();
  if (!a) return false;
  const tpl = window.RS_TPL_ADDR[String((shop && shop.template) || '')];
  return !(tpl && a === tpl);
};
window.RS_ORDER_GATE_OK = function(shop){
  if (!shop) return false;
  if (shop.demo) return true;
  /* البوابة بتقف على الرقم مش على حساب صاحب المحل: محل من غير داشبورد بياخد طلبات
     طول ما رقمه حقيقي، والطلب بيوصله على واتساب من شاشة التأكيد. الرقم الوهمي لسه بيقفلها.
     (الاستثناء القديم بالسلاجز اتشال — المحلين دول بقوا ديمو، والديمو فوقه بيرجع true.) */
  return window.RS_PHONE_REAL(shop);
};

/* خطوات تجهيز المحل: مصدر واحد بيقراه الداشبورد وصفحة البداية، عشان شاشتين ما يقولوش حاجتين مختلفتين.
   shop وproducts زي ما هما في الداشبورد، وtpl هو قالب النشاط. */
window.RS_SETUP_STEPS = function(shop, products, tpl){
  shop = shop || {}; products = Array.isArray(products) ? products : []; tpl = tpl || {};
  const def = tpl.defaults || {};
  const realPhone = String(shop.phone || '').replace(/\D/g, '');
  const same = (a, b) => String(a || '').trim() !== '' && String(a || '').trim() === String(b || '').trim();
  const addrIsTpl = same(shop.address, def.address);
  const hoursIsTpl = same(shop.hours, def.hours);
  const heroIsTpl = same(shop.hero, tpl.hero);
  const hasPhoto = !!(shop.hero && !heroIsTpl) || products.some(p => p && p.image && !p.fromTemplate);
  /* كل بند معاه نسخته الإنجليزية (t_en). الداشبورد الإنجليزي أول شاشة صاحب المحل
     بيشوفها، فما ينفعش تكون عربي. النص العربي هو الافتراضي لو النص الإنجليزي ناقص. */
  return [
    {k:'name',  ok:!!shop.name && shop.name !== def.name,                       t:'اسم المحل',                       t_en:'Shop name',                     tab:'info'},
    {k:'phone', ok:realPhone.length >= 8 && realPhone !== '01000000000',        t:'رقم موبايل حقيقي',                t_en:'Your mobile number',            tab:'info'},
    {k:'addr',  ok:!!(shop.address && String(shop.address).trim()) && !addrIsTpl, t:addrIsTpl?'العنوان لسه عنوان القالب':'العنوان', t_en:addrIsTpl?"Address is still the template's":'Address', tab:'info'},
    {k:'hours', ok:!!(shop.hours && String(shop.hours).trim()) && !hoursIsTpl,  t:hoursIsTpl?'المواعيد لسه مواعيد القالب':'مواعيد العمل', t_en:hoursIsTpl?"Hours are still the template's":'Opening hours', tab:'info'},
    {k:'handle',ok:!!shop.handle,                                              t:'لينك المحل باسمه',                t_en:"Your shop's own link",           tab:'info'},
    /* صورة الغلاف بتتحط في تبويب التصميم (#heroUrl + زرار الرفع + حفظ التصميم)،
       والبند ده بيتكلم عنها، فالإصلاح لازم يودّي على التصميم. */
    {k:'photo', ok:hasPhoto,                                                   t:(heroIsTpl && !hasPhoto)?'لسه صورة القالب':'صورة واحدة على الأقل', t_en:(heroIsTpl && !hasPhoto)?"Still the template's photo":'At least one photo', tab:'design'}
  ];
};
