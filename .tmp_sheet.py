# -*- coding: utf-8 -*-
"""Builds the printable QR sheet: one card per open demo, QR plus what it opens."""
import io, os

ROWS = [
    ('apt', 'demo-apt', 'شقق النخبة للإيجار', 'شقق وفيلات للإيجار'),
    ('bakery', 'hlwyat-alsaada', 'حلويات السعادة', 'حلويات ومخبوزات'),
    ('barber', 'salwn-alanaqa', 'صالون الأناقة', 'حلاق وصالون'),
    ('beauty', 'mrkz-lmsa-jmal', 'مركز لمسة جمال', 'مركز تجميل'),
    ('cafe', 'caf', 'Caf', 'كافيه ومطعم'),
    ('cafe-en', 'corner-cafe-en', 'Corner Cafe', 'كافيه بالإنجليزي'),
    ('car', 'demo-car', 'عربيات النخبة للإيجار', 'عربيات للإيجار'),
    ('carwash', 'mgsla-alnkba', 'مغسلة النخبة', 'مغسلة سيارات'),
    ('clothes', 'bwtk-lmsa', 'بوتيك لمسة', 'ملابس وموضة'),
    ('dental', 'ayada-d-ahmd-llasnan', 'عيادة د. أحمد للأسنان', 'عيادة أسنان'),
    ('elec', 'tk-zwn', 'تك زون', 'إلكترونيات وموبايلات'),
    ('flowers', 'wrd-alyasmyn', 'ورد الياسمين', 'ورد وهدايا'),
    ('gym', 'jym-alqwa', 'جيم القوة', 'جيم ولياقة'),
    ('laundry', 'demo-laundry', 'مغسلة النور', 'مغسلة ودراي كلين'),
    ('pharmacy', 'sydlya-alsfa', 'صيدلية الشفاء', 'صيدلية وعناية'),
    ('shop', 'demo-shop', 'سوبر ماركت البركة', 'سوبر ماركت'),
    ('studio', 'demo-studio', 'ستوديو النور', 'استوديو تصوير'),
    ('tailor', 'demo-tailor', 'خياط الأناقة', 'خياط وتفصيل'),
]

cards = []
for trade, handle, name, kind in ROWS:
    png = '/downloads/qr/%s-%s.png' % (trade, handle)
    assert os.path.exists(png), png
    cards.append("""
  <figure class="c">
    <img src="qr/%s-%s.png" alt="QR %s">
    <figcaption><b>%s</b><span>%s</span><em>امسح الكود وشوفه على موبايلك</em></figcaption>
  </figure>""" % (trade, handle, name, name, kind))

html = """<!doctype html>
<html lang="ar" dir="rtl"><head><meta charset="utf-8">
<title>أكواد النماذج — Readysite</title>
<style>
  @page{size:A4;margin:12mm}
  *{box-sizing:border-box}
  body{margin:0;font:14px/1.6 'Almarai','Cairo',system-ui,sans-serif;color:#141414;background:#fff}
  h1{font:700 20px/1.3 'Amiri',serif;margin:0 0 2px}
  p.sub{margin:0 0 12px;font-size:11.5px;color:#555}
  .grid{display:grid;grid-template-columns:repeat(3,1fr);gap:8mm 6mm}
  .c{margin:0;break-inside:avoid;text-align:center;border:1px solid #e2ded6;border-radius:6px;padding:4mm 3mm}
  .c img{width:100%;height:auto;display:block;max-width:46mm;margin:0 auto 2mm}
  .c figcaption{display:block}
  .c b{display:block;font-size:13px}
  .c span{display:block;font-size:11px;color:#6b6558}
  .c em{display:block;font-size:10px;color:#9a9284;font-style:normal;margin-top:1mm}
</style></head><body>
<h1>أكواد النماذج — %d نموذج شغال</h1>
<p class="sub">كل كود بيفتح النموذج بتاع نوعه على النت. اطبع الورقة، وحد يمسح الكود من موبايله ويفتحه على طول.</p>
<div class="grid">%s
</div>
</body></html>""" % (len(ROWS), ''.join(cards))

io.open('/downloads/qr/sheet.html', 'w', encoding='utf-8').write(html)
print('sheet written:', len(ROWS), 'cards')
