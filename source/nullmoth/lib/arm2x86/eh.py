#!/usr/bin/env python3
''
import struct
import sys

OMIT = 0xff


def uleb(b, p):
    r = s = 0
    while True:
        c = b[p]; p += 1; r |= (c & 0x7f) << s; s += 7
        if not c & 0x80: return r, p


def sleb(b, p):
    r = s = 0
    while True:
        c = b[p]; p += 1; r |= (c & 0x7f) << s; s += 7
        if not c & 0x80:
            if c & 0x40: r -= 1 << s
            return r, p


def enc_size(enc):
    f = enc & 0x0f
    return {0x00: 8, 0x02: 2, 0x03: 4, 0x04: 8, 0x0a: 2, 0x0b: 4, 0x0c: 8}.get(f)


def read_enc(b, p, enc, addr_of_p):
    ''
    f, app = enc & 0x0f, enc & 0x70
    if f == 0x01: v, q = uleb(b, p)
    elif f == 0x09: v, q = sleb(b, p)
    else:
        n = enc_size(enc)
        if n is None: raise ValueError(f'LSDA encoding 0x{enc:02x} not handled')
        fmt = {(2, 0): '<H', (4, 0): '<I', (8, 0): '<Q', (2, 1): '<h', (4, 1): '<i', (8, 1): '<q'}[(n, 1 if f >= 0x09 else 0)]
        v = struct.unpack_from(fmt, b, p)[0]; q = p + n
    if app == 0x10 and v != 0: v += addr_of_p
    elif app not in (0x00, 0x10): raise ValueError(f'LSDA application 0x{app:02x} not handled')
    return v, q


def parse_lsda(read, lsda, fstart):
    ''





    last = None
    for size in (4096, 1 << 16, 1 << 20):
        try:
            return _parse_lsda(read, read(lsda, size), lsda, fstart)
        except (IndexError, struct.error) as e:
            last = e
    raise ValueError(f'LSDA at {lsda:#x}: unparsable even with a 1 MB window ({last!r})')


def _parse_lsda(read, b, lsda, fstart):
    p = 0
    lpenc = b[p]; p += 1
    lpstart = fstart
    if lpenc != OMIT: lpstart, p = read_enc(b, p, lpenc, lsda + p)
    ttenc = b[p]; p += 1
    ttbase = None
    if ttenc != OMIT:
        off, p = uleb(b, p); ttbase = lsda + p + off
    csenc = b[p]; p += 1
    cslen, p = uleb(b, p)
    cs_end = p + cslen
    sites = []
    while p < cs_end:
        st, p = read_enc(b, p, csenc, lsda + p)
        ln, p = read_enc(b, p, csenc, lsda + p)
        lp, p = read_enc(b, p, csenc, lsda + p)
        act, p = uleb(b, p)
        sites.append((fstart + st, fstart + st + ln, (lpstart + lp) if lp else 0, act))
    actbase = cs_end
    out = []
    for st, en, lp, act in sites:
        chain = []
        if act:
            q = actbase + act - 1
            seen = 0
            while True:
                filt, q2 = sleb(b, q)
                nxt_at = q2
                nxt, q3 = sleb(b, q2)
                if filt > 0:
                    if ttbase is None: raise ValueError('catch clause with no type table')
                    n = enc_size(ttenc)
                    ea = ttbase - filt * n
                    eb = read(ea, n)
                    v, _ = read_enc(eb, 0, ttenc & 0x7f, ea)
                    chain.append((filt, v if v else None, bool(ttenc & 0x80)))
                elif filt == 0:
                    chain.append((0, None, False))
                else:


                    if ttbase is None: raise ValueError('exception specification with no type table')
                    n = enc_size(ttenc); sb = read(ttbase - filt - 1, 256); sp_ = 0; spec = []
                    while True:
                        ix, sp_ = uleb(sb, sp_)
                        if not ix: break
                        ea = ttbase - ix * n; v, _ = read_enc(read(ea, n), 0, ttenc & 0x7f, ea); spec.append(v if v else None)
                    chain.append((filt, tuple(spec), bool(ttenc & 0x80)))
                if not nxt: break
                q = nxt_at + nxt
                seen += 1
                if seen > 64: raise ValueError('LSDA action chain does not end')
        out.append((st, en, lp, chain))
    return out


def selftest():
    fails = 0
    def arm(name, got, want):
        nonlocal fails
        ok = got == want; fails += not ok
        print(f'  {"ok  " if ok else "FAIL"} {name}: got {got!r}' + ('' if ok else f', want {want!r}'))




    lsda = 0x5000
    cs = bytes([0x10, 0x08, 0x40, 0x01, 0x20, 0x04, 0x00, 0x00])
    actions = bytes([0x01, 0x01, 0x00, 0x00])
    head_wo_tt = bytes([0xff, 0x9b])

    body = bytes([0x01, len(cs)]) + cs + actions
    tt_entry_at_rel = 2 + 1 + len(body)
    ttoff = len(body) + 4
    ttbase_rel = 3 + ttoff
    entry_rel = ttbase_rel - 4
    blob = bytearray(head_wo_tt + bytes([ttoff]) + body)
    while len(blob) < entry_rel: blob.append(0)
    blob += struct.pack('<i', 0x9000 - (lsda + entry_rel))
    mem = {lsda + i: v for i, v in enumerate(blob)}
    read = lambda a, n: bytes(mem.get(a + i, 0) for i in range(n))
    sites = parse_lsda(read, lsda, 0x1000)
    arm('two call sites, absolute ranges', [(hex(s), hex(e)) for s, e, _, _ in sites], [('0x1010', '0x1018'), ('0x1020', '0x1024')])
    arm('the first site lands at fstart + 0x40', hex(sites[0][2]), '0x1040')
    arm('the second site has NO landing pad', sites[1][2], 0)
    arm('action chain = catch type #1 (GOT slot 0x9000, indirect) then cleanup', sites[0][3], [(1, 0x9000, True), (0, None, False)])
    try:
        read_enc(b'\x00' * 8, 0, 0x50, 0); arm('an unknown encoding is REFUSED', False, True)
    except ValueError:
        arm('an unknown encoding is REFUSED', True, True)
    print(f'eh selftest: {fails} failed')
    return fails


if __name__ == '__main__':
    if '--selftest' in sys.argv: sys.exit(1 if selftest() else 0)
    print(__doc__)
