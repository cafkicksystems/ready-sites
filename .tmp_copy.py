# -*- coding: utf-8 -*-
import io

p = 'site.html'
s = io.open(p, encoding='utf-8').read()
old_helper = "const demoWa=()=>String((window.RS_DEMO_WA||'')).replace(/\\D/g,'');\n"
assert s.count(old_helper) == 1, ('helper count', s.count(old_helper))
helper = old_helper + (
    "/* \u0631\u0633\u0627\u0644\u0629 \u0627\u0644\u062f\u064a\u0645\u0648 \u0628\u062a\u062d\u0645\u0644 \u0627\u0633\u0645 \u0627\u0644\u0646\u0645\u0648\u0630\u062c \u0648\u0646\u0634\u0627\u0637\u0647\u060c \u0639\u0634\u0627\u0646 \u0627\u0644\u0644\u064a \u0628\u064a\u0642\u0631\u0627\u0647\u0627 \u064a\u0639\u0631\u0641 \u0647\u0648 \u0641\u0627\u062a\u062d \u0625\u064a\u0647 \u0628\u0627\u0644\u0638\u0628\u0637 */\n"
    "const demoMsg=()=>{const t=(window.TEMPLATES||{})[shop&&shop.template]||{};return tx('demo.msg').replace('{shop}',sname()||'').replace('{trade}',t.label||'');};\n"
)
s = s.replace(old_helper, helper)
n = s.count("encodeURIComponent(tx('demo.msg'))")
s = s.replace("encodeURIComponent(tx('demo.msg'))", "encodeURIComponent(demoMsg())")
io.open(p, 'w', encoding='utf-8').write(s)
print('site.html demo.msg call sites replaced:', n)

p = 'i18n.js'
s = io.open(p, encoding='utf-8').read()
ar_old = "'demo.msg': '\u0623\u0646\u0627 \u0634\u0648\u0641\u062a \u0627\u0644\u062f\u064a\u0645\u0648 \u0628\u062a\u0627\u0639 \u0627\u0644\u0645\u062d\u0644 \u0648\u0639\u062c\u0628\u0646\u064a \u0627\u0644\u0634\u063a\u0644. \u062d\u0627\u0628\u0628 \u0623\u0639\u0631\u0641 \u0623\u0643\u062a\u0631 \u0625\u0632\u0627\u064a \u0623\u0639\u0645\u0644 \u0648\u0627\u062d\u062f \u0632\u064a\u0647 \u0644\u0645\u062d\u0644\u064a.',"
ar_new = "'demo.msg': '\u0627\u0644\u0633\u0644\u0627\u0645 \u0639\u0644\u064a\u0643\u0645\u060c \u0623\u0646\u0627 \u0641\u0627\u062a\u062d \u0646\u0645\u0648\u0630\u062c {shop} \u2014 {trade}\u060c \u0648\u0639\u062c\u0628\u0646\u064a \u0627\u0644\u0634\u0643\u0644 \u062f\u0647. \u0639\u0627\u064a\u0632 \u0645\u0648\u0642\u0639 \u0632\u064a \u0643\u062f\u0647 \u0644\u0645\u062d\u0644\u064a. \u0625\u064a\u0647 \u0627\u0644\u062e\u0637\u0648\u0629 \u0627\u0644\u0644\u064a \u0628\u0639\u062f\u0647\u0627\u061f',"
en_old = "'demo.msg': 'I saw the shop demo and liked the work. I would like to know more about making one like it for my shop.',"
en_new = "'demo.msg': 'Hi \u2014 I just opened the {shop} demo ({trade}) and I like this look. I want a site like it for my shop. What\\'s the next step?',"
assert s.count(ar_old) == 1, ('ar', s.count(ar_old))
assert s.count(en_old) == 1, ('en', s.count(en_old))
s = s.replace(ar_old, ar_new).replace(en_old, en_new)
io.open(p, 'w', encoding='utf-8').write(s)
print('i18n demo.msg updated in both languages')
