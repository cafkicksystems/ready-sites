/* OP-1P — قرار «المحل موقوف ولا شغال» في مكان واحد.
   السيرفر بيحسبه في shop_paused()، والصفحات بتعيد نفس الحساب على أي رد قديم
   (كاش، تبويب مفتوح من امبارح)، والاختبار بيستخدم نفس الدالة.
   التاريخ اللي عدّى معناه مش موقوف، من غير أي مهمة مجدولة ومن غير صف في السجل. */
(function(root){
  function pauseDecision(state, nowMs){
    const now = (nowMs === null || nowMs === undefined) ? Date.now() : Number(nowMs);
    const s = state || {};
    if (!s.paused) return { paused:false, expired:false, reason:null, until:null };
    const untilMs = s.until ? Date.parse(s.until) : NaN;
    const hasUntil = !isNaN(untilMs);
    /* تاريخ نهاية مش مقروء = إيقاف مفتوح، مش إيقاف خلص: ما نتخمش في اتجاه إن المحل شغال */
    if (hasUntil && untilMs <= now) return { paused:false, expired:true, reason:null, until:s.until };
    return { paused:true, expired:false, reason:s.reason || null, until:hasUntil ? s.until : null };
  }
  root.RS_pauseDecision = pauseDecision;
  if (typeof module !== 'undefined' && module.exports) module.exports = { pauseDecision: pauseDecision };
})(typeof window !== 'undefined' ? window : globalThis);
