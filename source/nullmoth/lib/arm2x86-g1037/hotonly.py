#!/usr/bin/env python3
''
import hashlib
import json
import os
import pickle
import re
import shutil
import sys
import time

BSIG_VERSION = 1
_SSA = re.compile(r'%[-\w.$]+')


def _norm(s):
    return _SSA.sub('%', s)


def _h(parts):
    return hashlib.blake2b('\x1f'.join(parts).encode(), digest_size=10).hexdigest()


def _operand(s, at):
    ''
    j = s.find(',', at)
    return (s[at:j] if j >= 0 else s[at:]).strip()


def project(text, want=()):
    ''
    decl, fns, ev_out = [], {}, {}
    tls = set()
    name = None
    for line in text.split('\n'):
        if not line:
            continue
        c = line[0]
        if c == ' ' or c == '\t':
            if name is None:
                continue
            lines.append(line)
            s = line.lstrip()
            if s.startswith('store '):
                k = s.rfind(', ptr ')
                if k < 0:
                    continue
                p = _operand(s, k + 6)
                t = tracked.get(p)
                head = s[6:k]
                sp = head.rfind(' ')
                v = head[sp + 1:] if sp >= 0 else head
                if t is not None:
                    ev.append(f'S {t[0]}+{t[1]} {_norm(head[:sp])} {loaded.get(v, v if not v.startswith("%") else "%")}')
                else:
                    i = tlsload.get(v)
                    if i is not None:
                        ev[i] += f' >{p}'
                    if '@' in p and p[1:] in tls:
                        ev.append(f'G store {p} {_norm(head)}')
                continue
            if ' = load ' in s:
                lhs = s.split(' = ', 1)[0]
                k = s.rfind(', ptr ')
                if k < 0:
                    continue
                p = _operand(s, k + 6)
                t = tracked.get(p)
                if t is not None:
                    tlsload[lhs] = len(ev)
                    ev.append(f'L {t[0]}+{t[1]} {_norm(s[s.index(" = load ") + 8:k])}')
                elif p.startswith('@') and p[1:] in tls:
                    tlsload[lhs] = len(ev)
                    ev.append(f'G load {p} {_norm(s[s.index(" = load ") + 8:k])}')
                else:
                    loaded[lhs] = p
                continue
            if 'threadlocal.address' in s:
                lhs = s.split(' = ', 1)[0]
                g = s[s.rfind('@'):s.rfind(')')]
                tracked[lhs] = (g, 0)
                continue
            if ' getelementptr' in s and s.startswith('%'):
                k = s.find(', ptr ')
                if k < 0:
                    continue
                b = _operand(s, k + 6)
                t = tracked.get(b)
                if t is None:
                    continue
                lhs, rhs = s.split(' = ', 1)
                j = s.find(',', k + 6)
                rest = s[j + 1:].strip() if j >= 0 else ''
                if ' i8, ptr ' in rhs and rest.startswith('i64 ') and isinstance(t[1], int):
                    try:
                        tracked[lhs] = (t[0], t[1] + int(rest[4:]))
                        continue
                    except ValueError:
                        pass
                tracked[lhs] = (t[0], f'{t[1]}|{_norm(rhs[:k - len(lhs) - 3])}|{_norm(rest)}')
                continue
            if 'call ' in s or s.startswith('invoke ') or ' = invoke ' in s:
                kind = ('musttail' if 'musttail call' in s else 'tail' if 'tail call' in s else 'notail' if 'notail call' in s
                        else 'invoke' if 'invoke ' in s else 'call')
                ci = s.find('invoke ' if kind == 'invoke' else 'call ')
                po = s.find('(', ci)

                m = re.search(r' ([@%][-\w.$]+)\(', s[ci:])
                if not m:
                    ev.append(f'C {kind} ? {_norm(s[ci:po])}')
                    continue
                callee = m.group(1)
                if callee.startswith('@llvm.') and 'threadlocal' not in callee:
                    continue
                ret = s[ci + len(kind if kind in ('invoke', 'call') else 'call') + 1:ci + m.start()].strip()
                cname = callee if callee.startswith('@') else '*'
                args = s[ci + m.end():]
                tl = [f'{tracked[a][0]}+{tracked[a][1]}' for a in re.findall(r'ptr (%[-\w.$]+)', args) if a in tracked]
                tl += [a for a in re.findall(r'ptr (@[-\w.$]+)', args) if a[1:] in tls]
                ev.append(f'C {kind} {cname} {_norm(ret)} {" ".join(tl)}')
                continue
            if s.startswith('ret '):
                ev.append('R ' + _norm(s))
                continue
            if s.startswith(('landingpad', 'catch ', 'cleanup', 'filter ', 'resume ')) or ' = landingpad ' in s:
                ev.append('P ' + _norm(s))
                continue
            if tracked and 'ptr %' in s:
                for a in re.findall(r'ptr (%[-\w.$]+)', s):
                    if a in tracked:
                        op = s.split(' = ', 1)[-1].split(' ', 1)[0]
                        ev.append(f'U {op} {tracked[a][0]}+{tracked[a][1]}')
            if '@' in s and tls:
                for a in re.findall(r'ptr (@[-\w.$]+)', s):
                    if a[1:] in tls:
                        op = s.split(' = ', 1)[-1].split(' ', 1)[0]
                        ev.append(f'G {op} {a}')
            continue
        if c == '}':
            if name is not None:
                body = hashlib.blake2b('\n'.join(lines).encode(), digest_size=10).hexdigest()
                bnd = _h([sig] + ev + ([body] if odr else []))
                fns[name] = [bnd, body]
                if name in want:
                    ev_out[name] = [sig] + ev
                name = None
            continue
        if line.startswith('define '):
            at = line.find('@')
            po = line.find('(', at)
            name = line[at + 1:po]
            pre = line[:at]
            odr = ('internal' not in pre and 'private' not in pre and
                   ('linkonce' in pre or 'weak' in pre or 'available_externally' in pre or not name.startswith('fn_')))
            sig = _norm(line.rstrip(' {'))
            ev, lines, tracked, loaded, tlsload = [], [], {}, {}, {}
            continue
        if line.startswith(('declare ', 'module asm', 'target ', 'source_filename')):
            decl.append(line)
            continue
        if c == '@':
            rhs = line.split(' = ', 1)[1] if ' = ' in line else ''
            if 'thread_local' in rhs:
                tls.add(line[1:line.index(' ')])
            if not rhs.startswith(('internal ', 'private ')):
                decl.append(line)
            continue
        if c == '%' and ' = type ' in line:
            decl.append(line)
    return {'v': BSIG_VERSION, 'decl': _h(sorted(decl)), 'fns': fns, 'ev': ev_out}



