#!/usr/bin/env python3
"""Parse the F-11P proposed file with libpg_query through pglast: the outer statements, then
each CREATE FUNCTION statement with the PL/pgSQL parser so the bodies are actually parsed.
No server, no database, nothing executed — parsing only."""
import re, sys
try:
    import pglast
    from pglast import parse_sql
    from pglast.parser import parse_plpgsql_json
except ImportError:
    print('pglast is not installed in this environment; no parse was performed')
    sys.exit(3)

PATH = '/home/sandbox/rs/db/proposed/f11p-owner-hours.sql'
sql = open(PATH, encoding='utf-8').read()

print('parser: pglast %s (python package wrapping libpg_query)' % pglast.__version__)

def statements(text):
    """Split into CREATE FUNCTION statements, keeping each one whole (header + body + ;)."""
    out = []
    parts = re.split(r'(?i)(?=create or replace function\s+public\.)', text)
    for chunk in parts:
        m = re.match(r'(?i)create or replace function\s+public\.([a-z_]+)', chunk)
        if not m:
            continue
        # keep everything up to the closing $function$; (inclusive)
        end = chunk.find('$function$')
        if end < 0:
            out.append((m.group(1), chunk)); continue
        end2 = chunk.find('$function$', end + len('$function$'))
        stop = (end2 + len('$function$')) if end2 >= 0 else len(chunk)
        tail = chunk[stop:stop+40]
        semi = tail.find(';')
        out.append((m.group(1), chunk[:stop + (semi + 1 if semi >= 0 else 0)]))
    return out

# 1) outer parse of the whole file
try:
    tree = parse_sql(sql)
    print('outer parse: OK — %d top-level statements' % len(tree))
except Exception as e:
    print('outer parse: FAILED — %s' % str(e).split('\n')[0])
    sys.exit(1)

# 2) each function statement through the PL/pgSQL parser
stmts = statements(sql)
print('function statements found: %d' % len(stmts))
failed = 0
for name, stmt in stmts:
    try:
        parse_plpgsql_json(stmt)
        print('  body %-32s OK' % name)
    except Exception as e:
        failed += 1
        print('  body %-32s FAILED — %s' % (name, str(e).split('\n')[0]))

# 3) broken-body controls: defects only the body parser can see
def control(label, mutated, fn, expect_word):
    global failed
    outer_ok = True
    try:
        parse_sql(mutated)
    except Exception:
        outer_ok = False
    print('control (%s): outer parse %s' % (label, 'still OK — a body defect is invisible to it' if outer_ok else 'failed too'))
    stmts_c = dict(statements(mutated))
    try:
        parse_plpgsql_json(stmts_c[fn])
        print('control (%s): body parse UNEXPECTEDLY PASSED' % label)
        failed += 1
    except Exception as e:
        first = str(e).split('\n')[0]
        hit = expect_word in first
        print('control (%s): body parse FAILED %s — %s' % (label, 'as expected' if hit else '(message did not name %r)' % expect_word, first))
        if not hit:
            failed += 1

c1 = sql.replace("v_fit := greatest(v_dur_stored, v_dur_cur);", "v_fit := greatest(v_dur_stored v_dur_cur);", 1)
assert c1 != sql
control('missing comma in the fit expression', c1, 'booking_reschedule', 'v_dur_cur')

c2 = sql.replace("      return jsonb_build_object('ok', false, 'error', 'when_required');",
                 "      return jsonb_build_object('ok', false 'error', 'when_required');", 1)
assert c2 != sql
control('missing comma in the studio rejection', c2, 'site_request_create', 'error')

print('\nRESULT: %s' % ('all %d bodies parse' % len(stmts) if failed == 0 else '%d failure(s)' % failed))
sys.exit(1 if failed else 0)
