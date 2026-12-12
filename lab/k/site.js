
/* الصفحة دي بيعرض فيها محل حقيقي. شريط «نموذج تجريبي» بتاع المنصة بيقعد فوق الصفحة
   جوه الموبايل، وفي مكان زي ده بيقول للزائر إن اللي شايفه لعبة — بالظبط عكس الغرض.
   بنخفيه جوه الإطار بس. صفحة المحل نفسها زي ما هي، والشريط عليها زي ما هو. */
(function () {
  /* كل إطار في الصفحة، مش واحد بس: شريط «نموذج تجريبي» بتاع المنصة بيقعد فوق صفحة
     المحل جوه الموبايل، وفي مكان زي ده بيقول للزائر إن اللي شايفه لعبة — عكس الغرض. */
  function hideOne(f) {
    try {
      var d = f.contentDocument;
      if (!d || !d.head || d.getElementById('rsFrameHide')) return;
      var st = d.createElement('style');
      st.id = 'rsFrameHide';
      st.textContent = '.demo-bar{display:none!important}';
      d.head.appendChild(st);
    } catch (e) {}
  }
  function hideAll() {
    Array.prototype.forEach.call(document.querySelectorAll('iframe'), hideOne);
  }
  Array.prototype.forEach.call(document.querySelectorAll('iframe'), function (f) {
    f.addEventListener('load', function () { hideOne(f); });
  });
  hideAll();
  setTimeout(hideAll, 1200);
})();


/* الهيكل بيتشال أول ما الصفحة الحقيقية تخلص تحميل، والمساحة محجوزة من الأول فمفيش قفزة. */
(function () {
  Array.prototype.forEach.call(document.querySelectorAll('.phone .screen'), function (box) {
    var f = box.querySelector('iframe');
    if (!f) return;
    function done() { box.classList.add('ready'); }
    f.addEventListener('load', done);
    try { if (f.contentDocument && f.contentDocument.readyState === 'complete' && f.contentDocument.body && f.contentDocument.body.innerHTML.length > 200) done(); } catch (e) {}
  });
})();


/* الأبواب: كل واحد بيحمّل صفحة المحل الحقيقية في نفس الإطار.
   الصفحة بتتحمّل مرة واحدة لكل باب، وبعد كده بنستخدم نفس الإطار. */
(function () {
  var doors = document.getElementById('doors');
  var frame = document.getElementById('workSite');
  var nameEl = document.getElementById('workName');
  if (!doors || !frame) return;
  /* الإطار بيفتح صفحة المحل في وضع المعاينة، وإلا صفحة المحل بتحطّ فريم الموبايل
     بتاعها جوه فريم الموبايل بتاعنا: تليفون جوه تليفون. أي باب جديد بياخدها كمان. */
  function pv(u) {
    if (!u) return u;
    if (/[?&]preview=/.test(u)) return u;
    return u + (u.indexOf('?') < 0 ? '?' : '&') + 'preview=1';
  }
  Array.prototype.forEach.call(doors.querySelectorAll('.door'), function (d) {
    d.setAttribute('data-src', pv(d.getAttribute('data-src')));
  });
  if (frame.getAttribute('src')) frame.setAttribute('src', pv(frame.getAttribute('src')));
  doors.addEventListener('click', function (ev) {
    var b = ev.target.closest('.door');
    if (!b) return;
    var src = pv(b.getAttribute('data-src'));
    if (frame.getAttribute('src') !== src) frame.setAttribute('src', src);
    if (nameEl) nameEl.textContent = b.getAttribute('data-name') || '';
    Array.prototype.forEach.call(doors.querySelectorAll('.door'), function (d) {
      d.classList.toggle('on', d === b);
    });
  });
})();


/* الاسم: بيتكتب هنا، وبيتغيّر في الصفحة الحقيقية جوه الموبايل.
   بنعدّل النص في الصفحة نفسها بعد ما تحمّل، مش بنبني صفحة وهمية. */