def bsig_path(sd, k):
    return os.path.join(sd, f'shard{k:04d}.bsig')


def read_bsig(p):
    try:
        with open(p) as f:
            d = json.load(f)
        return d if d.get('v') == BSIG_VERSION else None
    except (OSError, ValueError):
        return None


def write_bsig(sd, k, text, key, proj=None):
    ''
    p = bsig_path(sd, k)
    old = read_bsig(p)
    if old and old.get('key') == key:
        return old
    d = proj or project(text)
    d = {'v': BSIG_VERSION, 'key': key, 'decl': d['decl'], 'fns': d['fns']}
    with open(p + '.tmp', 'w') as f:
        json.dump(d, f, separators=(',', ':'))
    os.replace(p + '.tmp', p)
    return d


def _link(src, dst):
    ''
    if os.path.lexists(dst):
        os.remove(dst)
    try:
        os.link(src, dst)
    except OSError:
        shutil.copy2(src, dst)


def _read(p):
    try:
        with open(p) as f:
            return f.read().strip()
    except OSError:
        return None


def compare(old, new):
    ''
    why = []
    if old['decl'] != new['decl']:
        why.append(('<shard>', 'external declarations / thread-local globals / linkonce helpers changed'))
    of, nf = old['fns'], new['fns']
    for f in sorted(set(of) - set(nf)):
        why.append((f, 'defined in the base object, not by the new lift'))
    for f in sorted(set(nf) - set(of)):
        why.append((f, 'defined by the new lift, not in the base object'))
    for f in sorted(set(of) & set(nf)):
        if of[f][0] != nf[f][0]:
            why.append((f, 'boundary changed (signature, calls, CPU-state slots or landing pads)'))
    return why


