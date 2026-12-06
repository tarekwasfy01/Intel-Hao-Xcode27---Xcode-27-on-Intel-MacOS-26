#!/usr/bin/env python3
''
import re
import sys

_RANGE = re.compile(r'\{\s*v(\d+)\.\w+\s*-\s*v(\d+)\.\w+\s*\}')
_TOK = re.compile(r'(?<![\w#.])([a-z]+\d+(?:\.\d*[bhsdq])?(?:\[\d+\])?|sp|wsp|xzr|wzr)')


def canon(t):
    ''
    t = t.split('.')[0].split('[')[0]
    m = re.fullmatch(r'([a-z]+)(\d+)', t)
    if t in ('sp', 'wsp'): return 'sp'
    if not m: return None
    p, n = m.group(1), int(m.group(2))
    if p in ('x', 'w') and n <= 30: return f'x{n}'
    if p in ('q', 'd', 's', 'h', 'b', 'v', 'z') and n <= 31: return f'v{n}'
    return None


def regs(text):
    ''
    text = _RANGE.sub(lambda m: '{' + ', '.join(f'v{i}.x' for i in range(int(m.group(1)), int(m.group(2)) + 1)) + '}', text)
    out = []
    for t in _TOK.findall(text):
        c = canon(t)
        if c: out.append((c, '[' in t))
    return out


NODEST = ('cmp', 'cmn', 'tst', 'ccmp', 'ccmn', 'fcmp', 'fcmpe', 'fccmp', 'fccmpe', 'b', 'br', 'blr', 'blraa', 'blrab',
          'blraaz', 'blrabz', 'braa', 'brab', 'braaz', 'brabz', 'ret', 'retaa', 'retab', 'cbz', 'cbnz', 'tbz', 'tbnz',
          'msr', 'sys', 'dc', 'ic', 'tlbi', 'prfm', 'prfum', 'hint', 'bti', 'nop', 'pacibsp', 'autibsp', 'paciasp',
          'autiasp', 'dmb', 'dsb', 'isb', 'brk', 'udf', 'svc', 'yield', 'wfe', 'wfi', 'sev', 'sevl', 'clrex')

RMW = {'movk', 'bfi', 'bfxil', 'bfm', 'bfc', 'ins', 'fmla', 'fmls', 'mla', 'mls', 'sdot', 'udot', 'usdot', 'sudot', 'tbx',
       'bsl', 'bit', 'bif', 'sli', 'sri', 'aese', 'aesd', 'aesmc', 'aesimc', 'sha1c', 'sha1p', 'sha1m', 'sha1su0',
       'sha1su1', 'sha256h', 'sha256h2', 'sha256su0', 'sha256su1', 'sqrdmlah', 'sqrdmlsh', 'fcmla', 'bfmmla', 'smmla',
       'ummla', 'usmmla', 'fmlal', 'fmlal2', 'fmlsl', 'fmlsl2', 'bfdot', 'bfmlalb', 'bfmlalt', 'sadalp', 'uadalp', 'saba',
       'uaba', 'sabal', 'uabal', 'sabal2', 'uabal2', 'smlal', 'smlal2', 'umlal', 'umlal2', 'smlsl', 'smlsl2', 'umlsl',
       'umlsl2', 'sqdmlal', 'sqdmlal2', 'sqdmlsl', 'sqdmlsl2', 'usra', 'ssra', 'ursra', 'srsra', 'cas', 'casa', 'casl',
       'casal', 'casb', 'casab', 'caslb', 'casalb', 'cash', 'casah', 'caslh', 'casalh', 'casp', 'caspa', 'caspl', 'caspal'}
NARROW_HI = ('xtn2', 'sqxtn2', 'uqxtn2', 'sqxtun2', 'fcvtn2', 'fcvtxn2', 'bfcvtn2', 'shrn2', 'rshrn2', 'sqshrn2',
             'uqshrn2', 'sqrshrn2', 'uqrshrn2', 'sqshrun2', 'sqrshrun2', 'addhn2', 'raddhn2', 'subhn2', 'rsubhn2')
ATOMIC_LD = ('ldadd', 'ldclr', 'ldeor', 'ldset', 'ldsmax', 'ldsmin', 'ldumax', 'ldumin', 'swp')
FLAG_RD = {'csel', 'csinc', 'csinv', 'csneg', 'cset', 'csetm', 'cinc', 'cinv', 'cneg', 'adc', 'adcs', 'sbc', 'sbcs',
           'ngc', 'ngcs', 'ccmp', 'ccmn', 'fccmp', 'fccmpe', 'fcsel'}
FLAG_WR = {'cmp', 'cmn', 'tst', 'ccmp', 'ccmn', 'fcmp', 'fcmpe', 'fccmp', 'fccmpe', 'adds', 'subs', 'ands', 'bics', 'negs',
           'ngcs', 'adcs', 'sbcs', 'setf8', 'setf16', 'rmif', 'cfinv', 'axflag', 'xaflag'}
SAVED = {f'x{i}' for i in range(19, 31)} | {f'v{i}' for i in range(8, 16)}
CLOBBER = {f'x{i}' for i in range(19)} | {'x30'} | {f'v{i}' for i in range(32)} | {'nzcv'}







LIVEIN_OK = {f'x{i}' for i in range(9)} | {f'v{i}' for i in range(8)} | {'sp', 'x30'}
AFTER_OK = {'x0', 'x1', 'v0', 'v1', 'v2', 'v3', 'sp', 'x29', 'x30'} | SAVED


def parse_line(line):
    ''
    m = re.match(r'^\s*([0-9a-f]+):\s*(\S+)\s*(.*)$', line.split(';')[0].split('//')[0].rstrip())
    return (int(m.group(1), 16), m.group(2).lower(), m.group(3)) if m else None


def effects(mn, ops, frame=False):
    ''
    rs = regs(ops)
    rd, wr = set(), set()
    if mn.startswith('b.') or mn in FLAG_RD: rd.add('nzcv')
    if mn in FLAG_WR: wr.add('nzcv')
    if mn == 'bl':
        return rd, set(CLOBBER)
    if mn.startswith('blr'):
        return {r for r, _ in rs} | rd, set(CLOBBER)
    if mn in NODEST or mn.startswith('b.'):
        return {r for r, _ in rs} | rd, wr
    if mn.startswith('st'):
        if re.match(r'^stl?xr|^stl?xp', mn) and rs:
            return {r for r, _ in rs[1:]} | rd, {rs[0][0]} | wr
        base = ops.split('[', 1)[1] if '[' in ops else ''
        sp_base = bool(regs(base)) and regs(base)[0][0] in ('sp', 'x29')
        before = ops.split('[', 1)[0]
        r = set()
        for reg, _ in regs(before):
            if sp_base and reg in SAVED and not frame: continue
            r.add(reg)
        r |= {x for x, _ in regs(base)}
        return r | rd, wr
    if mn.startswith(ATOMIC_LD):



        before, _, mem = ops.partition('[')
        f = [canon(t.strip()) for t in before.split(',')[:2]]
        r = {x for x, _ in regs(mem)} | ({f[0]} if f and f[0] else set())
        return r | rd, ({f[1]} if len(f) > 1 and f[1] else set()) | wr
    if mn.startswith('ld'):
        if '[' in ops and not re.search(r'\}\s*\[', ops):
            before, mem = ops.split('[', 1)
            w = {x for x, _ in regs(before)}
            r = {x for x, _ in regs(mem)}
            if '!' in ops or re.search(r'\],\s*#', ops): w |= {x for x, _ in regs(mem)[:1]}
            return r | rd, w | wr
        if re.search(r'\}\s*\[', ops):
            return {x for x, _ in rs} | rd, {x for x, _ in rs} | wr
        return rd, {rs[0][0]} | wr if rs else wr
    if not rs:
        return rd, wr



    if canon(ops.split(',', 1)[0].strip()) is None and re.match(r'\s*[wx]zr\b', ops):
        return {x for x, _ in rs} | rd, wr
    dst, lane = rs[0]
    src = {x for x, _ in rs[1:]}
    if mn in RMW or mn in NARROW_HI or lane:
        src.add(dst)
    if mn in ('casp', 'caspa', 'caspl', 'caspal'):
        src |= {x for x, _ in rs}
    return src | rd, {dst} | wr


ARGS = {f'x{i}' for i in range(9)} | {f'v{i}' for i in range(8)}


def _target(ops):
    h = re.findall(r'0x[0-9a-f]+', ops)
    return int(h[-1], 16) if h else None


_SPIMM = re.compile(r'^sp,\s*sp,\s*#(-?(?:0x[0-9a-fA-F]+|\d+))\s*$')
_SPPRE = re.compile(r'\[sp,\s*#(-?(?:0x[0-9a-fA-F]+|\d+))\]!')
_SPPOST = re.compile(r'\[sp\],\s*#(-?(?:0x[0-9a-fA-F]+|\d+))')


def _sp_unbalanced(ins):
    ''
    d = 0
    reg_adj = []
    for k_, (pc, mn, ops) in enumerate(ins):
        if mn == 'bl' or mn.startswith('blr'): return False





        if mn == 'b' and k_ == len(ins) - 1: return d != 0 or bool(reg_adj)


        if mn in ('tbz', 'tbnz') and k_ + 2 < len(ins) and ins[k_ + 1][1] == 'brk' and _target(ops.split('<')[0]) == ins[k_ + 2][0]: continue
        if mn == 'brk': continue
        if mn in ('b', 'cbz', 'cbnz', 'tbz', 'tbnz') or mn.startswith(('b.', 'br')): return False
        if ops.split(',')[0].strip() == 'sp':
            m = _SPIMM.match(ops.strip()) if mn in ('add', 'sub') else None
            if not m:
                parts = [x.strip() for x in ops.split(',')]
                src = parts[1] if len(parts) > 1 else ''
                if mn == 'mov' and re.fullmatch(r'x(?:[0-9]|1[0-9]|2[0-8])', src):
                    reg_adj.append(('mov', src)); continue
                if mn in ('add', 'sub') and len(parts) == 3 and parts[1] == 'sp' and re.fullmatch(r'x(?:[0-9]|1[0-9]|2[0-8])', parts[2]):

                    if mn == 'add' and ('sub', parts[2]) in reg_adj: reg_adj.remove(('sub', parts[2]))
                    elif mn == 'sub': reg_adj.append(('sub', parts[2]))
                    else: reg_adj.append(('add', parts[2]))
                    continue
                if mn in ('add', 'sub') and len(parts) == 3 and re.fullmatch(r'x(?:[0-9]|1[0-9]|2[0-8])', parts[1]):
                    reg_adj.append(('mov', parts[1])); continue
                return False
            d += -int(m.group(1), 0) if mn == 'sub' else int(m.group(1), 0)
            continue
        m = _SPPRE.search(ops) or _SPPOST.search(ops)
        if m: d += int(m.group(1), 0)
        if mn.startswith('ret') and (d != 0 or reg_adj): return True
    return False


def _leaf_helper_effect(lines):
    ''
    ins = [p_ for p_ in (parse_line(l) for l in lines) if p_]
    if not ins or len(ins) > 8 or ins[-1][1] not in ('ret', 'retaa', 'retab'):
        return None
    u, d = set(), set()
    for _, mn, ops in ins[:-1]:
        if mn not in ('mov', 'movz', 'movk', 'ldr', 'ldur', 'str', 'stur', 'ldp', 'stp'):
            return None
        r, w = effects(mn, ops)
        u |= (r - d); d |= w
    return (u, d) if d else None


def measure(lines, helpers=None, jt=None, nr=None):
    ''
    ins = [p for p in (parse_line(l) for l in lines) if p]
    if not ins: return ins, set(), set(), False

    idx = {pc: i for i, (pc, _, _) in enumerate(ins)}
    lead = {0}
    for i, (pc, mn, ops) in enumerate(ins):
        if mn in ('b', 'cbz', 'cbnz', 'tbz', 'tbnz') or mn.startswith(('b.', 'br', 'ret')):
            if i + 1 < len(ins): lead.add(i + 1)
            t = _target(ops) if not mn.startswith(('br', 'ret')) else None
            if t in idx: lead.add(idx[t])
        if jt and mn == 'br' and pc in jt:
            lead |= {idx[t] for t in jt[pc] if t in idx}
        if nr and mn == 'bl' and _target(ops) in nr and i + 1 < len(ins):
            lead.add(i + 1)
    starts = sorted(lead)
    blocks = [(st, (starts[k + 1] if k + 1 < len(starts) else len(ins))) for k, st in enumerate(starts)]
    bof = {st: k for k, (st, _) in enumerate(blocks)}
    use, dfn, succ = [], [], []
    allw, framed = set(), False














    frame = _sp_unbalanced(ins)


    exits = _br_exits(ins, jt) if any(m_ in _BR_IND for _, m_, _ in ins) else set()
    saved = set()
    for pc, mn, ops in ins:
        if frame: break
        if mn.startswith('st') and '[' in ops:
            bm = regs(ops.split('[', 1)[1])
            if bm and bm[0][0] in ('sp', 'x29'):
                saved |= {x for x, _ in regs(ops.split('[', 1)[0])} & SAVED
    for st, en in blocks:
        u, d = set(), set()
        for pc, mn, ops in ins[st:en]:

            he = helpers.get(_target(ops)) if (helpers and mn == 'bl') else None
            r, w = he if he else effects(mn, ops, frame)
            if pc in exits: r = r | UNK | {'x8'}
            u |= (r - d); d |= w; allw |= w
            if 'sp' in w or (mn.startswith('st') and 'x30' in {x for x, _ in regs(ops.split('[', 1)[0])}): framed = True
        use.append(u); dfn.append(d)
        pc, mn, ops = ins[en - 1]
        nx = [bof[en]] if en in bof else []
        if nr and mn == 'bl' and _target(ops) in nr:
            sc = []
        elif mn == 'b':
            t = _target(ops); sc = [bof[idx[t]]] if t in idx and idx[t] in bof else []
        elif mn.startswith('b.') or mn in ('cbz', 'cbnz', 'tbz', 'tbnz'):
            t = _target(ops); sc = nx + ([bof[idx[t]]] if t in idx and idx[t] in bof else [])
        elif mn.startswith('br') and mn != 'brk':
            tg = jt.get(pc) if (jt and mn == 'br') else None
            if tg and all(t in idx and idx[t] in bof for t in tg):
                sc = sorted({bof[idx[t]] for t in tg})
            elif pc in exits:
                sc = []
            else:
                sc = None
        elif mn.startswith('ret'):
            sc = []
        else:
            sc = nx
        succ.append(sc)
    allb = list(range(len(blocks)))
    live_in = [set() for _ in blocks]
    changed = True
    while changed:
        changed = False
        for k in reversed(allb):
            out = set()
            for j in (allb if succ[k] is None else succ[k]): out |= live_in[j]
            li = use[k] | (out - dfn[k])
            if li != live_in[k]: live_in[k] = li; changed = True




    explicit = set()
    for pc, mn, ops in ins:
        if mn == 'bl' or mn.startswith('blr'): continue
        explicit |= effects(mn, ops)[1]





    clobbered = (explicit & SAVED) - saved - {'x30'}
    return ins, live_in[0] | {f'CLOBBER:{r}' for r in clobbered}, allw, framed


