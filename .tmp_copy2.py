# -*- coding: utf-8 -*-
import io

def rd(p): return io.open(p, encoding='utf-8').read()
def wr(p, s): io.open(p, 'w', encoding='utf-8').write(s)

# 1) index.html demo cards: «افتحه ←» -> «افتحه من موبايلك ←»
p = 'index.html'
s = rd(p)
n = s.count('\u0627\u0641\u062a\u062d\u0647 \u2190')   # افتحه ←
s = s.replace('\u0627\u0641\u062a\u062d\u0647 \u2190', '\u0627\u0641\u062a\u062d\u0647 \u0645\u0646 \u0645\u0648\u0628\u0627\u064a\u0644\u0643 \u2190')
wr(p, s)
print('index.html card buttons:', n)

# 2) assets/lang.js: English twin for the new card label
p = 'assets/lang.js'
s = rd(p)
old = "'\u0627\u0641\u062a\u062d\u0647 \u2190':'Open it \u2190',"
assert s.count(old) == 1, s.count(old)
new = old + "'\u0627\u0641\u062a\u062d\u0647 \u0645\u0646 \u0645\u0648\u0628\u0627\u064a\u0644\u0643 \u2190':'Open it on your phone \u2190',"
s = s.replace(old, new)
wr(p, s)
print('lang.js: added EN twin for the card label')

# 3) start.html waText(): a human sentence first, the picks on one footer line
p = 'start.html'
s = rd(p)
start = s.index('  function waText(){')
end = s.index('  function paintHandoff(){')
body = s[start:end]
assert body.count('function waText') == 1
new_body = (
"  function waText(){\n"
"    var f=fontNow(), en=(window.__rsL==='en');\n"
"    var T=function(v){ if(!en||!v) return v; try{ return (window.__rsTr&&window.__rsTr(v))||v; }catch(e){ return v; } };\n"
"    var trade=tplNow().label||'\u2014', look=structNow().n, theme=presetNow().name||'\u2014', font=f.n;\n"
"    var shop=S.name||'\u2014', ph=S.phone||'\u2014';\n"
"    var nums = en ? (S.num==='arabic'?'Arabic':'Western') : (S.num==='arabic'?'\u0639\u0631\u0628\u064a':'\u0625\u0646\u062c\u0644\u064a\u0632\u064a');\n"
"    /* \u0627\u0644\u062c\u0645\u0644\u0629 \u0627\u0644\u0623\u0648\u0644\u0649 \u0628\u0646\u064a \u0622\u062f\u0645\u064a \u0628\u064a\u0642\u0631\u0627\u0647\u0627 \u0635\u0627\u062d\u0628 \u0627\u0644\u0645\u062d\u0644 \u0648\u0627\u062d\u062f\u0629 \u0648\u0627\u062d\u062f\u0629\u061b \u0627\u0644\u0627\u062e\u062a\u064a\u0627\u0631\u0627\u062a \u0628\u062a\u0642\u0639 \u0641\u064a \u0633\u0637\u0631 \u0648\u0627\u062d\u062f \u062a\u062d\u062a\u0647\u0627 */\n"
"    var head = en\n"
"      ? 'Hi, I want to build a site for my '+T(trade)+' shop called '+shop+'. I liked the '+T(look)+' look. What is the next step?'\n"
"      : '\u0627\u0644\u0633\u0644\u0627\u0645 \u0639\u0644\u064a\u0643\u0645\u060c \u0639\u0627\u064a\u0632 \u0623\u0639\u0645\u0644 \u0645\u0648\u0642\u0639 \u0644\u0645\u062d\u0644 '+trade+' \u0627\u0633\u0645\u0647 '+shop+'. \u0639\u062c\u0628\u0646\u064a \u0634\u0643\u0644 '+look+'. \u0625\u064a\u0647 \u0627\u0644\u062e\u0637\u0648\u0629 \u0627\u0644\u0644\u064a \u0628\u0639\u062f\u0647\u0627\u061f';\n"
"    var foot = en\n"
"      ? 'My picks: '+T(look)+' \u00b7 '+T(theme)+' \u00b7 '+T(font)+' \u00b7 '+nums+' numerals \u00b7 my mobile '+ph\n"
"      : '\u0627\u062e\u062a\u064a\u0627\u0631\u0627\u062a\u064a: '+look+' \u00b7 '+theme+' \u00b7 '+font+' \u00b7 \u0623\u0631\u0642\u0627\u0645 '+nums+' \u00b7 \u0645\u0648\u0628\u0627\u064a\u0644\u064a '+ph;\n"
"    return head+'\\n'+foot;\n"
"  }\n"
)
s = s[:start] + new_body + s[end:]
wr(p, s)
print('start.html waText rewritten')