def cold_shard(arg):
    ''
    job, base_sd = arg
    import xlat2
    k, sd = job[0], job[6]
    nf = len(job[1])
    text, key, _ = xlat2.shard_ir(job)
    bo = os.path.join(base_sd, f'shard{k:04d}.o')
    o = os.path.join(sd, f'shard{k:04d}.o')
    if not os.path.exists(bo):
        return ('nobase', k, o, nf, [('<shard>', f'no base object {bo}')], 0)
    bkey = _read(os.path.join(base_sd, f'shard{k:04d}.sha'))
    old = read_bsig(bsig_path(base_sd, k))
    if bkey == key:
        _link(bo, o)
        with open(o[:-2] + '.sha.tmp', 'w') as f:
            f.write(key)
        os.replace(o[:-2] + '.sha.tmp', o[:-2] + '.sha')
        if old and old.get('key') == key:
            _link(bsig_path(base_sd, k), bsig_path(sd, k))
        else:
            write_bsig(sd, k, text, key)
        return ('same', k, o, nf, [], 0)
    if not old:
        return ('nobase', k, o, nf, [('<shard>', f'base has no boundary signature {bsig_path(base_sd, k)} '
                                                  f'(run: python3 hotonly.py backfill <base out> <base src>)')], 0)
    new = project(text)
    why = compare(old, new)
    if why:
        return ('refuse', k, o, nf, why, len(why))
    stale = sum(1 for f, v in new['fns'].items() if old['fns'][f][1] != v[1])
    _link(bo, o)


    with open(o[:-2] + '.sha.tmp', 'w') as f:
        f.write(f'hotonly-stale {bkey}\n')
    os.replace(o[:-2] + '.sha.tmp', o[:-2] + '.sha')
    _link(bsig_path(base_sd, k), bsig_path(sd, k))
    return ('compat', k, o, nf, [], stale)


def check_layout(base_out, shard_jobs, n_hot):
    ''
    with open(os.path.join(base_out, 'jobs.pkl'), 'rb') as f:
        bj = pickle.load(f)

    rel = lambda p, root: os.path.relpath(p, root)
    new_root = os.path.dirname(shard_jobs[0][6])
    bad = []
    if len(bj) != len(shard_jobs):
        bad.append(f'base has {len(bj)} shards, this build {len(shard_jobs)}')
    for j in shard_jobs[n_hot:]:
        k = j[0]
        if k >= len(bj) or [rel(p, base_out) for p in bj[k][1]] != [rel(p, new_root) for p in j[1]]:
            bad.append(f'shard {k}: function set differs from the base')
            if len(bad) > 5:
                break
    return bad


