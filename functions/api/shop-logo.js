/* /api/shop-logo — the one door an SVG logo comes through.
   The file is read here, cleaned, and refused if anything dangerous survives the cleaning.
   Only then is it written to the public bucket with the caller's own token, so a logo that
   never passed this check cannot be stored. The console then records the path on the shop.

   Why cleaning and not just "no SVG": the owner wants SVG logos. SVG can carry script, event
   handlers and external references; displayed as <img> the script never runs, but a link opened
   directly would run it on the storage origin. So the stored bytes are clean, not just the way
   we show them. */

const SB_URL = 'https://qsowtwpnpgbvfhdpeeox.supabase.co';
const SB_KEY = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P';
const BUCKET = 'shop-images';

export async function onRequestPost({ request }) {
  const auth = request.headers.get('Authorization') || '';
  if (!/^Bearer\s+\S+$/.test(auth.trim())) return json({ ok: false, error: 'auth_required' }, 401);

  let form;
  try { form = await request.formData(); } catch (e) { return json({ ok: false, error: 'bad_body' }, 400); }
  const slug = String(form.get('slug') || '').trim().toLowerCase();
  const file = form.get('file');
  if (!/^[a-z0-9-]{3,60}$/.test(slug)) return json({ ok: false, error: 'slug' }, 400);
  if (!file || typeof file === 'string') return json({ ok: false, error: 'file' }, 400);

  /* permission first: the shop must be one this caller may edit */
  const gate = await rpc('console_shop_logo', { p_slug: slug }, auth);
  if (!gate || gate.ok !== true) return json({ ok: false, error: 'auth' }, 403);
  const maxKb = Number(gate.max_kb) > 0 ? Number(gate.max_kb) : 512;

  const buf = new Uint8Array(await file.arrayBuffer());
  if (buf.byteLength === 0) return json({ ok: false, error: 'empty' }, 400);
  if (buf.byteLength > maxKb * 1024) return json({ ok: false, error: 'too_big', max_kb: maxKb }, 413);

  const kind = sniff(buf, file.type || '', file.name || '');
  if (!kind) return json({ ok: false, error: 'type' }, 415);

  let bytes = buf, mime = kind.mime, ext = kind.ext;
  if (kind.mime === 'image/svg+xml') {
    let text;
    try { text = new TextDecoder('utf-8', { fatal: true }).decode(buf); }
    catch (e) { return json({ ok: false, error: 'svg_not_utf8' }, 415); }
    const clean = cleanSvg(text);
    if (!clean.ok) return json({ ok: false, error: 'svg_unsafe', why: clean.why }, 422);
    bytes = new TextEncoder().encode(clean.svg);
  }

  const path = 'logo/' + slug + '/logo.' + ext;
  const up = await fetch(SB_URL + '/storage/v1/object/' + BUCKET + '/' + path, {
    method: 'POST',
    headers: { apikey: SB_KEY, Authorization: auth.trim(), 'Content-Type': mime, 'x-upsert': 'true', 'cache-control': 'max-age=3600' },
    body: bytes
  });
  if (!up.ok) {
    let t = ''; try { t = await up.text(); } catch (e) {}
    return json({ ok: false, error: 'upload', status: up.status, detail: t.slice(0, 200) }, 502);
  }

  const set = await rpc('shop_logo_set', { p_slug: slug, p_path: path }, auth);
  if (!set || set.ok !== true) return json({ ok: false, error: (set && set.error) || 'save' }, 502);
  return json({ ok: true, path: path, mime: mime, bytes: bytes.byteLength }, 200);
}

async function rpc(fn, body, auth) {
  const r = await fetch(SB_URL + '/rest/v1/rpc/' + fn, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', apikey: SB_KEY, Authorization: auth.trim() },
    body: JSON.stringify(body)
  });
  if (!r.ok) return null;
  try { return await r.json(); } catch (e) { return null; }
}

