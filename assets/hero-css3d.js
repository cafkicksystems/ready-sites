/* CSS 3D phone: the same object as the WebGL hero, built from layers instead of a
   renderer. Costs about 2KB, runs on the compositor, and needs no gate: if the
   script never runs, the still underneath stays exactly as it is. */
(function () {
  var CSS = ''
    + '.hc3d{position:relative;width:100%;height:100%;perspective:1400px;perspective-origin:50% 45%}'
    + '.hc3d-glow{position:absolute;left:50%;top:50%;width:132%;height:120%;transform:translate(-50%,-50%);border-radius:50%;background:radial-gradient(closest-side,rgba(240,113,60,.22),rgba(240,113,60,.07) 58%,rgba(240,113,60,0) 100%);filter:blur(10px);pointer-events:none}'
    + '.hc3d-shadow{position:absolute;left:50%;bottom:-6%;width:78%;height:9%;transform:translateX(-50%);border-radius:50%;background:radial-gradient(closest-side,rgba(0,0,0,.55),rgba(0,0,0,.25) 60%,rgba(0,0,0,0) 100%);filter:blur(7px);pointer-events:none}'
    + '.hc3d-body{position:relative;width:100%;height:100%;transform-style:preserve-3d;will-change:transform}'
    + '.hc3d-frame{position:absolute;inset:0;border-radius:13% / 6.4%;background:linear-gradient(148deg,#4a423a 0%,#241f1a 26%,#15120f 52%,#241f1a 76%,#3b342d 100%);box-shadow:inset 0 0 0 1.5px rgba(255,255,255,.10),inset 0 2px 1px rgba(255,255,255,.18),inset 0 -3px 2px rgba(0,0,0,.55),0 26px 46px -18px rgba(0,0,0,.75);transform:translateZ(0)}'
    + '.hc3d-edge{position:absolute;inset:0;border-radius:13% / 6.4%;background:linear-gradient(90deg,rgba(255,255,255,.22),rgba(255,255,255,0) 8%,rgba(255,255,255,0) 92%,rgba(0,0,0,.45));mix-blend-mode:screen;opacity:.55;pointer-events:none}'
    + '.hc3d-scr{position:absolute;inset:3.1% 4.4%;border-radius:10.5% / 5.2%;overflow:hidden;background:#0b0a09;transform:translateZ(9px);box-shadow:0 0 0 1px rgba(0,0,0,.85),inset 0 0 24px rgba(0,0,0,.55)}'
    + '.hc3d-scr img{width:100%;height:100%;object-fit:cover;object-position:top;display:block;transform:scale(1.04);will-change:transform}'
    + '.hc3d-glass{position:absolute;inset:0;background:linear-gradient(118deg,rgba(255,255,255,.16) 0%,rgba(255,255,255,.05) 22%,rgba(255,255,255,0) 44%,rgba(255,255,255,0) 100%);pointer-events:none}'
    + '.hc3d-notch{position:absolute;top:2.1%;left:50%;transform:translate(-50%,0) translateZ(11px);width:24%;height:1.9%;border-radius:99px;background:#070605;box-shadow:inset 0 0 0 1px rgba(255,255,255,.05);z-index:4}'
    + '@media(prefers-reduced-motion:reduce){.hc3d-body{transform:none!important}}';

  function inject() {
    if (document.getElementById('hc3d-style')) return;
    var s = document.createElement('style');
    s.id = 'hc3d-style';
    s.textContent = CSS;
    document.head.appendChild(s);
  }

  function mount(host, opts) {
    opts = opts || {};
    if (!host) return { ok: false };
    inject();
    var screen = opts.screen || host.dataset.screen || '';
    host.innerHTML =
      '<div class="hc3d">' +
        '<div class="hc3d-glow"></div>' +
        '<div class="hc3d-shadow"></div>' +
        '<div class="hc3d-body">' +
          '<div class="hc3d-frame"></div>' +
          '<div class="hc3d-edge"></div>' +

          '<div class="hc3d-scr"><img alt="" src="' + screen + '"><div class="hc3d-glass"></div></div>' +
        '</div>' +
      '</div>';

    host.dataset.mounted = '1';
    if (opts.still) opts.still.classList.add('is-out');
    var body = host.querySelector('.hc3d-body');
    var img = host.querySelector('.hc3d-scr img');
    var state = { target: 0, cur: 0, raf: 0, running: false, frames: 0, t0: 0, last: 0 };

    function onScroll() {
      var r = host.getBoundingClientRect();
      var vh = window.innerHeight || 800;
      state.target = Math.max(-1, Math.min(1, (vh * 0.5 - (r.top + r.height / 2)) / vh));
    }

    function frame(now) {
      if (!state.running) return;
      var dt = Math.min(0.05, (now - state.t0) / 1000) || 0.016;
      state.t0 = now;
      state.cur += (state.target - state.cur) * Math.min(1, dt * 4.5);
      var idle = Math.sin(now / 2600) * 0.05;
      var ry = -11 + state.cur * 9 + idle * 3;          /* درجات */
      var rx = 3.2 - state.cur * 4 + Math.sin(now / 3400) * 0.8;
      var ty = Math.sin(now / 3000) * 4;
      body.style.transform = 'rotateX(' + rx.toFixed(2) + 'deg) rotateY(' + ry.toFixed(2) + 'deg) translate3d(0,' + ty.toFixed(2) + 'px,0)';
      /* الشاشة تتحرك عكس الدوران شوية: بيدي إحساس بالعمق جوه الجهاز نفسه */
      if (img) img.style.transform = 'scale(1.04) translateX(' + (ry * -0.35).toFixed(2) + 'px)';
      state.frames++;
      if (state.frames % 30 === 0) state.fps = Math.round(1000 / Math.max(1, now - state.last || 16));
      state.last = now;
      state.raf = requestAnimationFrame(frame);
    }

    function start() {
      if (state.running) return;
      state.running = true;
      state.t0 = performance.now();
      state.last = state.t0;
      onScroll();
      state.cur = state.target;
      state.raf = requestAnimationFrame(frame);
      host.classList.add('is-live');
    }
    function stop() {
      state.running = false;
      cancelAnimationFrame(state.raf);
      host.classList.remove('is-live');
    }

    if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
      var io = new IntersectionObserver(function (es) {
        es.forEach(function (e) { e.isIntersecting ? start() : stop(); });
      }, { threshold: 0.05 });
      io.observe(host);
      window.addEventListener('scroll', onScroll, { passive: true });
      document.addEventListener('visibilitychange', function () { document.hidden ? stop() : null; });
    }

    window.__heroCss3d = {
      get fps() { return state.fps || 0; },
      sample: function (ms) {
        ms = ms || 1000;
        return new Promise(function (res) {
          var a = state.frames, t = performance.now();
          setTimeout(function () { res(Math.round(((state.frames - a) * 1000) / (performance.now() - t))); }, ms);
        });
      },
      stop: stop, start: start
    };
    return { ok: true };
  }

  window.HeroCss3d = { mount: mount };

  /* الصفحة اللي فيها #hero3d بتشتغل لوحدها: السكربت defer، فمفيش سطر زيادة في HTML */
  function auto() {
    var host = document.querySelector('#hero3d[data-screen]');
    if (!host || host.dataset.mounted === '1') return;
    var still = document.getElementById('hero3d-still');
    var r = mount(host, { screen: host.dataset.screen, still: still });
    if (r.ok && still) still.classList.add('is-out');
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', auto);
  else auto();
})();