def run_shards(ex, shard_jobs, n_hot, base_out, lift_shard):
    ''
    t0 = time.time()
    base_sd = os.path.join(base_out, 'shards')
    mode = os.environ.get('ARM2X86_HOTONLY_BOUNDARY', 'refuse')
    if mode not in ('refuse', 'rebuild'):
        raise SystemExit(f'ARM2X86_HOTONLY_BOUNDARY={mode}: want refuse or rebuild')
    bad = check_layout(base_out, shard_jobs, n_hot)
    if bad:
        raise SystemExit('hot-only REFUSED: the shard layout is not the base build\'s (hot list or function discovery '
                         'changed) — ' + '; '.join(bad[:6]))
    objs = [None] * len(shard_jobs)
    hot = [ex.submit(lift_shard, j) for j in shard_jobs[:n_hot]]
    cold = [ex.submit(cold_shard, (j, base_sd)) for j in shard_jobs[n_hot:]]
    res = [f.result() for f in cold]
    refused = [r for r in res if r[0] in ('refuse', 'nobase')]
    recompile = os.environ.get('ARM2X86_HOTONLY_RECOMPILE', '')
    redo = []
    if refused:
        nfn = sum(r[5] for r in refused)
        print(f'hot-only: BOUNDARY CHANGED in {len(refused)} cold shards ({nfn} functions):', flush=True)
        for r in refused[:12]:
            for f, why in r[4][:3]:
                print(f'  shard {r[1]}: {f}: {why}', flush=True)
        if mode == 'refuse':
            for f in hot:
                f.cancel()
            raise SystemExit('hot-only REFUSED: the new translator changes the cold<->hot boundary; the base objects cannot '
                             'be linked with it. Full build, or ARM2X86_HOTONLY_BOUNDARY=rebuild to recompile exactly these '
                             'shards. Explain one: python3 hotonly.py explain <base out> <base src> <this out> <fn_X>')
        redo += [r[1] for r in refused]
    stale_sh = [r for r in res if r[0] == 'compat' and r[5]]
    if recompile == 'stale':
        redo += [r[1] for r in stale_sh]
    for r in res:
        if r[1] not in redo:
            objs[r[1]] = r[2]
    rb = [ex.submit(lift_shard, shard_jobs[k]) for k in sorted(set(redo))]
    for f in hot + rb:
        k, o, nf, dt, sz = f.result()
        objs[k] = o
    n = {s: sum(1 for r in res if r[0] == s) for s in ('same', 'compat')}
    print(f'hot-only: {n_hot} hot shards compiled, {n["same"]} cold shards identical, {n["compat"]} cold shards '
          f'boundary-compatible and linked from {base_out}, {len(set(redo))} recompiled '
          f'({time.time() - t0:.0f} s)', flush=True)
    st = sum(r[5] for r in stale_sh if r[1] not in redo)
    if st:
        print(f'hot-only: {st} cold functions in {len([r for r in stale_sh if r[1] not in redo])} linked shards keep the '
              f'BASE body (their lift changed inside, not at the boundary) — ARM2X86_HOTONLY_RECOMPILE=stale to rebuild them',
              flush=True)
    with open(os.path.join(os.path.dirname(shard_jobs[0][6]), 'HOTONLY'), 'w') as f:
        f.write(f'base {base_out}\nhot {n_hot}\nsame {n["same"]}\ncompat {n["compat"]}\nrecompiled {sorted(set(redo))}\n'
                f'stale_functions {st}\n')
    return objs



class _Captured(Exception):
    pass


def _backfill_one(arg):
    job, src, force = arg
    sys.path.insert(0, src)
    import xlat2
    k, sd = job[0], job[6]
    if not force and read_bsig(bsig_path(sd, k)):
        return k, 'present'
    sha = _read(os.path.join(sd, f'shard{k:04d}.sha'))
    if not os.path.exists(os.path.join(sd, f'shard{k:04d}.o')) or not sha or sha.startswith('hotonly'):
        return k, 'no object/hash'
    got = {}
    real = xlat2.assemble

    def grab(*a, **kw):
        got['r'] = real(*a, **kw)
        raise _Captured()
    xlat2.assemble = grab
    try:
        xlat2.lift_shard(job)
    except _Captured:
        pass
    finally:
        xlat2.assemble = real
    if 'r' not in got:
        return k, 'lift did not reach assemble'
    text = '\n'.join(got['r'][0])
    key = hashlib.sha256((xlat2.COMPILE_SIG.format(cpu=job[7]) + text).encode()).hexdigest()
    if key != sha:
        return k, 'IR does not reproduce the object (.sha differs) — not usable as a base'
    write_bsig(sd, k, text, key)
    return k, 'written'


def backfill(out, src, workers=6, force=False):
    from concurrent.futures import ProcessPoolExecutor
    with open(os.path.join(out, 'jobs.pkl'), 'rb') as f:
        jobs = pickle.load(f)
    sd = os.path.join(out, 'shards')
    jobs = [tuple(j[:6]) + (sd,) + tuple(j[7:]) for j in jobs]
    t0 = time.time()
    cnt = {}
    bad = []
    with ProcessPoolExecutor(workers) as ex:
        for k, st in ex.map(_backfill_one, [(j, os.path.abspath(src), force) for j in jobs]):
            cnt[st] = cnt.get(st, 0) + 1
            if st not in ('present', 'written'):
                bad.append((k, st))
    print(f'backfill {out}: {cnt} in {time.time() - t0:.0f} s', flush=True)
    for k, st in bad[:10]:
        print(f'  shard {k}: {st}')
    return 0 if not bad else 1