(function () {
  var input = document.getElementById('shopName');
  var frame = document.getElementById('nameSite');
  if (!input || !frame) return;
  var shown = '';
  function paint() {
    var v = (input.value || '').trim();
    if (!v || v === shown) return;
    shown = v;
    try {
      var d = frame.contentDocument;
      if (!d) return;
      var h1 = d.querySelector('.hero .txt h1') || d.querySelector('h1');
      if (h1) h1.textContent = v;
      /* اسم المحل في الهيدر كمان، وإلا الصفحة تبقى باسمين */
      var brand = d.querySelector('.topbar .brand span');
      if (brand) brand.textContent = v;
      var logo = d.querySelector('.topbar .logo');
      if (logo) logo.textContent = v.trim().charAt(0) || '';
      if (d.title) d.title = v;
    } catch (e) {}
  }
  /* الاسم لازم يوصل للمحرر كمان، مش يفضل في المعاينة بس: اللينك بياخده معاه */
  var go = document.getElementById('goBuild');
  function carry() {
    if (!go) return;
    var v = (input.value || '').trim();
    go.href = v ? '/index.html?name=' + encodeURIComponent(v) + '#build' : '/index.html#build';
  }
  input.addEventListener('input', carry);
  input.addEventListener('change', carry);
  carry();
  input.addEventListener('input', paint);
  frame.addEventListener('load', function () { shown = ''; paint(); });
})();


/* الافتتاحية: شق نور من النص. السكربت هو اللي بيبني الطبقة، فلو حصل أي عطل مفيش طبقة
   أصلاً والصفحة كاملة من أول لحظة. مرة واحدة في الزيارة، وحركة أقل بتتخطاها كلها. */
(function () {
  var reduce = false;
  try { reduce = matchMedia('(prefers-reduced-motion: reduce)').matches; } catch (e) {}
  var seen = false;
  try { seen = sessionStorage.getItem('rs_open_v1') === '1'; } catch (e) {}
  if (reduce || seen) return;
  try { sessionStorage.setItem('rs_open_v1', '1'); } catch (e) {}

  var veil = document.createElement('div');
  veil.className = 'rs-open';
  veil.setAttribute('aria-hidden', 'true');
  veil.innerHTML = '<div class="panel l"></div><div class="panel r"></div><div class="seam"></div>' +
    '<div class="stamp"><div class="slot"></div><div class="wm">READYSITE</div></div>';
  document.body.appendChild(veil);

  var fail = setTimeout(function () { veil.className = 'rs-open done'; }, 900);
  function step(fn, ms) { setTimeout(function () { try { fn(); } catch (e) { veil.className = 'rs-open done'; } }, ms); }
  step(function () { veil.classList.add('grow'); }, 30);
  step(function () { veil.classList.add('show'); }, 150);
  step(function () { veil.classList.add('part'); }, 300);
  step(function () { veil.classList.add('done'); clearTimeout(fail); }, 620);
  window.__rsOpen = function () {
    veil.className = 'rs-open';
    setTimeout(function () { veil.classList.add('grow'); }, 30);
    setTimeout(function () { veil.classList.add('show'); }, 150);
    setTimeout(function () { veil.classList.add('part'); }, 300);
    setTimeout(function () { veil.classList.add('done'); }, 620);
  };
})();


/* السعر إعداد واحد: لو الإعداد فيه رقم بيتكتب هنا، ولو فاضي الجملة بتفضل من غير رقم.
   مش بنقول اشتراك ولا غيره — الموديل لسه مش متقرر، والصفحة مش بتوعد بحاجة مش موجودة. */
(function () {
  var lead = document.getElementById('priceLead');
  if (!lead || !window.fetch) return;
  var U = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
  var K = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';
  fetch(U + '/rest/v1/rpc/settings_public', { method: 'POST', headers: { apikey: K, 'Content-Type': 'application/json' }, body: '{}' })
    .then(function (r) { return r.ok ? r.json() : null; })
    .then(function (s) {
      var p = s && s.plan; var price = p && Number(p.price);
      if (!price || price <= 0) return;
      var cur = p.currency || 'ج.م';
      lead.innerHTML = 'السعر <b>' + price.toLocaleString('ar-EG-u-nu-latn') + ' ' + cur + '</b> — والتفاصيل بنتفق عليها على واتساب قبل ما نبدأ.';
    })
    .catch(function () {});
})();