function sniff(buf, type, name) {
  const b = buf;
  if (b.length > 8 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) return { mime: 'image/png', ext: 'png' };
  if (b.length > 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return { mime: 'image/jpeg', ext: 'jpg' };
  if (b.length > 12 && b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46 &&
      b[8] === 0x57 && b[9] === 0x45 && b[10] === 0x42 && b[11] === 0x50) return { mime: 'image/webp', ext: 'webp' };
  const head = new TextDecoder('utf-8', { fatal: false }).decode(b.subarray(0, Math.min(b.length, 400))).trim();
  if (/^(<\?xml[^>]*\?>\s*)?(<!--[\s\S]*?-->\s*)*<svg[\s>]/i.test(head)) return { mime: 'image/svg+xml', ext: 'svg' };
  return null;
}

/* التنظيف: نشيل أي حاجة قابلة للتنفيذ أو بتروح لدومين تاني، وبعدها نتأكد إن مفيش حاجة
   خطرة فضلت. أي ملف مايعديش الفحص بيرجع مرفوض — مش بنصلّحه ونسيبه. */
function cleanSvg(src) {
  let s = String(src);
  if (s.length > 2_000_000) return { ok: false, why: 'too_large' };
  s = s.replace(/<!--[\s\S]*?-->/g, '');
  s = s.replace(/<!DOCTYPE[^>]*>/gi, '');

  /* عناصر قابلة للتنفيذ أو بتجيب محتوى خارجي */
  const banned = 'script|foreignObject|iframe|object|embed|audio|video|handler|listener|set|animate|animateTransform|animateMotion';
  s = s.replace(new RegExp('<\\s*(' + banned + ')\\b[\\s\\S]*?<\\s*\\/\\s*\\1\\s*>', 'gi'), '');
  s = s.replace(new RegExp('<\\s*(' + banned + ')\\b[^>]*\\/?>', 'gi'), '');

  /* event handlers بأي شكل */
  s = s.replace(/\son[a-z]+\s*=\s*"[^"]*"/gi, '');
  s = s.replace(/\son[a-z]+\s*=\s*'[^']*'/gi, '');
  s = s.replace(/\son[a-z]+\s*=\s*[^\s>]+/gi, '');

  /* أي مرجع خارجي أو جافاسكريبت في href/src/style */
  s = s.replace(/\s(href|xlink:href|src)\s*=\s*"\s*(https?:|\/\/|javascript:|data:text\/html)[^"]*"/gi, '');
  s = s.replace(/\s(href|xlink:href|src)\s*=\s*'\s*(https?:|\/\/|javascript:|data:text\/html)[^']*'/gi, '');
  s = s.replace(/@import[^;]+;/gi, '');
  s = s.replace(/url\(\s*['"]?\s*(https?:|\/\/|javascript:)[^)]*\)/gi, 'none');

  const body = s.trim();
  if (!/^<\?xml/i.test(body) && !/^<svg[\s>]/i.test(body) && !/^<!--/i.test(body)) return { ok: false, why: 'not_svg' };
  if (!/<\/svg>\s*$/i.test(body)) return { ok: false, why: 'not_closed' };

  /* الفحص بعد التنظيف: لو أي أثر لسه موجود، الملف مرفوض */
  if (/<script/i.test(body)) return { ok: false, why: 'script_left' };
  if (/\son[a-z]+\s*=/i.test(body)) return { ok: false, why: 'handler_left' };
  if (/javascript:/i.test(body)) return { ok: false, why: 'js_left' };
  if (/(href|src)\s*=\s*["']?\s*(https?:|\/\/)/i.test(body)) return { ok: false, why: 'external_left' };
  if (/@import/i.test(body)) return { ok: false, why: 'import_left' };
  /* لازم يبقى فيه شكل فعلي — svg فاضي مش لوجو */
  if (!/<(circle|path|rect|polygon|polyline|line|ellipse|text|tspan|image|g|use|defs|linearGradient|radialGradient|clipPath|mask)\b/i.test(body))
    return { ok: false, why: 'no_shape' };
  return { ok: true, svg: body };
}

const json = (o, status = 200) =>
  new Response(JSON.stringify(o), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
