# -*- coding: utf-8 -*-
"""Walk the six new demos: does each page name its own shop, show its trade, and say it is a demo?"""
import io, json, re, subprocess

K = 'sb_publishable_i5nzMClBOBjJ4nA8BLw2Tw_0cPKbP5P'
SB = 'https://qsowtwpnpgbvfhdpeeox.supabase.co/rest/v1/rpc/shop_public'
SLUGS = ['demo-shop', 'demo-studio', 'demo-laundry', 'demo-tailor', 'demo-apt', 'demo-car']

def shop(slug):
    out = subprocess.run(['curl', '-s', '-X', 'POST', SB,
                          '-H', 'apikey: ' + K, '-H', 'Authorization: Bearer ' + K,
                          '-H', 'Content-Type: application/json',
                          '-d', json.dumps({'p_slug': slug})], capture_output=True, text=True).stdout
    j = json.loads(out)
    return j.get('shop') or {}, j.get('products') or []

def page(slug):
    return subprocess.run(['curl', '-sL', 'https://readysites-eg.pages.dev/s/%s?cb=%s' % (slug, __import__('random').randint(1, 99999))],
                          capture_output=True, text=True).stdout

for slug in SLUGS:
    s, products = shop(slug)
    html = page(slug)
    name = s.get('name', '')
    site_name = re.search(r'<meta property="og:site_name" content="([^"]*)"', html)
    bar = ('نموذج تجريبي' in html) or ('demo-bar' in html) or ('demo-cta' in html)
    # does the page carry this trade's own content? check the first two product names
    hits = sum(1 for p in products[:3] if p.get('name') and p['name'] in html)
    print('%-13s template=%-8s name=%s' % (slug, s.get('template'), name))
    print('   og:site_name=%r  demo-bar=%s  own products on page=%d/%d  theme.preset=%s' % (
        site_name.group(1) if site_name else None, bar, hits, min(3, len(products)),
        (s.get('theme') or {}).get('preset')))
