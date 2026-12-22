#!/usr/bin/env python3
"""Nightly end-to-end check: build a throwaway shop, walk it as a customer, delete it.

Why a shop of its own: the walk needs a shop that is open, has a product with variants and
has photos, at whatever hour the run happens. Pointing it at a real shop means either waiting
for that shop's hours or changing them, and a guard must never leave the thing it guards in a
different state than it found it — an interrupted run would leave a real shop open or closed
for real customers. So this makes its own shop, runs scripts/smoke.mjs against it, and deletes
every row it created, reading the counts back.

Run: python3 scripts/smoke-nightly.py
Exit 0 = the walk passed and the shop is gone. Exit 1 = the walk failed (smoke's own output says
where), 2 = cleanup could not be proved.

The database password is read from READY_SITES_DB_PASSWORD or from the operator's vault file;
this script is an operator tool like the ones under db/, not something the push build runs.
"""
import json
import os
import secrets
import subprocess
import sys
import uuid
from pathlib import Path

import psycopg2

HOST = 'aws-1-eu-west-1.pooler.supabase.com'
DB = 'postgres'
USER = 'postgres.qsowtwpnpgbvfhdpeeox'
VAULT = Path('/home/sandbox/.vault/ready-sites-supabase-db-94bf81/password')
IMG = 'https://images.pexels.com/photos/2013798/pexels-photo-2013798.jpeg?auto=compress&cs=tinysrgb&w=700&h=700&fit=crop'


def password():
    if os.environ.get('READY_SITES_DB_PASSWORD'):
        return os.environ['READY_SITES_DB_PASSWORD'].strip()
    if VAULT.exists():
        return VAULT.read_text().strip()
    sys.exit('no database password: set READY_SITES_DB_PASSWORD')


def main():
    tag = secrets.token_hex(3)
    slug = 'smoke-nightly-' + tag
    handle = slug
    owner = str(uuid.uuid4())
    hours = json.dumps([{'d': d, 'o': '00:00', 'c': '23:59', 'x': False} for d in range(7)])
    conn = psycopg2.connect(host=HOST, dbname=DB, user=USER, password=password(), sslmode='require')
    conn.autocommit = True
    code = 1
    try:
        with conn.cursor() as q:
            q.execute(
                "insert into auth.users(id,aud,role,email,created_at,updated_at) "
                "values(%s,'authenticated','authenticated',%s,now(),now())",
                (owner, f'rsqa-nightly-{tag}@euploading.com'))
            # copy the template shop row and override only what this run needs, so the
            # throwaway shop renders exactly like a working one (theme, structure, menu order)
            q.execute("select column_name from information_schema.columns where table_schema='public' and table_name='shops' order by ordinal_position")
            cols = [r[0] for r in q.fetchall()]
            booking = json.dumps({'open': '00:00', 'close': '23:59', 'step': 30, 'capacity': 5, 'staff': []})
            overrides = {
                'slug': ('%s', slug),
                'handle': ('%s', handle),
                'owner_key': ('md5(random()::text)', None),
                'owner_user': ('%s', owner),
                'name': ("'Smoke Nightly'", None),
                'name_en': ("'Smoke Nightly'", None),
                'is_demo': ('false', None),
                'closed': ('false', None),
                'booking': ('%s::jsonb', booking),
                'hours': ("'١٢ ص - ١٢ ص'", None),
                'hours_struct': ('%s::jsonb', hours),
                'menu_confirmed_at': ('now()', None),
                'delivery_fee': ('15', None),
                'orders_token': ('md5(random()::text)', None),
                # a placeholder phone blocks online ordering on purpose (the onboarding checklist),
                # so the throwaway shop needs a number that passes that check
                'phone': ("'01099123456'", None),
                'whatsapp': ("'201099123456'", None),
                'created_at': ('now()', None),
                'updated_at': ('now()', None),
            }
            exprs, params = [], []
            for col in cols:
                if col in overrides:
                    expr, val = overrides[col]
                    exprs.append(expr)
                    if val is not None:
                        params.append(val)
                else:
                    exprs.append('"' + col + '"')
            q.execute('insert into shops (%s) select %s from shops where slug=%s' % (
                ','.join('"' + c + '"' for c in cols), ','.join(exprs), "'caf-f5ed2'"), params)
            if q.rowcount != 1:
                raise SystemExit('could not build the throwaway shop: the template row caf-f5ed2 is missing (inserted %d rows)' % q.rowcount)
            # set the contact fields outright: a template copy carries the template's placeholder
            # phone, and the shop page blanks a placeholder number and closes online ordering on it
            q.execute("update shops set phone='01099123456', whatsapp='201099123456', name='Smoke Nightly', name_en='Smoke Nightly' where slug=%s", (slug,))
            q.execute(
                """insert into products(slug,name,name_en,price,image,category,active,variants)
                   values(%s,'كابتشينو','Cappuccino',40,%s,'مشروبات',true,%s::jsonb)""",
                (slug, IMG, json.dumps([
                    {'name': 'وسط', 'name_en': 'Medium', 'price': 65, 'sold': False},
                    {'name': 'كبير', 'name_en': 'Large', 'price': 80, 'sold': True}])))
        print('throwaway shop: ' + handle, flush=True)
        run = subprocess.run(['node', 'scripts/smoke.mjs', '--shop', handle])
        code = run.returncode
    finally:
        with conn.cursor() as q:
            q.execute("select count(*) from orders where slug=%s", (slug,))
            orders = q.fetchone()[0]
            q.execute("delete from orders where slug=%s", (slug,))
            q.execute("delete from products where slug=%s", (slug,))
            q.execute("delete from shops where slug=%s", (slug,))
            q.execute("delete from auth.users where id=%s", (owner,))
            left = {}
            q.execute("select (select count(*) from shops where slug=%s),(select count(*) from products where slug=%s),(select count(*) from orders where slug=%s),(select count(*) from auth.users where id=%s)", (slug, slug, slug, owner))
            shops, prods, ords, users = q.fetchone()
            left = {'shops': shops, 'products': prods, 'orders': ords, 'users': users}
        print('cleaned up: ' + json.dumps(left) + ' (orders deleted: %d)' % orders, flush=True)
        conn.close()
        if any(left.values()):
            print('CLEANUP NOT PROVED: ' + json.dumps(left))
            return 2
    return code


if __name__ == '__main__':
    sys.exit(main())
