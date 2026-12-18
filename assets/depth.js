/* عمق في قالب المحل نفسه: مشهد الهيرو بيتحرك على طبقات مع السكرول، وكروت
   المنتجات بتميل مع المؤشر على الكمبيوتر وبتستقر وهي داخلة على الموبايل.
   كله CSS و transform بس — مفيش مكتبة، ومفيش حاجة بتتحمّل. اللي مش بيشغّل
   الحركة بيشوف الصفحة زي ما هي بالظبط. */
(function () {
  var reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (reduced) return;

  var root = document.documentElement;

  /* ---------- ١. الهيرو: طبقات بتتحرك بسرعات مختلفة ---------- */
  function heroDepth() {
    var media = document.querySelector('.hero .media');
    if (!media || media.dataset.depth === '1') return;
    /* الطبقات محتاجة صورة في الهيرو. ثيمات الهيرو الملوّن أو المقسم مش هتستفيد،
       وسايبينها زي ما هي بدل ما نعمل حركة مش لها لازمة. */
    var variant = document.body.getAttribute('data-hero') || 'image';
    if (variant !== 'image' || !media.querySelector('img')) return;
    media.dataset.depth = '1';
    media.classList.add('depth-hero');
    if (!media.querySelector('.depth-fg')) {
      var fg = document.createElement('span');
      fg.className = 'depth-fg';
      fg.setAttribute('aria-hidden', 'true');
      media.appendChild(fg);
    }
    var img = media.querySelector('img');
    var txt = media.querySelector('.txt');
    var fg = media.querySelector('.depth-fg');
    var cur = 0, target = 0, raf = 0, running = false;

    function measure() {
      var r = media.getBoundingClientRect();
      var vh = window.innerHeight || 800;
      /* ٠ لما الهيرو في نص الشاشة، ١ لما يطلع فوق خالص */
      target = Math.max(0, Math.min(1, (vh * 0.85 - r.top) / (vh * 0.85)));
    }
    function frame() {
      if (!running) return;
      cur += (target - cur) * 0.12;
      if (Math.abs(target - cur) < 0.001) cur = target;
      if (img) img.style.transform = 'translate3d(0,' + (-cur * 26).toFixed(2) + 'px,0) scale(1.06)';
      if (txt) txt.style.transform = 'translate3d(0,' + (cur * 16).toFixed(2) + 'px,0)';
      if (fg) fg.style.transform = 'translate3d(0,' + (-cur * 10).toFixed(2) + 'px,0)';
      if (cur !== target) raf = requestAnimationFrame(frame);
      else running = false;
    }
    function kick() {
      measure();
      if (!running) { running = true; raf = requestAnimationFrame(frame); }
    }
    window.addEventListener('scroll', kick, { passive: true });
    window.addEventListener('resize', kick, { passive: true });
    kick();
  }

  /* ---------- ٢. الكروت: ميل حقيقي مع المؤشر، واستقرار مع السكرول ---------- */
  function cardDepth() {
    var fine = matchMedia('(hover:hover) and (pointer:fine)').matches;

    function wire(card) {
      if (card.dataset.depth === '1') return;
      card.dataset.depth = '1';
      card.classList.add('depth-card');
      if (!fine) return;
      var raf = 0, tx = 0, ty = 0, cx = 0, cy = 0, active = false;

      function apply() {
        cx += (tx - cx) * 0.18;
        cy += (ty - cy) * 0.18;
        card.style.transform = 'perspective(760px) rotateX(' + (-cy * 6).toFixed(2) + 'deg) rotateY(' + (cx * 6).toFixed(2) + 'deg) translateZ(0)';
        if (Math.abs(tx - cx) > 0.001 || Math.abs(ty - cy) > 0.001) raf = requestAnimationFrame(apply);
        else { raf = 0; if (!active && !tx && !ty) card.style.transform = ''; }
      }
      function move(e) {
        var r = card.getBoundingClientRect();
        tx = Math.max(-1, Math.min(1, (e.clientX - r.left) / r.width * 2 - 1));
        ty = Math.max(-1, Math.min(1, (e.clientY - r.top) / r.height * 2 - 1));
        if (!raf) raf = requestAnimationFrame(apply);
      }
      card.addEventListener('pointerenter', function () { active = true; });
      card.addEventListener('pointermove', move);
      card.addEventListener('pointerleave', function () {
        active = false; tx = 0; ty = 0;
        if (!raf) raf = requestAnimationFrame(apply);
      });
    }

    /* على الموبايل: الكارت بيدخل مايل شوية وبيستقر — مرة واحدة، مش كل فريم */
    var io = null;
    if (!fine && 'IntersectionObserver' in window) {
      io = new IntersectionObserver(function (es) {
        es.forEach(function (en) {
          if (!en.isIntersecting) return;
          en.target.classList.add('depth-settle');
          io.unobserve(en.target);
        });
      }, { rootMargin: '0px 0px -6% 0px', threshold: 0.15 });
    }
    function scan() {
      var cards = document.querySelectorAll('.p-card:not([data-depth])');
      for (var i = 0; i < cards.length; i++) {
        wire(cards[i]);
        if (io) { cards[i].classList.add('depth-armed'); io.observe(cards[i]); }
      }
    }
    scan();
  }

  /* صفحة المحل بتترسم بعد ما البيانات توصل، فمش كفاية ندوس مرة واحدة عند التحميل:
     بنعيد المحاولة مع كل رسم جديد، بنفس المراقب اللي بيمسك الكروت. */
  function scanAll() { heroDepth(); cardDepth(); }
  function boot() {
    scanAll();
    if (!('MutationObserver' in window)) return;
    var t = 0;
    new MutationObserver(function () { clearTimeout(t); t = setTimeout(scanAll, 80); })
      .observe(document.body, { childList: true, subtree: true });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot);
  else boot();
})();