def explain(out, src, new_out, fn):
    ''
    a = fn[3:] if fn.startswith('fn_') else fn

    def find(d):
        with open(os.path.join(d, 'jobs.pkl'), 'rb') as f:
            jobs = pickle.load(f)
        j = next((j for j in jobs if any(os.path.basename(p)[:-4] == a for p in j[1])), None)
        if j is None:
            raise SystemExit(f'{fn}: in no shard of {d}')
        return tuple(j[:6]) + ('/nonexistent',) + tuple(j[7:])
    import subprocess
    code = ('import sys, pickle, hotonly; sys.path.insert(0, sys.argv[1]); import xlat2; '
            'job = pickle.loads(bytes.fromhex(sys.stdin.read())); got = {}; real = xlat2.assemble\n'
            'def grab(*a, **k):\n got["r"] = real(*a, **k); raise hotonly._Captured()\n'
            'xlat2.assemble = grab\ntry: xlat2.lift_shard(job)\nexcept hotonly._Captured: pass\n'
            'print("\\n".join(hotonly.project("\\n".join(got["r"][0]), {sys.argv[2]})["ev"].get(sys.argv[2], ["<absent>"])))')
    here = os.path.dirname(os.path.abspath(__file__))
    old = subprocess.run([sys.executable, '-c', code, os.path.abspath(src), fn], input=pickle.dumps(find(out)).hex(),
                         capture_output=True, text=True, cwd=here, env=dict(os.environ, PYTHONPATH=here)).stdout.split('\n')
    new = subprocess.run([sys.executable, '-c', code, here, fn], input=pickle.dumps(find(new_out)).hex(), capture_output=True,
                         text=True, cwd=here, env=dict(os.environ, PYTHONPATH=here)).stdout.split('\n')
    for i, (x, y) in enumerate(zip(old, new)):
        if x != y:
            print(f'{fn}: first difference at boundary event {i}\n  base: {x}\n  new:  {y}')
            return 1
    print(f'{fn}: boundary identical ({len(old)} events)' if len(old) == len(new) else
          f'{fn}: one boundary is a prefix of the other ({len(old)} vs {len(new)} events)')
    return 0 if old == new else 1



_T = '''@__arm_xr = external thread_local global [96 x i64], align 16
@__arm_excl_addr = external thread_local global i64
@__a2x_ic.1 = internal global i64 0, align 8
declare ptr @__arm2x86_lookup(i64)
define { i64, <2 x i64> } @fn_1000(i64 %a0, i64 %a1) {
entry:
  %tlvxr = call ptr @llvm.threadlocal.address.p0(ptr @__arm_xr)
  %x8 = alloca i64
  %x1 = alloca i64
  %xrbin = getelementptr inbounds i8, ptr %tlvxr, i64 0
  %xrin_x8p = getelementptr inbounds i8, ptr %xrbin, i64 64
  %xrin_x8 = load i64, ptr %xrin_x8p
  store i64 %xrin_x8, ptr %x8
  %t1 = add i64 %a0, 1
  %t2 = load i64, ptr %x1
  %xro_x1p = getelementptr inbounds i8, ptr %tlvxr, i64 8
  store i64 %t2, ptr %xro_x1p
  %r = call { i64, <2 x i64> } @fn_2000(i64 %t1, i64 %a1)
  store i64 0, ptr @__arm_excl_addr
  ret { i64, <2 x i64> } %r
}
'''


