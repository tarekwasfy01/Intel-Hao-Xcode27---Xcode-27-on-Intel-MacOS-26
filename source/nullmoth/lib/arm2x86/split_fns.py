#!/usr/bin/env python3
''
import re


def _starts(path):
    try:
        return sorted(int(l, 16) for l in open(path) if re.fullmatch(r'[0-9a-f]{8,}\s*', l))
    except OSError:
        return []


_BRANCH = re.compile(r'b|bl|b\.\w+|cbn?z|tbn?z')


def _trim_pool(sg):
    ''

    cut = next((i for i, (_, l) in enumerate(sg) if '<unknown>' in l), None)
    if cut is None or cut == 0:
        return None
    head = sg[:cut]
    hi = head[-1][0]
    for _, l in head:
        f = l.split()
        if len(f) < 3 or not _BRANCH.fullmatch(f[1]):







            continue
        t = re.search(r'\s0x([0-9a-f]+)', l)
        if t and hi < int(t.group(1), 16) <= sg[-1][0]:
            return None
    return head


def split(path, starts_path='fnstarts.txt'):
    ''
    labels, rows = {}, []
    for ln in open(path):
        m = re.match(r'^([0-9a-f]{8,}) <(.+)>:', ln)
        if m:
            labels[int(m.group(1), 16)] = m.group(2); continue
        m = re.match(r'^([0-9a-f]+):\s', ln.strip())
        if m: rows.append((int(m.group(1), 16), ln.rstrip()))

    bounds = _starts(starts_path)
    src = f'LC_FUNCTION_STARTS ({len(bounds)})' if bounds else f'symbols ({len(labels)})'
    if not bounds:
        bounds = sorted(labels)

    segs, cur, idx = [], [], 0
    bset = set(bounds)
    for addr, ln in rows:
        if addr in bset and cur:
            segs.append(cur); cur = []
        cur.append((addr, ln))
    if cur: segs.append(cur)

    out, data_segs, data_lines = [], 0, 0
    pool_segs, pool_lines = 0, 0
    for sg in segs:
        a0 = sg[0][0]
        if any('<unknown>' in l for _, l in sg):











            head = _trim_pool(sg)
            if head is None:
                data_segs += 1; data_lines += len(sg); continue
            data_segs += 0; pool_segs += 1; pool_lines += len(sg) - len(head)
            sg = head









        if all(re.match(r'^\s*[0-9a-f]+:\s+udf\b', l) for _, l in sg):
            data_segs += 1; data_lines += len(sg); continue
        out.append((labels.get(a0, f'sub_{a0:x}'), [l for _, l in sg]))

    rep = (f'split by {src}: {len(out)} code segments'
           + (f', {data_segs} DATA segment(s) excluded ({data_lines} lines)'
              if data_segs else ', no data segments')
           + (f', {pool_segs} function(s) had a trailing literal pool trimmed ({pool_lines} lines)'
              if pool_segs else ''))
    return out, rep