def _measure_chunk(arg):
    chunk, helpers, jt, nr = arg
    return [(a, measure(lines, helpers, jt, nr)) for a, lines in chunk]



UNK = {f'x{i}' for i in range(8)} | {f'v{i}' for i in range(8)}
BR_STOP = ('b.', 'cbz', 'cbnz', 'tbz', 'tbnz')


def classify(funcs, internal, aliases=None, report=None, stub_reads=None, jobs=1, jt=None):
    ''
    aliases = aliases or {}
    stub_reads = stub_reads or {}
    why = {}
    P = {}
    items = list(funcs.items())

    helpers = {a: e for a, ls in funcs.items() if (e := _leaf_helper_effect(ls))}
    nr = noreturn_set(funcs)
    if jobs > 1 and len(items) > 20000:
        from concurrent.futures import ProcessPoolExecutor
        step = max(1, len(items) // (jobs * 8))
        chunks = [(items[i:i + step], helpers, jt, nr) for i in range(0, len(items), step)]
        with ProcessPoolExecutor(jobs) as ex:
            for part in ex.map(_measure_chunk, chunks):
                for a, m in part: P[a] = m
    else:
        for a, lines in items: P[a] = measure(lines, helpers, jt, nr)
    out = set()
    for a, (ins, live, allw, framed) in P.items():
        clob = {x for x in live if x.startswith('CLOBBER:')}
        bad = (live - clob) - LIVEIN_OK
        if bad: out.add(a); why[a] = f'reads {sorted(bad)} on entry'
        elif clob: out.add(a); why[a] = f'writes callee-saved {sorted(c[8:] for c in clob)} without saving them'
        elif _sp_unbalanced(ins): out.add(a); why[a] = 'returns with sp not where it entered'
    tgt = lambda ops: (lambda m: aliases.get(int(m.group(1), 16), int(m.group(1), 16)) if m else None)(re.match(r'\s*(0x[0-9a-f]+)', ops))
    passthru = []
    for g, (ins, _, _, _) in P.items():
        own = {pc for pc, _, _ in ins}
        for i, (pc, mn, ops) in enumerate(ins):
            if mn == 'b':
                t = tgt(ops)
                if t in internal and t not in own: passthru.append((g, t))
            if mn != 'bl': continue
            f = tgt(ops)
            if f not in P or f in nr: continue
            _, flive, fw, fframed = P[f]
            unk = (UNK & fw) if not fframed else set()
            after = set()
            for pc2, mn2, ops2 in ins[i + 1:i + 40]:
                r2, w2 = effects(mn2, ops2)
                if mn2 in ('bl', 'b'):
                    t2 = tgt(ops2)
                    if mn2 == 'b' and t2 in own: break
                    c = ({x for x in P[t2][1] if not x.startswith('CLOBBER:')} & ARGS) if t2 in P else (stub_reads[t2] & fw if t2 in stub_reads and not fframed else unk)
                    r2 = r2 | c
                elif mn2.startswith(('blr', 'br')) and mn2 not in ('brk',):






                    r2 = r2 | unk | (({'x8'} & fw) if not fframed else set())
                elif mn2.startswith('ret'):
                    passthru.append((g, f)); break



                bad2 = (r2 - after) - AFTER_OK
                if bad2:
                    if f not in out: out.add(f); why[f] = f'caller 0x{pc2:x} reads {sorted(bad2)} after the call'
                    break
                after |= w2


                if mn2 == 'bl' and tgt(ops2) in P:
                    after -= set(CLOBBER)
                    after |= {x for x in P[tgt(ops2)][2]}
                    continue
                if mn2 in ('bl', 'b') or mn2.startswith(('blr', 'br')) or mn2.startswith(BR_STOP): break


    TERM = ('b', 'br', 'ret', 'retaa', 'retab', 'braa', 'brab', 'braaz', 'brabz', 'udf', 'brk', 'hlt', 'bl')
    for g, (ins, _, _, _) in P.items():
        if not ins: continue
        la, lmn, _ = ins[-1]
        if lmn not in TERM and la + 4 in P:
            if la + 4 not in out: out.add(la + 4); why[la + 4] = f'0x{g:x} runs off its end into it'
            passthru.append((g, la + 4))
    changed = True
    while changed:
        changed = False
        for g, f in passthru:
            if g in out and f not in out and f in P:
                out.add(f); why[f] = f'passes straight through off-contract 0x{g:x}'; changed = True
    if report is not None: report.update(why)
    return out


_X22_RE = __import__('re').compile(r'(?<![\w])[xw]22(?![\w])')


def _has_reachable_return(ls):
    ''
    ins = [p_ for p_ in (parse_line(l) for l in ls) if p_]
    if not ins:
        return False
    idx = {pc: i for i, (pc, _, _) in enumerate(ins)}
    lead = {0}
    for i, (pc, mn, ops) in enumerate(ins):
        if mn in ('b', 'cbz', 'cbnz', 'tbz', 'tbnz') or mn.startswith(('b.', 'br', 'ret')):
            if i + 1 < len(ins):
                lead.add(i + 1)
            t = _target(ops) if not mn.startswith(('br', 'ret')) else None
            if t in idx:
                lead.add(idx[t])
    starts = sorted(lead)
    blocks = [(st, (starts[k + 1] if k + 1 < len(starts) else len(ins))) for k, st in enumerate(starts)]
    bof = {st: k for k, (st, _) in enumerate(blocks)}
    seen, work = {0}, [0]
    while work:
        b = work.pop()
        st, en = blocks[b]
        pc, mn, ops = ins[en - 1]
        if mn in ('ret', 'retaa', 'retab'):
            return True
        nxt = []
        if en in bof and not (mn == 'b' or mn.startswith(('br', 'ret'))):
            nxt.append(bof[en])
        if mn == 'b' or mn.startswith(('b.', 'cb', 'tb')):
            t = _target(ops)
            if t in idx and idx[t] in bof:
                nxt.append(bof[idx[t]])
        if mn.startswith('br'):
            nxt.extend(range(len(blocks)))
        for n in nxt:
            if n not in seen:
                seen.add(n); work.append(n)
    return False


def _x22_value_read(ls, fmap=None, _d=0):
    ''
    for l in ls:
        p_ = parse_line(l)
        if not p_:
            continue
        mn, ops = p_[1], p_[2]
        if mn == 'orr' and ops.replace(' ', '') == 'x29,x29,#0x1000000000000000':
            return True
        if mn == 'bl':




            continue
        if not _X22_RE.search(ops):
            continue
        r_, w_ = effects(mn, ops)
        if 'x22' in w_:
            return False
        if 'x22' not in r_:
            continue
        toks = [t.strip() for t in ops.split(',')]
        if mn in ('stp', 'str', 'stur') and 'x22' in toks[:2] \
           and not _X22_RE.search(','.join(toks[2:] if mn == 'stp' else toks[1:])):
            continue
        return True
    return False


def async_entries(fmap, why):
    ''









    subroutines = {_target(p_[2]) for ls_ in fmap.values() for l_ in ls_
                   if (p_ := parse_line(l_)) and p_[1] == 'bl'}
    out = {a for a, w in why.items() if w.startswith('reads [') and "'x22'" in w.split(']')[0]
           and a not in subroutines
           and _x22_value_read(fmap.get(a, ()), fmap)
           and not _has_reachable_return(fmap.get(a, ()))}
    parse = parse_line








    for a, ls in fmap.items():
        for k, l in enumerate(ls):
            p_ = parse(l)
            if not p_ or p_[1] not in ('orr', 'and'): continue
            o_ = p_[2].replace(' ', '')
            if (p_[1] == 'orr' and k < 3 and o_ == 'x29,x29,#0x1000000000000000') or (p_[1] == 'and' and o_ == 'x29,x29,#0xefffffffffffffff'):
                out.add(a); break
    cand = {}
    for a, ls in fmap.items():
        if a in out or not ls: continue
        last = parse(ls[-1])
        if not last or last[1] != 'b': continue
        t = _target(last[2])
        if t is None or any((p_ := parse(l_)) and (p_[1] in ('bl', 'ret', 'retaa', 'retab') or p_[1].startswith(('blr', 'br', 'b.')) or p_[1] in ('cbz', 'cbnz', 'tbz', 'tbnz'))
                            for l_ in ls[:-1]): continue
        cand[a] = t
    while True:
        new = {a for a, t in cand.items() if a not in out and t in out}
        if not new: break
        out |= new
    return sorted(out)











_JT_LD = {'ldrb': (1, False), 'ldrsb': (1, True), 'ldrh': (2, False), 'ldrsh': (2, True), 'ldrsw': (4, True), 'ldr': (4, False)}














_BR_IND = ('br', 'braa', 'brab', 'braaz', 'brabz')
_JT_STOP = ('b', 'ret', 'retaa', 'retab', 'udf', 'brk', 'hlt') + _BR_IND
_JT_CBR = ('cbz', 'cbnz', 'tbz', 'tbnz')
_JT_MAXCASES = 65536
_JT_CHAIN = 32
_M64 = (1 << 64) - 1


def _rnum(r):
    m = re.fullmatch(r'[wx](\d+)', r.strip())
    return int(m.group(1)) if m else None

def _imm(s):
    s = s.strip().lstrip('#')
    try: return int(s, 0)
    except ValueError: return None

def _jt_reg(tok):
    m = re.fullmatch(r'([wx])(\d+)', tok.strip())
    return (m[1], int(m[2])) if m and int(m[2]) <= 30 else None


def _jt_cfg(ins, edges=None, entries=()):
    ''
    pcs = [pc for pc, _, _ in ins]
    if any(b <= a for a, b in zip(pcs, pcs[1:])): return None
    idx = {pc: i for i, pc in enumerate(pcs)}
    lead = {0}
    for i, (pc, mn, ops) in enumerate(ins):
        if i + 1 < len(ins) and pcs[i + 1] != pc + 4: lead.add(i + 1)
        if mn in _JT_STOP or mn.startswith('b.') or mn in _JT_CBR:
            if i + 1 < len(ins): lead.add(i + 1)
            if mn == 'b' or mn.startswith('b.') or mn in _JT_CBR:
                t = _target(ops)
                if t in idx: lead.add(idx[t])
        if edges and mn in _BR_IND and pc in edges:
            lead |= {idx[t] for t in edges[pc] if t in idx}
    lead |= {idx[e] for e in entries if e in idx}
    starts = sorted(lead)
    ends = [(starts[k + 1] if k + 1 < len(starts) else len(ins)) - 1 for k in range(len(starts))]
    bof = [0] * len(ins)
    for k, st in enumerate(starts):
        for j in range(st, ends[k] + 1): bof[j] = k
    succ = []
    for k in range(len(starts)):
        pc, mn, ops = ins[ends[k]]
        fall = [k + 1] if k + 1 < len(starts) and pcs[starts[k + 1]] == pc + 4 else []
        t = _target(ops) if (mn == 'b' or mn.startswith('b.') or mn in _JT_CBR) else None
        tb = [bof[idx[t]]] if t in idx else []
        if mn == 'b': s = tb
        elif mn.startswith('b.') or mn in _JT_CBR: s = fall + tb
        elif mn in _BR_IND: s = [bof[idx[x]] for x in (edges or {}).get(pc, ()) if x in idx]
        elif mn in _JT_STOP: s = []
        else: s = fall
        succ.append(sorted(set(s)))
    pred = [set() for _ in starts]
    for k, s in enumerate(succ):
        for j in s: pred[j].add(k)
    pred[0].add(-1)
    for e in entries:
        if e in idx: pred[bof[idx[e]]].add(-1)
    return starts, ends, bof, succ, pred, idx


def jump_table_targets(ins, read, leaders=()):
    ''
    ins = sorted(ins, key=lambda t: t[0])
    brs = [j for j, (_, mn, _) in enumerate(ins) if mn in _BR_IND]
    if not brs: return {}
    cfg = _jt_cfg(ins, None, leaders)
    if cfg is None: return {}
    out = {}
    for j in brs:
        try:
            t = _jt_one(ins, j, read, cfg)
        except (ValueError, IndexError, TypeError, OverflowError, OSError):
            t = None
        if t: out[ins[j][0]] = t
    cfg2 = _jt_cfg(ins, out, leaders)
    if cfg2 is None: return {}
    exits = _br_exits(ins, out, cfg2)


    if any(ins[j][0] not in out and ins[j][0] not in exits for j in brs): return {}
    for pc, t in out.items():
        try:
            if _jt_one(ins, cfg2[5][pc], read, cfg2) != t: return {}
        except (ValueError, IndexError, TypeError, OverflowError, OSError):
            return {}
    return out


def _jt_one(ins, i, read, cfg):
    ''
    starts, ends, bof, succ, pred, idx = cfg
    pc_br, mn_br, ops_br = ins[i]
    tr = _jt_reg(ops_br)
    if mn_br != 'br' or tr is None or tr[0] != 'x': return None
    chain = [bof[i]]
    while len(chain) < _JT_CHAIN:
        p = pred[chain[0]]
        if len(p) != 1: break
        (q,) = p
        if q < 0 or q in chain or ins[ends[q]][1] in _BR_IND: break
        chain.insert(0, q)
    ctr = [0]
    R, bounds = {}, {}
    flags = None

    def get(n):
        if n not in R: R[n] = ('S', ('in', n), 'x')
        return R[n]

    def fresh(view):
        ctr[0] += 1
        return ('S', ctr[0], view)

    def key(v, bits):

        if not (isinstance(v, tuple) and v[0] == 'S'): return None
        return (v[1], 'w' if bits == 32 or v[2] == 'w' else 'x')

    def put(n, v, w32):
        if w32:
            if isinstance(v, int): v &= 0xffffffff
            elif v[0] == 'S': v = ('S', v[1], 'w')
            else: v = v[:6] + (v[6] + (('m32', 0),),)
        R[n] = v

    def bound(v, bits, count):
        if not 0 < count <= _JT_MAXCASES: return
        for k_ in {key(v, bits)} | ({(v[1], 'w')} if bits == 64 else set()):
            bounds[k_] = min(bounds.get(k_, count), count)

    for b in chain:
        for j in range(starts[b], ends[b] + 1):
            if j == i: break
            pc, mn, ops = ins[j]
            if mn == 'b' or mn.startswith('b.') or mn in _JT_CBR:

                if mn.startswith('b.') and flags is not None and b != chain[-1]:
                    nxt = chain[chain.index(b) + 1]
                    t = _target(ops)
                    taken = t in idx and bof[idx[t]] == nxt and idx[t] == starts[nxt]
                    falls = nxt == b + 1 and ins[starts[nxt]][0] == pc + 4
                    v, bits, k = flags
                    cc = mn[2:]
                    if taken and not falls: n = {'ls': k + 1, 'lo': k, 'cc': k}.get(cc)
                    elif falls and not taken: n = {'hi': k + 1, 'hs': k, 'cs': k}.get(cc)
                    else: n = None
                    if n is not None: bound(v, bits, n)
                continue
            args = [x.strip() for x in ops.split(',')] if '[' not in ops else None
            if mn in ('adr', 'adrp') and args and len(args) == 2:
                d, t = _jt_reg(args[0]), _target(ops)
                if d and d[0] == 'x' and t is not None and not (mn == 'adrp' and t & 4095):
                    put(d[1], t, False); continue
            elif mn == 'mov' and args and len(args) == 2:
                d, s = _jt_reg(args[0]), args[1]
                if d:
                    if s.startswith('#') and _imm(s) is not None:
                        put(d[1], _imm(s) & _M64, d[0] == 'w'); continue
                    if s in ('xzr', 'wzr'):
                        put(d[1], 0, False); continue
                    sr = _jt_reg(s)
                    if sr and sr[0] == d[0]:
                        put(d[1], get(sr[1]), d[0] == 'w'); continue
            elif mn == 'cmp' and args and len(args) == 2:
                r, k = _jt_reg(args[0]), None
                if r:
                    if args[1].startswith('#'):
                        k = _imm(args[1])
                        if k is not None and not 0 <= k <= 4095: k = None
                    else:
                        sr = _jt_reg(args[1])
                        c = get(sr[1]) if sr and sr[0] == r[0] else None
                        k = c if isinstance(c, int) and 0 <= c < _JT_MAXCASES else None
                v = get(r[1]) if r else None
                flags = (v, 32 if r[0] == 'w' else 64, k) if (k is not None and key(v, 64) is not None) else None
                continue
            elif mn == 'and' and args and len(args) == 3 and args[2].startswith('#'):
                d, m = _jt_reg(args[0]), _imm(args[2])
                if d and m is not None and 0 < m < _JT_MAXCASES and m & (m + 1) == 0:
                    v = fresh('w')
                    bound(v, 64, m + 1); put(d[1], v, False); continue
            elif mn in _JT_LD:
                mm = re.fullmatch(r'([wx]\d+),\s*\[(x\d+),\s*([wx]\d+)(?:,\s*(lsl|uxtw|sxtw)(?:\s*#(\d+))?)?\]', ops.strip())
                if mm:
                    dest, treg, ireg, ext, sc = mm.groups()
                    dw, iw, sc = dest[0], ireg[0], int(sc or 0)
                    size, signed = _JT_LD[mn]
                    if mn == 'ldr': size = 8 if dw == 'x' else 4
                    table, ix = get(_jt_reg(treg)[1]), get(_jt_reg(ireg)[1])
                    if (not (mn in ('ldrb', 'ldrh') and dw != 'w') and not (mn == 'ldrsw' and dw != 'x')
                            and ((iw == 'x' and ext in (None, 'lsl')) or (iw == 'w' and ext in ('uxtw', 'sxtw')))
                            and sc in (0, size.bit_length() - 1) and isinstance(table, int) and key(ix, 64) is not None):
                        put(_jt_reg(dest)[1], ('T', key(ix, 64 if iw == 'x' else 32), table, size, signed, 1 << sc,
                                               (('m32', 0),) if dw == 'w' else ()), False)
                        continue
            elif mn == 'add' and args and len(args) in (3, 4):
                d, a1 = _jt_reg(args[0]), _jt_reg(args[1])
                if d and a1 and d[0] == 'x' and a1[0] == 'x':
                    va = get(a1[1])
                    if args[2].startswith('#'):
                        imm = _imm(args[2])
                        if len(args) == 4: imm = imm << 12 if (imm is not None and re.fullmatch(r'lsl\s*#12', args[3])) else None
                        if imm is not None and 0 <= imm < 1 << 24:
                            if isinstance(va, int): put(d[1], (va + imm) & _M64, False); continue
                            if va[0] == 'T': put(d[1], va[:6] + (va[6] + (('add', imm),),), False); continue
                    else:
                        a2 = _jt_reg(args[2])
                        ext, sh = 'lsl', 0
                        if len(args) == 4:
                            em = re.fullmatch(r'(lsl|uxtw|sxtw)(?:\s*#(\d+))?', args[3])
                            ext, sh = (em[1], int(em[2] or 0)) if em else (None, 0)
                        if a2 and ((ext == 'lsl' and a2[0] == 'x' and sh < 64) or (ext in ('uxtw', 'sxtw') and a2[0] == 'w' and sh <= 4)):
                            vb = get(a2[1])
                            xo = (('m32', 0),) if ext == 'uxtw' else (('s32', 0),) if ext == 'sxtw' else ()
                            if isinstance(va, int) and isinstance(vb, tuple) and vb[0] == 'T':
                                put(d[1], vb[:6] + (vb[6] + xo + (('shl', sh), ('add', va)),), False); continue
                            if len(args) == 3 and isinstance(vb, int) and isinstance(va, tuple) and va[0] == 'T':
                                put(d[1], va[:6] + (va[6] + (('add', vb),),), False); continue

            _, wr = effects(mn, ops)
            if 'nzcv' in wr: flags = None
            dt = [x.strip() for x in (ops.split('[', 1)[0].split(',') if mn.startswith('ld') else ops.split(',')[:1])]
            for r_ in wr:
                m_ = re.fullmatch(r'x(\d+)', r_)
                if not m_: continue
                n_ = int(m_[1])
                v = fresh('w' if f'w{n_}' in dt else 'x')
                if mn in ('ldrb', 'ldurb', 'ldrh', 'ldurh') and f'w{n_}' in dt[:1]:
                    bound(v, 64, 256 if mn.endswith('b') else 65536)
                R[n_] = v
    v = get(tr[1])
    if not (isinstance(v, tuple) and v[0] == 'T'): return None
    _, k, table, size, signed, stride, xf = v
    count = bounds.get(k)
    if count is None: return None
    length = (count - 1) * stride + size
    if table < 0 or table + length > 1 << 64: return None
    raw = read(table, length)
    if raw is None or len(raw) != length: return None
    pcs = idx
    out = set()
    for n in range(count):
        x = int.from_bytes(raw[n * stride:n * stride + size], 'little', signed=signed) & _M64
        for op, c in xf:
            if op == 'm32': x &= 0xffffffff
            elif op == 's32': x = (x & 0xffffffff) - ((x & 0x80000000) << 1) & _M64
            elif op == 'shl': x = (x << c) & _M64
            else: x = (x + c) & _M64
        if x not in pcs: return None
        out.add(x)
    return tuple(sorted(out))












_SPADJ = re.compile(r'(sp|x29),\s*(sp|x29),\s*#(0x[0-9a-fA-F]+|\d+)(\s*,\s*lsl\s*#12)?$')


def _sp_step(mn, ops, st):
    ''
    d, fp = st
    o = re.sub(r'\s+', ' ', ops.strip())
    if mn in ('add', 'sub'):
        m = _SPADJ.match(o)
        if m:
            n = int(m[3], 0) << (12 if m[4] else 0)
            src = d if m[2] == 'sp' else fp
            v = 'T' if src == 'T' else src + (n if mn == 'add' else -n)
            return (v, fp) if m[1] == 'sp' else (d, v)
    if mn == 'mov' and o in ('x29, sp', 'sp, x29'):
        return (d, d) if o.startswith('x29') else (fp, fp)
    wb = _SPPRE.search(o) or _SPPOST.search(o)
    _, w = effects(mn, ops)
    if wb: d = 'T' if d == 'T' else d + int(wb[1], 0)
    elif 'sp' in w or re.match(r'w?sp\b', o): d = 'T'
    if 'x29' in w: fp = 'T'
    return d, fp


def _br_def(ins, lo, j, n):
    ''
    for q in range(j - 1, lo - 1, -1):
        _, mn, ops = ins[q]
        if f'x{n}' in effects(mn, ops)[1]:
            a = [x.strip() for x in ops.split(',')]
            if mn == 'mov' and len(a) == 2 and _jt_reg(a[1]) and _jt_reg(a[1])[0] == 'x' and _jt_reg(a[0])[0] == 'x':
                return _br_def(ins, lo, q, _jt_reg(a[1])[1])
            return q
    return None


def _br_exits(ins, jt=None, cfg=None):
    ''
    if cfg is None: ins = sorted(ins, key=lambda t: t[0])
    brs = [j for j, (pc, mn, _) in enumerate(ins) if mn in _BR_IND and not (jt and pc in jt)]
    if not brs: return set()
    cfg = cfg or _jt_cfg(ins, jt)
    if cfg is None: return set()
    starts, ends, bof, succ, pred, idx = cfg
    IN = [None] * len(starts)
    IN[0] = (0, 'T')
    for k, p in enumerate(pred):
        if k and -1 in p: IN[k] = ('T', 'T')
    work = [k for k in range(len(starts)) if IN[k] is not None]
    while work:
        k = work.pop()
        st = IN[k]
        for j in range(starts[k], ends[k] + 1): st = _sp_step(ins[j][1], ins[j][2], st)
        for s in succ[k]:
            new = st if IN[s] is None else tuple(a if a == b else 'T' for a, b in zip(IN[s], st))
            if new != IN[s]: IN[s] = new; work.append(s)
    x30w = sp_moves = False
    for _, mn, ops in ins:
        if 'x30' in effects(mn, ops)[1] or (mn.startswith('st') and 'x30' in {x for x, _ in regs(ops.split('[', 1)[0])}): x30w = True
        if _sp_step(mn, ops, (0, 0))[0] != 0 or re.match(r'\s*w?sp\b', ops): sp_moves = True
    out = set()
    for j in brs:
        pc, mn, ops = ins[j]
        tr = _jt_reg(ops.split(',')[0])
        k = bof[j]
        if tr is None or tr[0] != 'x' or IN[k] is None: continue
        st, restored = IN[k], False
        for q in range(starts[k], j):
            _, mq, oq = ins[q]
            st = _sp_step(mq, oq, st)
            if mq.startswith('ld') and '[' in oq and 'x30' in {x for x, _ in regs(oq.split('[', 1)[0])} \
                    and regs(oq.split('[', 1)[1])[:1] and regs(oq.split('[', 1)[1])[0][0] in ('sp', 'x29'):
                restored = True
            elif 'x30' in effects(mq, oq)[1]:
                restored = False
        if st[0] != 0: continue
        q = _br_def(ins, starts[k], j, tr[1])
        if q is not None:
            mq, oq = ins[q][1], ins[q][2]
            if mq in ('adr', 'adrp', 'add', 'sub'):
                continue
        if restored:
            out.add(pc); continue
        if x30w or sp_moves or q is None: continue
        mq, oq = ins[q][1], ins[q][2]
        lm = re.fullmatch(r'x\d+,\s*\[(x\d+)(?:,\s*#-?(?:0x[0-9a-fA-F]+|\d+))?\]', oq.strip())
        if mq not in ('ldr', 'ldur') or not lm: continue
        qb = _br_def(ins, starts[k], q, _jt_reg(lm[1])[1])
        if qb is not None:
            mb, ob = ins[qb][1], ins[qb][2]
            if not (mb.startswith('ld') or mb == 'adrp' or (mb == 'add' and re.search(r',\s*#', ob) and len(ob.split(',')) == 3)):
                continue
        out.add(pc)
    return out


def jump_tables(funcs, read):
    ''
    out = {}
    for a, lines in funcs.items():
        if not any('\tbr\t' in l for l in lines): continue
        ins = [p for p in (parse_line(l) for l in lines) if p]
        out.update(jump_table_targets(ins, read))
    return out








def noreturn_set(funcs):
    deps = {}
    for a, lines in funcs.items():
        ins = [p for p in (parse_line(l) for l in lines) if p]
        if not ins: continue
        own = {pc for pc, _, _ in ins}
        need, ok = set(), True
        for pc, mn, ops in ins:
            if mn.startswith(('ret', 'eret')) or (mn.startswith('br') and mn != 'brk'):
                ok = False; break
            if mn == 'b' or mn.startswith('b.') or mn in ('cbz', 'cbnz', 'tbz', 'tbnz'):
                t = _target(ops)
                if t is None or (t not in own and mn != 'b'): ok = False; break
                if t not in own: need.add(t)
        if not ok: continue
        la, lmn, lops = ins[-1]
        if lmn == 'bl':
            t = _target(lops)
            if t is None: continue
            need.add(t)
        elif lmn not in ('brk', 'udf', 'hlt', 'b'):
            continue
        deps[a] = need
    nr, changed = set(), True
    while changed:
        changed = False
        for a, need in deps.items():
            if a not in nr and need <= nr:
                nr.add(a); changed = True
    return nr


















XR_UNIV = [f'x{i}' for i in range(1, 30)] + [f'v{i}' for i in range(1, 32)] + ['nzcv']
_XR_ARGS = {f'x{i}' for i in range(1, 8)} | {f'v{i}' for i in range(1, 8)}

_XR_CALL = _XR_ARGS | {'x8', 'x20', 'x21', 'x22', 'x1', 'x2', 'x3', 'v1', 'v2', 'v3'}

_XR_GOT = _XR_CALL | {f'x{i}' for i in range(1, 30)}
_XR_FLAGS = FLAG_RD | FLAG_WR | {'mrs', 'msr'}
_XR_STOP = ('b', 'ret', 'retaa', 'retab', 'udf', 'brk', 'hlt', 'bl')


def xr_summaries(funcs, nonabi, aliases=None):
    ''
    aliases = aliases or {}
    own, deps = {}, {}
    for a in nonabi:
        ins = [p for p in (parse_line(l) for l in funcs.get(a, ())) if p]
        if not ins: continue
        lo, hi = ins[0][0], ins[-1][0] + 4
        s, d, full = set(), set(), False

        def leave(t):
            if t in nonabi: d.add(t); s.update(_XR_ARGS)
            else: s.update(_XR_CALL)
        for pc, mn, ops in ins:
            body = ops.split('<')[0]
            s |= {r for r, _ in regs(body)}
            if mn.startswith(('b.', 'bc.')) or mn in _XR_FLAGS or 'nzcv' in ops.lower(): s.add('nzcv')
            if mn == 'svc': s |= {f'x{i}' for i in range(1, 17)} | {'nzcv'}
            if mn.startswith('br') and mn != 'brk':
                full = True; break
            if mn.startswith('blr'):
                s |= _XR_GOT if body.strip().startswith('x16') else _XR_CALL
                continue
            if mn in ('b', 'bl', 'cbz', 'cbnz', 'tbz', 'tbnz') or mn.startswith(('b.', 'bc.')) or re.fullmatch(
                    r'cb(b|h)?(eq|ne|gt|ge|lt|le|hi|hs|lo|ls)', mn):
                t = _target(body)
                if t is None: continue
                t = aliases.get(t, t)
                if mn == 'bl' or not (lo <= t < hi): leave(t)
        if full: continue
        la, lmn, _ = ins[-1]
        if lmn not in _XR_STOP and not lmn.startswith(('ret', 'br')): leave(aliases.get(la + 4, la + 4))
        own[a], deps[a] = s, d
    changed = True
    while changed:
        changed = False
        for a in list(own):
            for g in deps[a]:
                if g not in own:
                    del own[a]; changed = True; break
                if not own[g] <= own[a]:
                    own[a] = own[a] | own[g]; changed = True
    bit = {r: 1 << k for k, r in enumerate(XR_UNIV)}
    return {a: sum(bit[r] for r in s if r in bit) for a, s in own.items()}























EC_UNIV = [f'x{i}' for i in range(30)] + [f'v{i}' for i in range(32)] + ['nzcv']
_EB = {r: 1 << k for k, r in enumerate(EC_UNIV)}
EC_ALL = (1 << len(EC_UNIV)) - 1


def ec_mask(regs_):
    return sum(_EB[r] for r in set(regs_) if r in _EB)


def ec_regs(m):
    return [r for k, r in enumerate(EC_UNIV) if m >> k & 1]


_EC_CALL_IN = ec_mask(UNK | {'x8', 'x20', 'x21', 'x22'})





_EC_CLOB_RAW = ec_mask(CLOBBER)
_EC_BASE = ec_mask({'x0', 'x1', 'x2', 'x3', 'x21', 'v0', 'v1', 'v2', 'v3'})
_EC_CS = ec_mask({f'x{i}' for i in range(19, 30)} | {f'v{i}' for i in range(8, 16)})
_EC_CLOB = _EC_CLOB_RAW & ~_EC_CS
_EC_SAVED = ec_mask(SAVED)
EC_CONTRACT_IN = ec_mask(ARGS | {'x20', 'x21', 'x22'})
EC_CONTRACT_OUT = _EC_BASE
_EC_CMPBR = re.compile(r'cb(b|h)?(eq|ne|gt|ge|lt|le|hi|hs|lo|ls)$')


def _ec_local(lines, internal, aliases, jt, nr):
    ''
    ins = [p for p in (parse_line(l) for l in lines) if p]
    if not ins: return None
    jf = {pc: t for pc, t in (jt or {}).items() if ins[0][0] <= pc <= ins[-1][0]}
    cfg = _jt_cfg(ins, jf)
    if cfg is None: return None
    starts, ends, bof, succ, pred, idx = cfg
    exits = _br_exits(ins, jf, cfg) if any(m_ in _BR_IND for _, m_, _ in ins) else set()
    lo, hi = ins[0][0], ins[-1][0] + 4
    frame = _sp_unbalanced(ins)
    saved = 0
    if not frame:
        for pc, mn, ops in ins:
            if mn.startswith('st') and '[' in ops:
                bm = regs(ops.split('[', 1)[1])
                if bm and bm[0][0] in ('sp', 'x29'): saved |= ec_mask({x for x, _ in regs(ops.split('[', 1)[0])}) & _EC_SAVED
    tr = lambda t: (aliases.get(t, t) if aliases.get(t, t) in internal else None) if t is not None else None
    blocks, wexp, edges = [], 0, set()
    for k, st in enumerate(starts):
        ev, u, d, done = [], 0, 0, False
        def flush():
            nonlocal u, d
            if u or d: ev.append(('i', u, d)); u = d = 0
        for j in range(st, ends[k] + 1):
            pc, mn, ops = ins[j]
            body = ops.split('<')[0]
            if mn == 'bl':
                t = tr(_target(body)); flush(); ev.append(('c', t, 0)); edges.add(t)
                if _target(body) in (nr or ()) or (t is not None and t in (nr or ())): ev.append(('n',)); done = True; break
                continue
            if mn.startswith('blr'):
                flush(); ev.append(('c', None, ec_mask(x for x, _ in regs(body)))); edges.add(None)
                continue
            if mn in _BR_IND and pc not in jf:
                rr = ec_mask(x for x, _ in regs(body)); flush(); edges.add(None)
                if pc in exits: ev.append(('c', None, rr)); ev.append(('x',))
                else: ev.append(('u', rr))
                done = True; break
            r, w = effects(mn, ops, frame)
            wexp |= ec_mask(w)
            u |= ec_mask(r) & ~d; d |= ec_mask(w)
            if mn.startswith('ret'): flush(); ev.append(('x',)); done = True; break
            if j == ends[k]:
                t0 = _target(body) if (mn == 'b' or mn.startswith(('b.', 'bc.')) or mn in _JT_CBR or _EC_CMPBR.match(mn)) else None
                if t0 is not None and not (lo <= t0 < hi):
                    t = tr(t0); flush(); ev.append(('t', t)); edges.add(t)
                    if mn == 'b': done = True
        flush()

        if not done and ends[k] == len(ins) - 1:
            lmn = ins[-1][1]
            if lmn == 'bl': ev.append(('x',))
            elif lmn not in _JT_STOP and not lmn.startswith('ret'):
                t = tr(hi); ev.append(('t', t)); edges.add(t)
        blocks.append(ev)
    orphans = [k for k in range(1, len(starts)) if not pred[k]]
    return (blocks, succ, orphans, wexp & ~saved, saved, edges)


def ec_summaries(funcs, internal, nonabi=(), aliases=None, jt=None, async_fns=(), report=None):
    ''
    aliases = aliases or {}
    nr = noreturn_set(funcs)
    F = {}
    for a, ls in funcs.items():
        if a in async_fns: continue
        f = _ec_local(ls, internal, aliases, jt, nr)
        if f is not None: F[a] = f
    TOP = set(funcs) - set(F)
    changed = True
    while changed:
        changed = False
        for a in list(F):
            if any(t in TOP for t in F[a][5] if t is not None):
                TOP.add(a); del F[a]; changed = True
    W = {a: f[3] for a, f in F.items()}
    changed = True
    while changed:
        changed = False
        for a, f in F.items():
            w = W[a]
            for t in f[5]: w |= _EC_CLOB if t is None else W.get(t, EC_ALL)
            w &= ~f[4]
            if w != W[a]: W[a] = w; changed = True




    MW = {a: EC_ALL for a in F}

    def must(a):
        blocks, succ = F[a][0], F[a][1]
        n = len(blocks)
        pred = [[] for _ in range(n)]
        for k in range(n):
            for j in succ[k]: pred[j].append(k)
        DI, DO = [EC_ALL] * n, [EC_ALL] * n
        DI[0] = 0
        res_ = EC_ALL
        changed = True
        while changed:
            changed = False
            ex = EC_ALL
            for k in range(n):
                d = 0 if (k == 0 or not pred[k]) else EC_ALL
                for j in pred[k]: d &= DO[j]
                if k == 0: d = 0
                for ev in blocks[k]:
                    e = ev[0]
                    if e == 'i': d |= ev[2]
                    elif e == 'c': d |= MW.get(ev[1], 0) if ev[1] is not None else 0
                    elif e == 't': ex &= d | (MW.get(ev[1], 0) if ev[1] is not None else 0)
                    elif e in ('x', 'u'): ex &= d
                if d != DO[k]: DO[k] = d; changed = True
            res_ = ex
        return res_ & W[a]
    changed = True
    while changed:
        changed = False
        for a in F:
            m = must(a)
            if m != MW[a]: MW[a] = m; changed = True
    In = {a: 0 for a in F}
    Dem = {a: _EC_BASE for a in F}
    callers = {}
    for a, f in F.items():
        for t in f[5]:
            if t is not None: callers.setdefault(t, set()).add(a)
    cin = lambda t: In[t] if t in In else _EC_CALL_IN

    def live(a, exitl):
        ''
        blocks, succ, orphans = F[a][:3]
        n = len(blocks)
        LI, orph = [0] * n, 0
        while True:
            after = {}
            changed = True
            while changed:
                changed = False
                allli = 0
                for v in LI: allli |= v
                for k in range(n - 1, -1, -1):
                    l_ = 0
                    for j in succ[k]: l_ |= LI[j]
                    for ev in reversed(blocks[k]):
                        e = ev[0]
                        if e == 'i': l_ = ev[1] | (l_ & ~ev[2])
                        elif e == 'x': l_ = exitl
                        elif e == 'n': l_ = 0
                        elif e == 't': l_ |= cin(ev[1]) | (exitl & ~MW.get(ev[1], 0))
                        elif e == 'u': l_ = allli | exitl | _EC_CALL_IN | ev[1]
                        else:
                            if ev[1] is not None: after[ev[1]] = after.get(ev[1], 0) | l_ | orph
                            l_ = (l_ & ~MW.get(ev[1], 0)) | cin(ev[1]) | ev[2] | orph
                    if l_ != LI[k]: LI[k] = l_; changed = True
            new = 0
            for k in orphans: new |= LI[k]
            if new | orph == orph: return LI[0] | orph, after
            orph |= new

    work = list(F); queued = set(work); rounds = 0
    while work:
        a = work.pop(); queued.discard(a); rounds += 1
        out_ = W[a] & Dem[a]
        li = live(a, out_)[0]
        exitl = Dem[a] | _EC_CS | _EC_BASE
        after = live(a, exitl)[1]
        ni = li
        if ni != In[a]:
            In[a] = ni
            for c in callers.get(a, ()):
                if c in F and c not in queued: work.append(c); queued.add(c)
        tails = {ev[1] for ev_b in F[a][0] for ev in ev_b if ev[0] == 't' and ev[1] is not None}
        for t, l_ in list(after.items()) + [(t, exitl) for t in tails]:
            if t in Dem and (Dem[t] | l_) != Dem[t]:
                Dem[t] |= l_
                if t not in queued: work.append(t); queued.add(t)
    res = {a: (In[a], W[a] & Dem[a]) for a in F}
    if report is not None:
        exact = {a for a, (i, o) in res.items() if (i & ~EC_CONTRACT_IN) or (o & ~EC_CONTRACT_OUT)}
        na = set(nonabi)
        report.update(top=len(TOP), contract=len(res) - len(exact), exact=len(exact), rounds=rounds,
                      nonabi_top=len(TOP & na), nonabi_exact=len(exact & na), nonabi_contract=len((set(res) - exact) & na),
                      new_exact=len(exact - na))
    return res


def selftest():
    fails = 0
    def arm(name, got, want):
        nonlocal fails
        ok = got == want
        fails += not ok
        print(f'  {"ok  " if ok else "FAIL"} {name}: got {got!r}' + ('' if ok else f', want {want!r}'))
    F = lambda *ls: [f'{0x1000 + 4 * i:x}:\t{l}' for i, l in enumerate(ls)]

    outl = F('mov\tx1, x0', 'adrp\tx0, -1 ; 0x100000000', 'add\tx0, x0, #0x7fc', 'adrp\tx2, -1', 'add\tx2, x2, #0x0', 'ret')
    caller = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(
        ['stp\tx29, x30, [sp, #-0x10]!', 'bl\t0x1000', 'ldp\tx29, x30, [sp], #0x10', 'b\t0x3000'])]
    caller2 = [f'{0x2400 + 4 * i:x}:\t{l}' for i, l in enumerate(['bl\t0x1000', 'mov\tx3, x2', 'ret'])]
    arm('l6 OUTLINED_1 is off-contract: its caller reads x2 right after the call',
        sorted(classify({0x1000: outl, 0x2400: caller2}, {0x1000, 0x2400})), [0x1000])
    arm('a prologue that SAVES x19/x20/d8 to [sp] stays on-contract', sorted(classify({0x1000: F(
        'stp\tx20, x19, [sp, #-0x20]!', 'str\td8, [sp, #0x10]', 'stp\tx29, x30, [sp, #0x10]', 'mov\tx19, x0',
        'ldr\tw0, [x19, #0x8]', 'ldp\tx20, x19, [sp], #0x20', 'ret')}, {0x1000})), [])




    def aent(funcs, internal=None):
        why = {}; classify(funcs, internal or set(funcs), report=why)
        return async_entries(funcs, why)
    resume = F('ldr\tx8, [x22, #0x10]', 'adds\tx0, x8, #0x1', 'b.vs\t0x1018', 'ldr\tx1, [x22, #0x8]', 'br\tx1', 'brk\t#0x1')
    ordinary = F('stp\tx22, x21, [sp, #-0x20]!', 'mov\tx22, x0', 'ldr\tw0, [x22, #0x8]', 'ldp\tx22, x21, [sp], #0x20', 'ret')
    arm('10-21 a FRAMELESS resume point that reads x22 on entry is a swift async entry (no frame marker needed)',
        aent({0x1000: resume}), [0x1000])
    arm('... and a function that only SAVES x22 and writes it before reading is NOT', aent({0x1000: ordinary}), [])





    wm = F('pacibsp', 'stp\tx22, x21, [sp, #-0x30]!', 'stp\tx20, x19, [sp, #0x10]', 'stp\tx29, x30, [sp, #0x20]',
           'add\tx29, sp, #0x20', 'bl\t0x9000', 'ldp\tx22, x21, [sp], #0x30', 'ret')


    spill = F('orr\tx29, x29, #0x1000000000000000', 'stp\tx29, x30, [sp, #-0x10]!', 'str\tx22, [sp, #0x8]',
              'ldr\tx1, [x22, #0x8]', 'br\tx1')
    arm('10-21 WindowManager 0x10033ee40 — x22 SAVED in a callee-save pair and never used — is NOT async '
        '(it was, and the desktop died executing a heap address)', aent({0x1000: wm, 0x9000: F('ret')}), [])
    arm('10-21 ... but a marked async prologue that SPILLS x22 with a single `str x22,[sp,#8]` IS still async',
        aent({0x1000: spill}), [0x1000])
    arm('10-21 ... and the frameless resume point is untouched by the exclusion', aent({0x1000: resume}), [0x1000])



    destroy = F('ldr\tx23, [x22, #0x58]', 'ldr\tx8, [x8, #0x8]', 'mov\tx0, x19', 'br\tx8')
    arm('10-21 an outlined value-witness subroutine reads x22 and TAIL-CALLS, so no return is reachable — '
        'only the bl-target rule can reject it', aent({0x1000: F('bl\t0x9000', 'str\tx0, [x23]', 'ret'), 0x9000: destroy}), [])
    arm('10-21 ... but an EXPLICITLY MARKED outlined async epilogue keeps its convention behind a `bl`',
        aent({0x1000: F('bl\t0x9000', 'ret'),
              0x9000: F('and\tx29, x29, #0xefffffffffffffff', 'br\tx1')}), [0x9000])





    shuf = F('mov\tx21, x3', 'mov\tx22, x2', 'mov\tx19, x1', 'mov\tx20, x0', 'ret')
    wmreal = F('pacibsp', 'stp\tx22, x21, [sp, #-0x30]!', 'stp\tx20, x19, [sp, #0x10]', 'stp\tx29, x30, [sp, #0x20]',
               'add\tx29, sp, #0x20', 'bl\t0x9000', 'mov\tx16, x20', 'ldr\tw8, [x16, #0x54]', 'cmp\tw22, w8',
               'mov\tx0, x20', 'ldrsw\tx8, [x21, #0x14]', 'ldp\tx22, x21, [sp], #0x30', 'ret')
    arm('10-21 a `bl` to a machine-outlined leaf DEFINES x19-x22, so WindowManager 0x10033ee40 is neither '
        'off-contract NOR async (it was both, and the desktop died executing a heap address)',
        (sorted(classify({0x1000: wmreal, 0x9000: shuf}, {0x1000, 0x9000})),
         aent({0x1000: wmreal, 0x9000: shuf})), ([0x9000], []))
    arm('10-21 ... while the same caller WITHOUT the outlined shuffle still reads x20-x22 on entry '
        '(0x9000 rides along on pass 3: it passes straight through an off-contract callee)',
        sorted(classify({0x1000: wmreal, 0x9000: F('ret')}, {0x1000, 0x9000})), [0x1000, 0x9000])
    arm('10-21 ... and the outlined shuffle helper itself stays off-contract (it writes x19-x22 unsaved)',
        sorted(classify({0x9000: shuf}, {0x9000})), [0x9000])


    saver = F('stp\tx28, x27, [sp, #-0x60]!', 'stp\tx26, x25, [sp, #0x10]', 'stp\tx24, x23, [sp, #0x20]',
              'stp\tx22, x21, [sp, #0x30]', 'ret')
    thunk = F('pacibsp', 'mov\tx2, x30', 'bl\t0x9000', 'mov\tx30, x2', 'ret')





    retsx = F('pacibsp', 'sub\tsp, sp, #0x70', 'stp\tx22, x21, [sp, #0x40]', 'stp\tx20, x19, [sp, #0x50]',
              'stp\tx29, x30, [sp, #0x60]', 'add\tx29, sp, #0x60', 'mov\tx2, x22', 'bl\t0x9000',
              'ldp\tx22, x21, [sp, #0x40]', 'retab')
    arm('10-21 a function that RETURNS NORMALLY is never async, even though it VALUE-reads x22 '
        '(WindowManager fn_1003a2a58 — flagged async, its tail skipped the register hand-back, and the desktop died)',
        aent({0x1000: retsx, 0x9000: F('ret')}), [])
    arm('10-21 ... and the same body WITHOUT the reachable return (tail-transfers instead) IS async',
        aent({0x1000: F('pacibsp', 'sub\tsp, sp, #0x70', 'stp\tx22, x21, [sp, #0x40]', 'mov\tx2, x22',
                        'ldr\tx1, [x22, #0x8]', 'br\tx1')}), [0x1000])
    arm('10-21 a thunk whose only x22 use is an outlined PROLOGUE SAVER spilling it is NOT async '
        '(the outlined-leaf fix made 5 of these async before SAVE-vs-VALUE)',
        aent({0x1000: thunk, 0x9000: saver}), [])
    osz = F('orr\tx29, x29, #0x1000000000000000', 'sub\tsp, sp, #0x20', 'bl\t0x9000', 'b\t0x9100')
    arm('10-21 a marked function whose outlined helpers (not itself) read x22 is an async entry too (-Osize)',
        aent({0x1000: osz, 0x9000: F('ret'), 0x9100: F('ret')}), [0x1000])
    epi = F('and\tx29, x29, #0xefffffffffffffff', 'add\tsp, sp, #0x20', 'br\tx1')
    arm('10-21 an outlined async EPILOGUE (`and x29, x29, #0xefff… / add sp / br x1`, no x22 read, no opening marker) is async too',
        aent({0x1000: epi}), [0x1000])
    arm('10-21 an outlined FRAME SETUP (`str x22,[sp,#0x18] / add x29, sp, #0x20 / ret`) hands x29 back: off-contract; '
        'a real prologue that saved x29 first stays on',
        (sorted(classify({0x1000: F('str\tx22, [sp, #0x18]', 'add\tx29, sp, #0x20', 'ret')}, {0x1000})),
         sorted(classify({0x1000: F('stp\tx29, x30, [sp, #-0x10]!', 'mov\tx29, sp', 'ldp\tx29, x30, [sp], #0x10', 'ret')}, {0x1000}))),
        ([0x1000], []))
    fwd = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(['adrp\tx4, 1', 'add\tx4, x4, #0x20', 'b\t0x1000'])]
    fwd_call = [f'{0x2400 + 4 * i:x}:\t{l}' for i, l in enumerate(['bl\t0x5000', 'b\t0x1000'])]
    fwd_cond = [f'{0x2800 + 4 * i:x}:\t{l}' for i, l in enumerate(['cbz\tx0, 0x2808', 'b\t0x1000', 'ret'])]
    arm('a straight-line forwarder `b`-ing to an async entry is one too (a partial-apply thunk never touches x22); '
        'one with a call or a conditional before the `b` is not',
        aent({0x1000: resume, 0x2000: fwd, 0x2400: fwd_call, 0x2800: fwd_cond}), [0x1000, 0x2000])





    arm('10-21 an outlined PROLOGUE helper (saves x19-x28, returns with sp lowered) is off-contract',
        sorted(classify({0x1000: F('sub\tsp, sp, #0x90', 'stp\td9, d8, [sp, #0x20]', 'stp\tx28, x27, [sp, #0x30]',
                                   'stp\tx20, x19, [sp, #0x70]', 'ret')}, {0x1000})), [0x1000])
    arm('10-21 ... and the SAME stores with sp put back are an ordinary prologue: still on-contract',
        sorted(classify({0x1000: F('sub\tsp, sp, #0x90', 'stp\td9, d8, [sp, #0x20]', 'stp\tx28, x27, [sp, #0x30]',
                                   'stp\tx20, x19, [sp, #0x70]', 'add\tsp, sp, #0x90', 'ret')}, {0x1000})), [])
    arm('10-21 an alloca-COMMIT helper (`mov sp, x8 ; mov x0, #0 ; ret`, ControlCenter 0x1000d466c) is off-contract: its caller must reload sp',
        sorted(classify({0x1000: F('mov\tsp, x8', 'mov\tx0, #0x0', 'ret')}, {0x1000})), [0x1000])
    arm('... so is `add sp, x9, #0x10 ; ret` and a register-sized `sub sp, sp, x8 ; ret`',
        sorted(classify({0x1000: F('add\tsp, x9, #0x10', 'ret'), 0x1100: F('sub\tsp, sp, x8', 'ret')}, {0x1000, 0x1100})), [0x1000, 0x1100])
    arm('10-21 ... but a function restoring its OWN frame (`mov sp, x29`) stays on-contract',
        sorted(classify({0x1000: F('stp\tx29, x30, [sp, #-0x10]!', 'mov\tx29, sp', 'sub\tsp, sp, #0x40', 'mov\tsp, x29',
                                   'ldp\tx29, x30, [sp], #0x10', 'ret')}, {0x1000})), [])
    arm('10-21 ... and `sub sp, sp, x8` undone by `add sp, sp, x8` before ret stays on-contract',
        sorted(classify({0x1000: F('sub\tsp, sp, x8', 'add\tsp, sp, x8', 'ret')}, {0x1000})), [])
    arm('10-21 ... and a plain `sub sp, sp, #0x20 ; add sp, sp, #0x20` leaf is untouched',
        sorted(classify({0x1000: F('sub\tsp, sp, #0x20', 'add\tsp, sp, #0x20', 'ret')}, {0x1000})), [])
    arm('10-21 an outlined helper that STORES through its caller x29 (WindowManager 0x100377e1c) is off-contract',
        sorted(classify({0x1000: F('adrp\tx8, 8', 'ldr\tx8, [x8, #0xf0]', 'ldr\tx8, [x8]', 'stur\tx8, [x29, #-0x60]', 'ret')},
                        {0x1000})), [0x1000])
    arm('10-21 ... and an ordinary frame (save x29, set it, use it, restore it) stays on-contract',
        sorted(classify({0x1000: F('stp\tx29, x30, [sp, #-0x10]!', 'mov\tx29, sp', 'stur\tx0, [x29, #-0x8]',
                                   'ldp\tx29, x30, [sp], #0x10', 'ret')}, {0x1000})), [])
    arm('10-21 ... and a helper that CALLS something is never read this way, however its sp ends up',
        sorted(classify({0x1000: F('sub\tsp, sp, #0x90', 'stp\tx20, x19, [sp, #0x70]', 'bl\t0x9000', 'ret')},
                        {0x1000})), [])
    arm('reading x9 before writing it is off-contract', sorted(classify({0x1000: F('add\tx0, x9, #1', 'ret')}, {0x1000})), [0x1000])
    arm('storing x19 to a NON-sp base is a real read', sorted(classify({0x1000: F('str\tx19, [x8]', 'ret')}, {0x1000})), [0x1000])
    arm('a callee that reads x8 (sret) stays on-contract', sorted(classify({0x1000: F('stp\tx0, x1, [x8]', 'ret')}, {0x1000})), [])
    arm('a caller reading x1 after the call (pair return) keeps the callee on-contract', sorted(classify(
        {0x1000: F('mov\tx1, #2', 'ret'), 0x2000: [f'{0x2000:x}:\tbl\t0x1000', f'{0x2004:x}:\tadd\tx0, x0, x1', f'{0x2008:x}:\tret']},
        {0x1000, 0x2000})), [])
    arm('a caller branching on flags right after the call marks the callee', sorted(classify(
        {0x1000: F('cmp\tx0, #3', 'ret'), 0x2000: [f'{0x2000:x}:\tbl\t0x1000', f'{0x2004:x}:\tb.eq\t0x2010', f'{0x2008:x}:\tret']},
        {0x1000, 0x2000})), [0x1000])
    arm('a function reading the flags on entry is off-contract', sorted(classify({0x1000: F('cset\tw0, eq', 'ret')}, {0x1000})), [0x1000])
    arm('#0x3ec immediates and =1004 comments are not registers', regs('w5, #0x3ec              '), [('x5', False)])
    arm('10-29 swpalb wzr, w8, [x23] WRITES x8 and reads only the base', [sorted(x) for x in effects('swpalb', 'wzr, w8, [x23]')], [['x23'], ['x8']])
    arm('10-29 ldadd w1, wzr, [x3] reads x1 and x3 and writes nothing', [sorted(x) for x in effects('ldadd', 'w1, wzr, [x3]')], [['x1', 'x3'], []])
    arm('10-29 ldaddal w1, w2, [x3] still reads x1/x3 and writes x2', [sorted(x) for x in effects('ldaddal', 'w1, w2, [x3]')], [['x1', 'x3'], ['x2']])
    arm('10-29 bics wzr, w10, w11 READS x10 and x11, writes only the flags', [sorted(x) for x in effects('bics', 'wzr, w10, w11')], [['x10', 'x11'], ['nzcv']])
    arm('10-29 ... so a function doing it on entry reads x10 on entry', sorted(classify({0x1000: F('bics\twzr, w10, w11', 'ret')}, {0x1000})), [0x1000])
    arm('a lane load reads its destination', sorted(effects('ld1', '{ v0.s }[1], [x0]')[0]), ['v0', 'x0'])
    arm('a register range names every register in it', [r for r, _ in regs('{ v0.16b-v3.16b }, [x1]')], ['v0', 'v1', 'v2', 'v3', 'x1'])
    arm('a leaf getter stays on-contract', sorted(classify({0x1000: F('ldr\tw0, [x0, #0x8]', 'ret')}, {0x1000})), [])
    arm('a caller reading x9 that IT wrote before the call is not blamed on the callee', sorted(classify(
        {0x1000: F('ret'), 0x2000: [f'{0x2000:x}:\tmov\tx9, #1', f'{0x2004:x}:\tbl\t0x1000', f'{0x2008:x}:\tmov\tx9, #2',
                                    f'{0x200c:x}:\tadd\tx0, x9, x0', f'{0x2010:x}:\tret']}, {0x1000, 0x2000})), [])
    arm('the exclusive store WRITES its status register', sorted(effects('stxr', 'w9, x1, [x0]')[1]), ['x9'])
    arm('movk reads its destination', sorted(effects('movk', 'x9, #0x1, lsl #16')[0]), ['x9'])

    o1 = [f'{0x1000 + 4 * i:x}:\t{l}' for i, l in enumerate(['mov\tx1, x0', 'adrp\tx0, -1', 'add\tx0, x0, #0x7fc', 'adrp\tx2, -1', 'ret'])]
    cold = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(['stp\tx29, x30, [sp, #-0x10]!', 'bl\t0x1000',
                                                                'ldp\tx29, x30, [sp], #0x10', 'b\t0x9000'])]
    arm('an outlined set-up consumed by a NATIVE tail call is marked (x2 could be an argument)',
        sorted(classify({0x1000: o1, 0x2000: cold}, {0x1000, 0x2000})), [0x1000])
    get = [f'{0x1000:x}:\tldr\tx0, [x0, #0x8]', f'{0x1004:x}:\tret']
    vcall = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(['stp\tx29, x30, [sp, #-0x10]!', 'bl\t0x1000', 'ldr\tx8, [x0]',
                                                                 'ldr\tx8, [x8, #0x10]', 'blr\tx8', 'ldp\tx29, x30, [sp], #0x10', 'ret'])]
    arm('a getter followed by a virtual call stays on-contract (it wrote only x0)',
        sorted(classify({0x1000: get, 0x2000: vcall}, {0x1000, 0x2000})), [])
    o2 = [f'{0x1000:x}:\tmov\tx2, #5', f'{0x1004:x}:\tret']
    t2 = [f'{0x3000:x}:\tadd\tx0, x0, x2', f'{0x3004:x}:\tret']
    t1 = [f'{0x3000:x}:\tadd\tx0, x0, #1', f'{0x3004:x}:\tret']
    c2 = [f'{0x2000:x}:\tbl\t0x1000', f'{0x2004:x}:\tbl\t0x3000', f'{0x2008:x}:\tret']
    arm('an outlined x2 consumed by the next DIRECT call that reads x2 is marked',
        sorted(classify({0x1000: o2, 0x2000: c2, 0x3000: t2}, {0x1000, 0x2000, 0x3000})), [0x1000])
    arm('... and NOT marked when the next callee never reads x2',
        sorted(classify({0x1000: o2, 0x2000: c2, 0x3000: t1}, {0x1000, 0x2000, 0x3000})), [])
    gg = [f'{0x2000:x}:\tbl\t0x1000', f'{0x2004:x}:\tret']
    top = [f'{0x4000:x}:\tbl\t0x2000', f'{0x4004:x}:\tadd\tx0, x0, x2', f'{0x4008:x}:\tret']
    arm('pass-through: G is marked by its caller, so the f it returns straight out of is marked too',
        sorted(classify({0x1000: o2, 0x2000: gg, 0x4000: top}, {0x1000, 0x2000, 0x4000})), [0x1000, 0x2000])
    leaf = [f'{0x1000 + 4 * i:x}:\t{l}' for i, l in enumerate(['adrp\tx8, 8', 'ldr\tw8, [x8, #0x24]', 'add\tw0, w0, w8', 'ret'])]
    pr = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(['bl\t0x1000', 'adrp\tx0, 1', 'bl\t0x9000', 'ret'])]
    arm('l6 lib_add (x8 scratch) followed by printf stays on-contract — measured false positive, fixed',
        sorted(classify({0x1000: leaf, 0x2000: pr}, {0x1000, 0x2000}, stub_reads={0x9000: {'x0'}})), [])
    arm('... the same leaf followed by an UNKNOWN stub still stays (x8 is not an assumed argument)',
        sorted(classify({0x1000: leaf, 0x2000: pr}, {0x1000, 0x2000})), [])
    ac = [f'{0x1000:x}:\tmov\tsp, x8', f'{0x1004:x}:\tadrp\tx0, 0x5000', f'{0x1008:x}:\tb\t0x3000']
    arm('10-22 MenuBarAgent 0x100274d48: an alloca commit that TAIL-BRANCHES (`mov sp, x8 ... b f`) returns sp elsewhere',
        _sp_unbalanced([parse_line(l) for l in ac]), True)
    acp = [f'{0x1000:x}:\tmov\tsp, x8', f'{0x1004:x}:\teor\tx16, x30, x30, lsl #1', f'{0x1008:x}:\ttbz\tx16, #0x3e, 0x1010',
           f'{0x100c:x}:\tbrk\t#0xc471', f'{0x1010:x}:\tb\t0x3000']
    arm('10-22 ... the real 0x100274d48 shape, arm64e return-address check (tbz over a brk) before the `b`, still counts',
        _sp_unbalanced([parse_line(l) for l in acp]), True)
    ac2 = [f'{0x1000:x}:\tmov\tsp, x8', f'{0x1004:x}:\tb\t0x1010', f'{0x1008:x}:\tret']
    arm('... but a `b` that is NOT the last instruction still answers False (unaccounted control flow)',
        _sp_unbalanced([parse_line(l) for l in ac2]), False)
    ac3 = [f'{0x1000:x}:\tadrp\tx0, 0x5000', f'{0x1004:x}:\tb\t0x3000']
    arm('... and a plain tail-branching thunk that never touches sp stays on-contract',
        _sp_unbalanced([parse_line(l) for l in ac3]), False)
    sr = [f'{0x1000:x}:\tadd\tx8, sp, #0x30', f'{0x1004:x}:\tmov\tx0, sp', f'{0x1008:x}:\tret']
    cl = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(['bl\t0x1000', 'ldr\tx9, [x0]', 'mov\tx17, #0xd983', 'blraa\tx9, x17', 'ret'])]
    arm('10-22 WindowManager 0x1003bc2d4: an outlined helper that sets x8 (sret) for the next INDIRECT call is marked',
        sorted(classify({0x1000: sr, 0x2000: cl}, {0x1000, 0x2000})), [0x1000])
    cl2 = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(['bl\t0x1000', 'ldr\tx8, [x0]', 'blr\tx8', 'ret'])]
    arm('... and NOT marked when the caller rewrites x8 before the indirect call',
        sorted(classify({0x1000: sr, 0x2000: cl2}, {0x1000, 0x2000})), [])
    cs = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(['bl\t0x1000', 'bl\t0x9000', 'ret'])]
    arm('10-22 ControlCenter: the same helper before `bl` to a SWIFT import stub (reads x8: indirect result) is marked',
        sorted(classify({0x1000: sr, 0x2000: cs}, {0x1000, 0x2000}, stub_reads={0x9000: UNK | {'x8'}})), [0x1000])
    arm('... and NOT marked before a C stub that reads only x0',
        sorted(classify({0x1000: sr, 0x2000: cs}, {0x1000, 0x2000}, stub_reads={0x9000: {'x0'}})), [])

    lay = [f'{a:x}:\t{t}' for a, t in [(0x1000, 'stp\tx24, x23, [sp, #-0x10]!'), (0x1004, 'b\t0x1020'),
                                         (0x1008, 'add\tx0, x23, #0x1'), (0x100c, 'ldp\tx24, x23, [sp], #0x10'),
                                         (0x1010, 'ret'), (0x1020, 'mov\tx23, x0'), (0x1024, 'b\t0x1008')]]
    arm('the game\'s 0x104553d28 shape: x23 written in a block laid out BELOW its reader stays on-contract',
        sorted(classify({0x1000: lay}, {0x1000})), [])
    jt = [f'{0x1000:x}:\tbr\tx9', f'{0x1004:x}:\tadd\tx0, x10, #1', f'{0x1008:x}:\tret']
    arm('a jump table keeps every block reachable — x10 read in one is still a live-in',
        sorted(classify({0x1000: jt}, {0x1000})), [0x1000])


    sw = [f'{a:x}:\t{t}' for a, t in [
        (0x2000, 'cmp\tw1, #0x2'), (0x2004, 'b.hi\t0x2040'), (0x2008, 'mov\tw8, w1'),
        (0x200c, 'adrp\tx9, 0x9000'), (0x2010, 'add\tx9, x9, #0x10'), (0x2014, 'adr\tx11, 0x2028'),
        (0x2018, 'ldrb\tw12, [x9, x8]'), (0x201c, 'add\tx11, x11, x12, lsl #2'), (0x2020, 'br\tx11'),
        (0x2024, 'udf\t#0'),
        (0x2028, 'mov\tx0, #1'), (0x202c, 'ret'),
        (0x2030, 'mov\tx10, #5'), (0x2034, 'b\t0x2038'), (0x2038, 'add\tx0, x10, #1'), (0x203c, 'ret'),
        (0x2040, 'mov\tx0, #0'), (0x2044, 'ret')]]
    tab = {0x9010: bytes([0, 2, 2])}
    rd = lambda a, n: tab[a][:n] if a in tab and len(tab[a]) >= n else None
    jt1 = jump_tables({0x2000: sw}, rd)
    arm('10-28 a clang ldrb jump table resolves to exactly its cases', jt1, {0x2020: (0x2028, 0x2030)})
    arm('10-28 without the table x10 is a live-in (every block is a successor)',
        sorted(classify({0x2000: sw}, {0x2000})), [0x2000])
    arm('10-28 with the table the switch stays on-contract (x10 is defined on the only path to its reader)',
        sorted(classify({0x2000: sw}, {0x2000}, jt=jt1)), [])
    arm('10-28 a read fault, a missing bound, or a target outside the function resolves NOTHING',
        (jump_tables({0x2000: sw}, lambda a, n: None),
         jump_tables({0x2000: [l for l in sw if '\tcmp\t' not in l]}, rd),
         jump_tables({0x2000: sw}, lambda a, n: bytes([0, 2, 200])[:n] if a == 0x9010 else None)), ({}, {}, {}))
    sw2 = [l.replace('mov\tw8, w1', 'add\tw8, w1, #1') for l in sw]
    arm('10-28 an index changed between the bound check and the load is not trusted', jump_tables({0x2000: sw2}, rd), {})
    sw3 = sw + [f'{0x2048:x}:\tb\t0x2018']
    arm('10-28 a branch into the dispatch past the bound check is not trusted', jump_tables({0x2000: sw3}, rd), {})

    s4 = [f'{a:x}:\t{t}' for a, t in [
        (0x3000, 'cmp\tx16, #0x1'), (0x3004, 'b.hi\t0x3020'), (0x3008, 'adr\tx17, 0x9100'),
        (0x300c, 'ldrsw\tx16, [x17, x16, lsl #2]'), (0x3010, 'add\tx16, x17, x16'), (0x3014, 'br\tx16'),
        (0x3018, 'ret'), (0x301c, 'ret'), (0x3020, 'ret')]]
    t4 = {0x9100: (0x3018 - 0x9100).to_bytes(4, 'little', signed=True) + (0x301c - 0x9100).to_bytes(4, 'little', signed=True)}

    fat = [f'{0x8000:x}:\tstp\tx29, x30, [sp, #-0x10]!', f'{0x8004:x}:\tbl\t0x9900', f'{0x8008:x}:\tbrk\t#0x1']
    rdr = [f'{a:x}:\t{t}' for a, t in [
        (0x4000, 'stp\tx22, x21, [sp, #-0x20]!'), (0x4004, 'stp\tx29, x30, [sp, #0x10]'), (0x4008, 'cbz\tw0, 0x4020'),
        (0x400c, 'mov\tx21, x1'), (0x4010, 'strb\twzr, [x21]'), (0x4014, 'ldp\tx29, x30, [sp, #0x10]'),
        (0x4018, 'ldp\tx22, x21, [sp], #0x20'), (0x401c, 'ret'), (0x4020, 'bl\t0x8000'), (0x4024, 'b\t0x4010')]]
    arm('10-28 a trap-terminated helper is noreturn; one that returns, tail-calls out, or runs off its end is not',
        (sorted(noreturn_set({0x8000: fat})), sorted(noreturn_set({0x8000: fat[:2] + [f'{0x8008:x}:\tret']})),
         sorted(noreturn_set({0x8000: fat[:2] + [f'{0x8008:x}:\tb\t0x7000']})),
         sorted(noreturn_set({0x8000: fat[:2] + [f'{0x8008:x}:\tmov\tx0, #1']}))), ([0x8000], [], [], []))
    arm('10-28 noreturn closes over calls: a helper that ends in a call to a noreturn function is noreturn too',
        sorted(noreturn_set({0x8000: fat, 0x8100: [f'{0x8100:x}:\tmov\tx0, #1', f'{0x8104:x}:\tbl\t0x8000']})), [0x8000, 0x8100])
    arm('10-28 the path through a call that never returns does not make x21 a live-in',
        (sorted(classify({0x4000: rdr, 0x8000: fat}, {0x4000, 0x8000})),
         sorted(classify({0x4000: rdr, 0x8000: fat[:2] + [f'{0x8008:x}:\tret']}, {0x4000, 0x8000}))), ([], [0x4000]))
    arm('10-28 an ldrsw table (offsets from the table itself) resolves too',
        jump_tables({0x3000: s4}, lambda a, n: t4[a][:n] if a in t4 else None), {0x3014: (0x3018, 0x301c)})


    def G(base, rows):
        lab = {l: base + 4 * k for k, (l, _) in enumerate(rows) if l}
        return [f'{base + 4 * k:x}:\t' + re.sub(r'@(\w+)', lambda m: hex(lab[m[1]]), t) for k, (_, t) in enumerate(rows)]
    def pcof(rows, base, name): return base + 4 * [l for l, _ in rows].index(name)
    tabs = {0x9200: bytes([0, 2, 0]), 0x9300: b'\0\0\2\0\2\0', 0x9400: bytes([0, 2] * 128)}
    rdw = lambda a, n: tabs[a][:n] if a in tabs and len(tabs[a]) >= n else None
    disp = [(None, 'adrp\tx8, 0x9000'), (None, 'add\tx8, x8, #0x200'), (None, 'adr\tx10, @c0'), (None, 'ldrb\tw11, [x8, x9]'),
            (None, 'add\tx10, x10, x11, lsl #2'), ('br', 'br\tx10'),
            ('c0', 'mov\tx0, #1'), (None, 'ret'), ('c1', 'mov\tx0, #2'), (None, 'ret')]
    dom = [(None, 'asr\tx9, x1, #4'), (None, 'cmp\tx9, #0x2'), (None, 'b.ls\t@d'), (None, 'mov\tx0, #0'), (None, 'ret'),
           ('d', 'nop')] + disp
    want = {pcof(dom, 0x5000, 'br'): (pcof(dom, 0x5000, 'c0'), pcof(dom, 0x5000, 'c1'))}
    jt_ = lambda rows, rd_=rdw: jump_tables({0x5000: G(0x5000, rows)}, rd_)
    arm('WP1 a bound check in a DOMINATING block resolves (fn_10000dd08: `cmp x9, #5 / b.ls <dispatch>`, in range = TAKEN)',
        jt_(dom), want)
    arm('WP1 ... the index rewritten on the path between the check and the dispatch resolves nothing',
        jt_([(l, 'add\tx9, x9, #1' if l == 'd' else t) for l, t in dom]), {})
    arm('WP1 ... a bound LARGER than the table resolves nothing (short read; or entries past it leave the function)',
        (jt_([(l, 'cmp\tx9, #0x4' if t.startswith('cmp') else t) for l, t in dom]),
         jt_([(l, 'cmp\tx9, #0x4' if t.startswith('cmp') else t) for l, t in dom], lambda a, n: bytes([0, 2, 0, 200, 200])[:n])), ({}, {}))
    arm('WP1 ... a `w` compare does not bound an `x` index (width mismatch: asr wrote all 64 bits of x9)',
        jt_([(l, 'cmp\tw9, #0x2' if t.startswith('cmp') else t) for l, t in dom]), {})
    arm('WP1 ... while the same `w` compare DOES bound a `w9, uxtw` index',
        jt_([(l, 'cmp\tw9, #0x2' if t.startswith('cmp') else 'ldrb\tw11, [x8, w9, uxtw]' if t.startswith('ldrb') else t) for l, t in dom]), want)
    ccm = dom[:2] + [(None, 'ccmp\tx1, #0x0, #2, ls')] + dom[2:]
    arm('WP1 a conditional compare is still a compare: `ccmp` between the `cmp` and its branch drops the bound',
        jt_(ccm), {})
    arm('WP1 a signed condition (`b.le`) proves no unsigned bound', jt_([(l, 'b.le\t@d' if t.startswith('b.ls') else t) for l, t in dom]), {})
    arm('WP1 a second way into the dispatch block that skips the check resolves nothing',
        jt_(dom[:4] + [(None, 'b\t@d')] + dom[5:]), {})
    c9 = [(None, 'ldr\tw9, [x2]'), (None, 'add\tw9, w9, #0x1'), (None, 'cmp\tw9, #0x2'), (None, 'b.hi\t@out'),
          (None, 'mov\tx23, x4'), (None, 'mov\tx21, x3'), (None, 'adrp\tx8, 0x9000'), (None, 'add\tx8, x8, #0x300'),
          (None, 'adr\tx10, @c0'), (None, 'ldrh\tw11, [x8, x9, lsl #1]')] + disp[4:] + [('out', 'mov\tx0, #0'), (None, 'ret')]
    arm('WP1 fn_1000c9f2c: `add w9, w9, #1 / cmp w9, #2 / b.hi`, two movs, then an x-indexed ldrh (a w write zero-extends)',
        jt_(c9), {pcof(c9, 0x5000, 'br'): (pcof(c9, 0x5000, 'c0'), pcof(c9, 0x5000, 'c1'))})
    arm('WP1 ... the same with `add x9, x9, #1` (all 64 bits written): the w compare no longer bounds x9',
        jt_([(l, 'add\tx9, x9, #0x1' if t.startswith('add\tw9') else t) for l, t in c9]), {})
    up = [(None, 'adrp\tx8, 0x9000'), (None, 'add\tx8, x8, #0x200'), (None, 'cmp\tw0, #0x2'), (None, 'b.hi\t@out'),
          (None, 'adr\tx10, @c0'), (None, 'ldrb\tw11, [x8, w0, uxtw]')] + disp[4:] + [('out', 'mov\tx0, #0'), (None, 'ret')]
    arm('WP1 the table `adrp` ABOVE the compare is carried into the dispatch block',
        jt_(up), {pcof(up, 0x5000, 'br'): (pcof(up, 0x5000, 'c0'), pcof(up, 0x5000, 'c1'))})
    arm('WP1 ... an entry register compared as w0 and used as x0 is a width mismatch',
        jt_([(l, 'ldrb\tw11, [x8, x0]' if t.startswith('ldrb') else t) for l, t in up]), {})
    wid = [(None, 'ldrb\tw9, [x0]'), (None, 'adrp\tx8, 0x9000'), (None, 'add\tx8, x8, #0x400')] + disp[2:]
    arm('WP1 no compare: an ldrb index is bounded by its WIDTH, and all 256 entries land in the function',
        jt_(wid), {pcof(wid, 0x5000, 'br'): (pcof(wid, 0x5000, 'c0'), pcof(wid, 0x5000, 'c1'))})
    arm('WP1 ... one of the 256 entries outside the function, or a SIGNED byte index, resolves nothing',
        (jt_(wid, lambda a, n: (bytes([0, 2] * 127) + bytes([0, 200]))[:n] if a == 0x9400 else None),
         jt_([(l, 'ldrsb\tw9, [x0]' if t.startswith('ldrb\tw9') else t) for l, t in wid])), ({}, {}))

    fr = [(None, 'stp\tx29, x30, [sp, #-0x10]!'), (None, 'mov\tx29, sp'), (None, 'cbz\tx2, @tail'), (None, 'asr\tx9, x1, #4'),
          (None, 'cmp\tx9, #0x2'), (None, 'b.hi\t@out')] + disp[:6] + [
          ('c0', 'mov\tx0, #1'), (None, 'b\t@out'), ('c1', 'mov\tx0, #2'), ('out', 'ldp\tx29, x30, [sp], #0x10'), (None, 'ret'),
          ('tail', 'ldr\tx16, [x0]'), (None, 'ldp\tx29, x30, [sp], #0x10'), ('x', 'br\tx16')]
    arm('WP1 an epilogue `ldp x29, x30, [sp], #n; br x16` is an EXIT: the table in the same function still resolves',
        (jt_(fr), sorted(_br_exits([parse_line(l) for l in G(0x5000, fr)]))),
        ({pcof(fr, 0x5000, 'br'): (pcof(fr, 0x5000, 'c0'), pcof(fr, 0x5000, 'c1'))}, [pcof(fr, 0x5000, 'x')]))
    frn = fr[:-2] + fr[-1:]
    arm('WP1 ... the same `br` INSIDE the frame (no x30 reload, sp still lowered) is not an exit and voids the table',
        (jt_(frn), sorted(_br_exits([parse_line(l) for l in G(0x5000, frn)]))), ({}, []))
    sw_ = [(None, 'cbz\tx2, @pro'), (None, 'adr\tx16, @pro'), (None, 'add\tx16, x16, x3'), (None, 'br\tx16'),
           ('pro', 'stp\tx29, x30, [sp, #-0x10]!'), (None, 'bl\t0x9990'), (None, 'ldp\tx29, x30, [sp], #0x10'), (None, 'ret')]
    arm('WP1 a shrink-wrapped `br` BEFORE the prologue (sp at entry, but no x30 reload) is not an exit',
        sorted(_br_exits([parse_line(l) for l in G(0x5000, sw_)])), [])
    thunks = {'vt': [(None, 'ldr\tx8, [x0]'), (None, 'ldr\tx8, [x8, #0x18]'), (None, 'mov\tx1, x8'), ('x', 'br\tx1')],
              'got': [(None, 'adrp\tx16, 0x9000'), (None, 'ldr\tx16, [x16, #0x10]'), ('x', 'br\tx16')],
              'idx': [(None, 'ldr\tx8, [x0]'), (None, 'add\tx8, x8, x1'), ('x', 'br\tx8')],
              'lbl': [(None, 'adr\tx8, @x'), (None, 'ldr\tx8, [x8]'), ('x', 'br\tx8')],
              'reg': [(None, 'adrp\tx8, 0x9000'), (None, 'ldr\tx8, [x8, x1, lsl #3]'), ('x', 'br\tx8')]}
    arm('WP1 frameless thunks: a vtable or GOT slot load is an exit; an indexed, added or label-relative target is not',
        {k: bool(_br_exits([parse_line(l) for l in G(0x5000, v)])) for k, v in thunks.items()},
        {'vt': True, 'got': True, 'idx': False, 'lbl': False, 'reg': False})
    ex = [(None, 'stp\tx29, x30, [sp, #-0x10]!'), (None, 'cbz\tx1, @t'), (None, 'mov\tx9, x2'), (None, 'b\t@r'),
          ('t', 'ldr\tx16, [x0]'), (None, 'ldp\tx29, x30, [sp], #0x10'), (None, 'br\tx16'),
          ('r', 'add\tx0, x9, #1'), (None, 'ldp\tx29, x30, [sp], #0x10'), (None, 'ret')]
    arm('WP1 measure(): an exit `br` has no successors, so x9 (defined on the only real path to its reader) is no live-in',
        (sorted(classify({0x5000: G(0x5000, ex)}, {0x5000})),
         sorted(classify({0x5000: G(0x5000, ex[:5] + ex[6:])}, {0x5000}))),
        ([], [0x5000]))
    fa = [f'{0x1000:x}:\tcmp\tx0, #1', f'{0x1004:x}:\tb.lo\t0x1000']
    fb = [f'{0x1008:x}:\tadd\tx0, x9, #1', f'{0x100c:x}:\tret']
    arm('a function that runs off its end makes the NEXT one full-file (0x1000b5f50 shape)',
        sorted(classify({0x1000: fa, 0x1008: fb}, {0x1000, 0x1008})), [0x1008])
    fc = [f'{0x1000:x}:\tbl\t0x9000']
    arm('... but a final bl is a noreturn call, not a fall-through',
        sorted(classify({0x1000: fc, 0x1004: [f'{0x1004:x}:\tret']}, {0x1000, 0x1004})), [])
    o35 = [f'{0x1000:x}:\tadrp\tx27, 3', f'{0x1004:x}:\tadd\tx27, x27, #0x294', f'{0x1008:x}:\tmov\tx0, x27', f'{0x100c:x}:\tret']
    arm('an outlined helper that SETS x27 and never saves it is off-contract (callmx -Oz: printf got a NULL format)',
        sorted(classify({0x1000: o35}, {0x1000})), [0x1000])
    norm = [f'{0x1000:x}:\tstp\tx28, x27, [sp, #-0x10]!', f'{0x1004:x}:\tmov\tx27, x0', f'{0x1008:x}:\tadd\tx0, x27, #1',
            f'{0x100c:x}:\tldp\tx28, x27, [sp], #0x10', f'{0x1010:x}:\tret']
    arm('... a normal function that SAVES x27 first and restores it stays on-contract',
        sorted(classify({0x1000: norm}, {0x1000})), [])
    o102 = [f'{0x1000:x}:\tldr\tx8, [sp, #0x2f0]', f'{0x1004:x}:\tret']
    o163 = [f'{0x1100:x}:\tmov\tw1, #0x6f', f'{0x1104:x}:\tret']
    mn_ = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(['bl\t0x1000', 'bl\t0x1100', 'blr\tx8', 'ret'])]
    arm('x8 handed back by one helper THROUGH a second helper call to `blr x8` marks the first (callmx -Oz)',
        0x1000 in classify({0x1000: o102, 0x1100: o163, 0x2000: mn_}, {0x1000, 0x1100, 0x2000}), True)
    o163w = [f'{0x1100:x}:\tmov\tx8, #1', f'{0x1104:x}:\tret']
    arm('... but when the second helper REWRITES x8, the first is not blamed',
        0x1000 in classify({0x1000: o102, 0x1100: o163w, 0x2000: mn_}, {0x1000, 0x1100, 0x2000}), False)

    def xs(funcs, nonabi, aliases=None):
        m = xr_summaries(funcs, nonabi, aliases)
        return {a: sorted((r for k, r in enumerate(XR_UNIV) if v >> k & 1), key=XR_UNIV.index) for a, v in m.items()}
    lf = F('mov\tx9, x19', 'add\tx0, x9, #1', 'ret')
    arm('an off-contract leaf names x9 and x19 — and not x0, sp or x30, which never ride @__arm_xr',
        xs({0x1000: lf}, {0x1000}), {0x1000: ['x9', 'x19']})
    cmpf = F('cmp\tx0, #1', 'cset\tw0, eq', 'ret')
    arm('a function that sets or reads the flags names nzcv', xs({0x1000: cmpf}, {0x1000})[0x1000], ['nzcv'])
    up = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(['mov\tx23, x0', 'bl\t0x1000', 'ret'])]
    got = xs({0x1000: lf, 0x2000: up}, {0x1000, 0x2000})[0x2000]
    arm('a call to an off-contract callee adds that callee\'s summary and the argument registers, not the whole file',
        (set(got) >= {'x9', 'x19', 'x23', 'x1', 'x7', 'v1', 'v7'}, 'x24' in got, 'v8' in got, 'nzcv' in got), (True, False, False, False))
    oc = [f'{0x2000 + 4 * i:x}:\t{l}' for i, l in enumerate(['mov\tx23, x0', 'bl\t0x3000', 'ret'])]
    got = xs({0x2000: oc}, {0x2000})[0x2000]
    arm('a call under the contract names XR_ABI_IN + XR_ABI_OUT (x8, x20-x22, x1-x3, v1-v3), not x19 or v8',
        ({'x8', 'x20', 'x21', 'x22', 'x2', 'x3', 'v3'} <= set(got), 'x19' in got, 'v8' in got), (True, False, False))
    arm('an indirect tail branch (`br`) has no summary: it hands the whole file back after the dispatch',
        xs({0x1000: F('ldr\tx2, [x0]', 'br\tx2')}, {0x1000}), {})
    arm('a caller of a full-file callee is full itself (the summary must cover everything the callee moves)',
        xs({0x1000: F('br\tx2'), 0x2000: [f'{0x2000:x}:\tbl\t0x1000', f'{0x2004:x}:\tret']}, {0x1000, 0x2000}), {})
    rec_a = [f'{0x1000:x}:\tmov\tx19, x0', f'{0x1004:x}:\tbl\t0x2000', f'{0x1008:x}:\tret']
    rec_b = [f'{0x2000:x}:\tmov\tx24, x0', f'{0x2004:x}:\tbl\t0x1000', f'{0x2008:x}:\tret']
    got = xs({0x1000: rec_a, 0x2000: rec_b}, {0x1000, 0x2000})
    arm('mutual recursion is a fixpoint: both summaries hold x19 AND x24, and it terminates',
        ({'x19', 'x24'} <= set(got.get(0x1000, ())), {'x19', 'x24'} <= set(got.get(0x2000, ()))), (True, True))
    arm('a tail branch to an off-contract function takes its summary (the callee returns for us)',
        'x19' in xs({0x1000: lf, 0x2000: [f'{0x2000:x}:\tmov\tx3, x0', f'{0x2004:x}:\tb\t0x1000']}, {0x1000, 0x2000})[0x2000], True)
    arm('running off the end into an off-contract successor takes its summary too',
        'x19' in xs({0x1000: lf, 0x0ffc: [f'{0x0ffc:x}:\tmov\tx3, x0']}, {0x1000, 0x0ffc})[0x0ffc], True)
    arm('`blr x16` (a GOT call: maybe objc_retain_x19) names every x register',
        'x28' in xs({0x1000: F('adrp\tx16, 1', 'ldr\tx16, [x16, #0x8]', 'blr\tx16', 'ret')}, {0x1000})[0x1000], True)

    def G(base, *ls): return [f'{base + 4 * i:x}:\t{l}' for i, l in enumerate(ls)]
    def ec(funcs, **kw):
        r = ec_summaries(funcs, set(funcs), **kw)
        return {a: (ec_regs(i), ec_regs(o)) for a, (i, o) in r.items()}
    g_ = G(0x1000, 'add\tx9, x10, #1', 'ret')
    f_ = G(0x2000, 'mov\tx10, x0', 'bl\t0x1000', 'mov\tx0, x9', 'ret')
    r_ = ec({0x1000: g_, 0x2000: f_})
    arm('WP2 an outlined helper\'s In holds what it reads (x10) and its Out exactly what its caller reads after it (x9)',
        ('x10' in r_[0x1000][0], r_[0x1000][1], 'x10' in r_[0x2000][0]), (True, ['x9'], False))
    f2 = G(0x2000, 'bl\t0x1000', 'mov\tx0, x9', 'ret')
    r_ = ec({0x1000: g_, 0x2000: f2})
    arm('WP2 a caller that does not set x10 before `bl` READS x10 itself (measure() let a call read nothing)',
        'x10' in r_[0x2000][0], True)
    h_ = G(0x1000, 'mov\tx27, #1', 'ret')
    k_ = G(0x2000, 'bl\t0x1000', 'mov\tx0, x27', 'ret')
    k2 = G(0x2000, 'stp\tx28, x27, [sp, #-0x10]!', 'bl\t0x1000', 'ldp\tx28, x27, [sp], #0x10', 'ret')
    arm('WP2 a callee-saved write is in Out when the caller reads it after the call; not when the caller restores it first',
        ('x27' in ec({0x1000: h_, 0x2000: k_})[0x1000][1], 'x27' in ec({0x1000: h_, 0x2000: k2})[0x1000][1]), (True, False))
    arm('WP2 ... and a callee-saved register a caller does not touch is live at its exit: demanded of a function that clobbers it',
        'x27' in ec({0x1000: h_, 0x2000: G(0x2000, 'mov\tx1, x0', 'bl\t0x1000', 'ret')})[0x1000][1], True)
    t_ = G(0x2000, 'mov\tx10, x0', 'b\t0x1000')
    r_ = ec({0x1000: g_, 0x2000: t_, 0x3000: G(0x3000, 'bl\t0x2000', 'mov\tx0, x9', 'ret')})
    arm('WP2 a TAIL edge passes the grand-caller\'s demand through: x9 read after `bl` of the tail-caller is demanded of g',
        ('x9' in r_[0x1000][1], 'x9' in r_[0x2000][1]), (True, True))
    nr_ = G(0x1000, 'brk\t#0x1')
    q_ = G(0x2000, 'cbz\tx0, 0x2008', 'bl\t0x1000', 'ret')
    arm('WP2 a call that never returns leaves nothing live after it (the assert-fail path reads no x19)',
        'x19' in ec({0x1000: nr_, 0x2000: q_})[0x2000][0], False)
    u_ = G(0x1000, 'mov\tx9, x0', 'br\tx9')
    arm('WP2 an unbounded `br` is bounded, not TOP: live = every block + the exit set + the call set',
        (0x1000 in ec({0x1000: u_}), 'x0' in ec({0x1000: u_}).get(0x1000, ([], []))[0]), (True, True))
    arm('WP2 a Swift async entry is TOP, and TOP climbs every edge into it (its caller keeps the whole file)',
        sorted(ec({0x1000: g_, 0x2000: f_}, async_fns={0x1000})), [])
    arm('WP2 a listing whose pcs are not increasing is TOP (proves nothing)',
        ec({0x1000: ['1004:\tret', '1000:\tnop']}), {})
    nat = G(0x1000, 'stp\tx29, x30, [sp, #-0x10]!', 'bl\t0x9000', 'ldp\tx29, x30, [sp], #0x10', 'ret')
    r_ = ec({0x1000: nat, 0x2000: G(0x2000, 'bl\t0x1000', 'fmov\td0, d8', 'mov\tx0, x19', 'ret')})
    arm('WP2 a native call does NOT change x19 or d8 (AAPCS keeps them): a caller reading them after does not make them Out',
        [r for r in r_[0x1000][1] if r in ('x19', 'v8')], [])
    hw = G(0x3000, 'mov\tx9, #7', 'ret')
    cc = G(0x2000, 'bl\t0x1000', 'bl\t0x3000', 'mov\tx0, x9', 'ret')
    r_ = ec({0x1000: nat, 0x2000: cc, 0x3000: hw})
    arm('WP2 NO SNOWBALL: x9 read after a helper that always writes it is not live before that helper, so the native-'
        'calling function before it is not asked for x9 and the caller does not read x9 itself',
        ('x9' in r_[0x3000][1], 'x9' in r_[0x3000][0], 'x9' in r_[0x1000][1], 'x9' in r_[0x2000][0]), (True, False, False, False))
    rep = {}; ec_summaries({0x1000: g_, 0x2000: f2}, {0x1000, 0x2000}, nonabi={0x1000}, report=rep)
    arm('WP2 the report splits today\'s off-contract set: g exact, f2 newly exact (it reads x10 through the call)',
        (rep['nonabi_exact'], rep['new_exact'], rep['top']), (1, 1, 0))
    print(f'abi_scan selftest: {fails} failed')
    return fails


if __name__ == '__main__':
    if '--selftest' in sys.argv: sys.exit(1 if selftest() else 0)
    print(__doc__)