def selftest():
    fails = []

    def arm(name, ok):
        print(f'  {"ok  " if ok else "FAIL"} {name}')
        if not ok:
            fails.append(name)
    base = project(_T, {'fn_1000'})
    b = base['fns']['fn_1000'][0]
    ev = base['ev']['fn_1000']
    arm('the x8 entry load is seen at its slot offset and lands in %x8', any(e.startswith('L @__arm_xr+64') and '>%x8' in e for e in ev))
    arm('the x1 exit store is seen at slot +8 with its register provenance', any(e.startswith('S @__arm_xr+8') and e.endswith('%x1') for e in ev))
    arm('a direct exclusive-monitor store is a boundary event', any(e.startswith('G store @__arm_excl_addr') for e in ev))
    renamed = _T.replace('%t1', '%q9').replace('%t2', '%zz').replace('%r ', '%res ').replace('%r\n', '%res\n')
    arm('SSA renaming alone does not move the boundary', project(renamed)['fns']['fn_1000'][0] == b)
    body = _T.replace('add i64 %a0, 1', 'add nuw i64 %a0, 1')
    pb = project(body)['fns']['fn_1000']
    arm('a body-only change keeps the boundary and changes the body hash', pb[0] == b and pb[1] != base['fns']['fn_1000'][1])
    arm('moving a slot offset (x8 at +72) MOVES the boundary', project(_T.replace('i64 64', 'i64 72'))['fns']['fn_1000'][0] != b)
    arm('dropping the x1 publish MOVES the boundary',
        project(_T.replace('  store i64 %t2, ptr %xro_x1p\n', ''))['fns']['fn_1000'][0] != b)
    arm('publishing a different register into the slot MOVES the boundary',
        project(_T.replace('load i64, ptr %x1', 'load i64, ptr %x8'))['fns']['fn_1000'][0] != b)
    arm('a tail call where there was a call MOVES the boundary',
        project(_T.replace('= call { i64', '= musttail call { i64'))['fns']['fn_1000'][0] != b)
    arm('calling a different function MOVES the boundary', project(_T.replace('@fn_2000(', '@fn_2004('))['fns']['fn_1000'][0] != b)
    arm('a changed signature MOVES the boundary',
        project(_T.replace('(i64 %a0, i64 %a1) {', '(i64 %a0, i64 %a1, i64 %a2) {'))['fns']['fn_1000'][0] != b)
    arm('a changed external declaration changes the shard surface',
        project(_T.replace('declare ptr @__arm2x86_lookup(i64)', 'declare ptr @__arm2x86_lookup(i64, ptr)'))['decl'] != base['decl'])
    arm('a resized thread-local global changes the shard surface',
        project(_T.replace('[96 x i64]', '[128 x i64]'))['decl'] != base['decl'])
    arm('an internal inline-cache global is not surface', project(_T.replace('internal global i64 0', 'internal global i64 1'))['decl'] == base['decl'])
    odr = _T + 'define linkonce_odr i64 @__arm2x86_call_arm(i64 %t) {\n  %y = add i64 %t, 1\n  ret i64 %y\n}\n'
    arm('a linkonce_odr helper body change is a boundary change (the linker may keep the OLD copy)',
        project(odr)['fns']['__arm2x86_call_arm'][0] != project(odr.replace('%t, 1', '%t, 2'))['fns']['__arm2x86_call_arm'][0])
    old = {'decl': base['decl'], 'fns': base['fns']}
    arm('compare names the function whose boundary moved',
        compare(old, project(_T.replace('i64 64', 'i64 72'))) == [('fn_1000', 'boundary changed (signature, calls, CPU-state slots or landing pads)')])
    arm('compare is empty for a body-only change', compare(old, project(body)) == [])
    print(f'hotonly selftest: {len(fails)} failed')
    return 1 if fails else 0


if __name__ == '__main__':
    a = sys.argv[1:]
    if a[:1] == ['--selftest']:
        sys.exit(selftest())
    if a[:1] == ['backfill'] and len(a) >= 3:
        sys.exit(backfill(a[1], a[2], int(a[3]) if len(a) > 3 else 6, '--force' in a))
    if a[:1] == ['explain'] and len(a) == 5:
        sys.exit(explain(a[1], a[2], a[3], a[4]))
    if a[:1] == ['project'] and len(a) == 2:
        t0 = time.time()
        d = project(open(a[1]).read())
        print(f'{len(d["fns"])} functions, decl {d["decl"]}, {time.time() - t0:.1f} s')
        sys.exit(0)
    print(__doc__)
    sys.exit(2)
