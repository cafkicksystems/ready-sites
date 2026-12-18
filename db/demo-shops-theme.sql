-- The six demo shops I created by hand went in with an empty theme and no hero, so the storefront
-- fell back to its bare shell: no shop colours, no hero photo, and no demo bar. The existing demos
-- all carry a theme and a hero, which is why they look like shops and say they are demos.
--
-- Fix: give the six the theme the builder would give that trade (RS_templateTheme with the trade's
-- own default preset) and its hero photo. Only the six rows created tonight are touched, and only
-- where the theme is still the empty object I inserted, so a second run changes nothing and it can
-- never reach a row somebody else made.
--
-- Check after running: /s/demo-shop and the rest render in their own colours and show the demo bar.

begin;

update shops set theme = '{"bg":"#f3fbf9","btn":"square","card":"flat","dark":false,"font":"tajawal","hero":"image","layout":"grid","muted":"#4f6a66","preset":"fresh","price":"plain","primary":"#2a5f9e","radius":0,"ratio":"1 / 1","surface":"#ffffff","text":"#0e2a27"}'::jsonb, hero = 'https://images.pexels.com/photos/18121624/pexels-photo-18121624.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop'
 where slug = 'demo-shop' and theme = '{}'::jsonb;

update shops set theme = '{"bg":"#12100e","btn":"square","card":"flat","dark":true,"font":"cairo","hero":"image","layout":"grid","muted":"#a89f92","preset":"atelier","price":"plain","primary":"#d9cbb3","radius":0,"ratio":"4 / 5","surface":"#1a1714","text":"#f4efe7"}'::jsonb, hero = 'https://images.pexels.com/photos/19685615/pexels-photo-19685615.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop'
 where slug = 'demo-studio' and theme = '{}'::jsonb;

update shops set theme = '{"bg":"#f3fbf9","btn":"square","card":"flat","dark":false,"font":"tajawal","hero":"image","layout":"grid","muted":"#4f6a66","preset":"fresh","price":"plain","primary":"#0e7490","radius":0,"ratio":"1 / 1","surface":"#ffffff","text":"#0e2a27"}'::jsonb, hero = 'https://images.pexels.com/photos/4210863/pexels-photo-4210863.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop'
 where slug = 'demo-laundry' and theme = '{}'::jsonb;

update shops set theme = '{"bg":"#fbf7f0","btn":"square","card":"flat","dark":false,"font":"tajawal","hero":"solid","layout":"grid","muted":"#746556","preset":"classic","price":"plain","primary":"#7c2d12","radius":0,"ratio":"4 / 5","surface":"#ffffff","text":"#241a12"}'::jsonb, hero = 'https://images.pexels.com/photos/14902769/pexels-photo-14902769.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop'
 where slug = 'demo-tailor' and theme = '{}'::jsonb;

update shops set theme = '{"bg":"#faf9f5","btn":"square","card":"flat","dark":false,"font":"tajawal","hero":"image","layout":"grid","muted":"#636b7d","preset":"royal","price":"tag","primary":"#1b2a4e","radius":0,"ratio":"4 / 5","surface":"#ffffff","text":"#131a2b"}'::jsonb, hero = 'https://images.pexels.com/photos/1643383/pexels-photo-1643383.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop'
 where slug = 'demo-apt' and theme = '{}'::jsonb;

update shops set theme = '{"bg":"#0b0b0b","btn":"square","card":"flat","dark":true,"font":"cairo","hero":"image","layout":"grid","muted":"#9d9d97","preset":"carbon","price":"tag","primary":"#a3e635","radius":0,"ratio":"1 / 1","surface":"#151514","text":"#f7f7f2"}'::jsonb, hero = 'https://images.pexels.com/photos/170811/pexels-photo-170811.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop'
 where slug = 'demo-car' and theme = '{}'::jsonb;

commit;

select slug, (theme <> '{}'::jsonb) as has_theme, (hero is not null) as has_hero, is_demo
  from shops where slug in ('demo-shop','demo-studio','demo-laundry','demo-tailor','demo-apt','demo-car') order by slug;
