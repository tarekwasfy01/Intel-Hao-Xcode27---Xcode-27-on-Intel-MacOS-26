#!/usr/bin/env python3
''
import json, os, re, struct, subprocess, sys, time
from concurrent.futures import ProcessPoolExecutor
import split_fns
import abi_scan
import arm2x86
from callee_effect import outer_async_effect
import xlat

S = os.path.dirname(os.path.abspath(__file__))
LLVM = xlat.LLVM
sh = xlat.sh
LC_SEGMENT_64, LC_LOAD_DYLIB, LC_ID_DYLIB, LC_LOAD_WEAK_DYLIB, LC_RPATH, LC_MAIN, LC_REEXPORT_DYLIB = \
    0x19, 0xC, 0xD, 0x80000018, 0x8000001C, 0x80000028, 0x8000001F
ABI_RET = '{ i64, <2 x i64> }'


def macho(path):
    ''
    with open(path, 'rb') as handle:
        b = handle.read(1 << 20)
    magic, cpu, _, ftype, ncmds = struct.unpack_from('<IIIII', b, 0)
    if magic != 0xFEEDFACF or cpu != 0x0100000C: raise SystemExit(f'{path}: not a thin arm64 Mach-O')
    o, m = 32, {'segs': [], 'sects': {}, 'deps': [], 'rpaths': [], 'id': None, 'entryoff': None, 'filetype': ftype, 'platform': None, 'segprot': {}}
    for _ in range(ncmds):
        cmd, sz = struct.unpack_from('<II', b, o)
        if cmd == LC_SEGMENT_64:
            name = b[o + 8:o + 24].split(b'\0')[0].decode()
            vm, vsz, foff, fsz = struct.unpack_from('<QQQQ', b, o + 24)
            m['segs'].append((name, vm, vsz, foff, fsz))
            m['segprot'][vm] = struct.unpack_from('<I', b, o + 60)[0]
            for k in range(struct.unpack_from('<I', b, o + 64)[0]):
                so = o + 72 + k * 80
                sect = b[so:so + 16].split(b'\0')[0].decode(); seg = b[so + 16:so + 32].split(b'\0')[0].decode()
                addr, size = struct.unpack_from('<QQ', b, so + 32); off = struct.unpack_from('<I', b, so + 48)[0]
                m['sects'][(seg, sect)] = (addr, size, off)
        elif cmd in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB, LC_ID_DYLIB, LC_RPATH):
            so = struct.unpack_from('<I', b, o + 8)[0]
            s = b[o + so:o + sz].split(b'\0')[0].decode()
            if cmd == LC_ID_DYLIB: m['id'] = s
            elif cmd == LC_RPATH: m['rpaths'].append(s)
            else: m['deps'].append(s)
        elif cmd == LC_MAIN:
            m['entryoff'] = struct.unpack_from('<Q', b, o + 8)[0]
        elif cmd == 0x32:
            m['platform'], _mo, _sd = struct.unpack_from('<III', b, o + 8)
            m['minos'], m['sdk'] = (f'{v >> 16}.{(v >> 8) & 255}.{v & 255}' for v in (_mo, _sd))
        o += sz
    segs = [s for s in m['segs'] if s[0] != '__PAGEZERO']
    m['lo'] = min(s[1] for s in segs if s[0] != '__LINKEDIT')
    m['hi'] = max(s[1] + s[2] for s in segs)
    return m


def image_jump_tables(images, funcs):
    ''
    files = {}
    def read(address, length):
        if address < 0 or length <= 0 or address + length > 1 << 64:
            return None
        matches = []
        for image in images:
            metadata = image['m']
            for _, vm, _, offset, size in metadata['segs']:
                if size and vm <= address and address + length <= vm + size:
                    protection = metadata.get('segprot', {}).get(vm)
                    matches.append((image['path'], offset + address - vm, protection))
        if len(matches) != 1:
            return None
        path, offset, protection = matches[0]
        if protection is None or not protection & 1 or protection & 2:
            return None
        try:
            if path not in files:
                files[path] = open(path, 'rb')
            handle = files[path]
            handle.seek(offset)
            data = handle.read(length)
            return data if len(data) == length else None
        except OSError:
            return None
    try:
        return abi_scan.jump_tables(funcs, read)
    finally:
        for handle in files.values():
            handle.close()


def thin_arm64(path, out):
    archs = sh('lipo', '-archs', path).split()





    with open(path, 'rb') as _f: _magic = _f.read(4)
    _is_fat = _magic in (b'\xca\xfe\xba\xbe', b'\xbe\xba\xfe\xca')
    if not _is_fat and archs in (['arm64'], ['arm64e']): return path


    a = 'arm64' if 'arm64' in archs else 'arm64e' if 'arm64e' in archs else None
    if a is None: raise SystemExit(f'{path}: no arm64 slice ({archs})')
    subprocess.run(['lipo', '-thin', a, path, '-output', out], check=True); return out


def resolve_dep(dep, loader_dir, exe_dir, rpaths):
    for pre, base in (('@executable_path/', exe_dir), ('@loader_path/', loader_dir)):
        if dep.startswith(pre): return os.path.normpath(os.path.join(base, dep[len(pre):]))
    if dep.startswith('@rpath/'):
        for rp in rpaths:
            for pre, base in (('@executable_path', exe_dir), ('@loader_path', loader_dir)):
                if rp.startswith(pre):
                    cand = os.path.normpath(os.path.join(base + rp[len(pre):], dep[len('@rpath/'):]))
                    if os.path.exists(cand): return cand
    return None


def section_bytes(path, m, seg, sect):
    if (seg, sect) not in m['sects']: return b''
    addr, size, off = m['sects'][(seg, sect)]
    if not off: return b''
    with open(path, 'rb') as f:
        f.seek(off); return f.read(size)


STRIP = re.compile(r' <[^>]*>')






OBJDFLAG = r'(?:\s*\((?:weak_import|weak_def|weak)\))?\s*$'
FIXROW = re.compile(r'\s+\S+\s+\S+\s+0x([0-9A-Fa-f]+)\s+(rebase|auth-rebase|bind|auth-bind|weak-bind|lazy-bind)\s+(\S+)'
                    r'(?:\s*\+\s*(0x[0-9A-Fa-f]+|\d+))?(?:\s*\[[^\]]*\])*'
                    r'(?:\s*\(div=[^)]*\))?\s*$')



SUBST = {'/usr/lib/libc++.1.dylib': os.path.join(S, 'vendor', 'libc++.1.0.dylib')}
if os.environ.get('ARM2X86_LAUNCHSERVICES_SUPPORT'):
    SUBST['/usr/lib/libLaunchServicesSupport.dylib'] = os.environ['ARM2X86_LAUNCHSERVICES_SUPPORT']


def x86_asm_names(names):
    ''
    import tempfile
    names, dropped = sorted(names), []
    for _round in range(4):
        src = open(os.path.join(S, 'sigdb_umbrella.c')).read() + '\n' + ''.join(
            f'void *__arm2x86_ref_{i} = (void *)&{n};\n' for i, n in enumerate(names))
        with tempfile.TemporaryDirectory() as td:
            open(os.path.join(td, 'r.m'), 'w').write(src)
            r = subprocess.run(['xcrun', 'clang', '-arch', 'x86_64', '-mmacosx-version-min=15.0', '-w', '-ferror-limit=0', '-S',
                                '-o', '-', '-x', 'objective-c', os.path.join(td, 'r.m')], capture_output=True, text=True)
        if not r.returncode: break
        bad = set(re.findall(r"undeclared identifier '([^']+)'", r.stderr))





        bad |= set(re.findall(r"'([^']+)' is unavailable", r.stderr))
        if not bad: raise SystemExit(f'x86_asm_names: the reference file did not compile: {r.stderr[:600]}')
        dropped += sorted(bad); names = [n for n in names if n not in bad]
    else:
        raise SystemExit(f'x86_asm_names: still failing after dropping {len(dropped)} names')
    if dropped: print(f'asm names: {len(dropped)} sigdb names not declared by the umbrella, kept as-is: {dropped[:8]}')
    got = dict(re.findall(r'^___arm2x86_ref_(\d+):\s*\n\s*\.quad\s+_(\S+)', r.stdout, re.M))
    if len(got) != len(names): raise SystemExit(f'x86_asm_names: {len(got)} symbols read back for {len(names)} names')


    return {n: n + '$INODE64' for i, n in enumerate(names) if '$INODE64' in got[str(i)]}


def ctor_dtor(d):
    ''
    depth, cut = 0, None
    for i, ch in enumerate(d):
        if ch == '(' and depth == 0: cut = i; break
        if ch in '<(': depth += 1
        elif ch in '>)': depth -= 1
    if cut is None: return False
    parts, depth, cur, i, name = [], 0, '', 0, d[:cut]
    while i < len(name):
        ch = name[i]
        if ch == '<': depth += 1
        elif ch == '>': depth -= 1
        if depth == 0 and name.startswith('::', i): parts.append(cur); cur = ''; i += 2; continue
        cur += ch; i += 1
    parts.append(cur)
    if len(parts) < 2: return False
    base = lambda s: re.sub(r'\[abi:[^\]]*\]', '', s.split('<')[0]).strip()
    last, cls = base(parts[-1]), base(parts[-2])
    return bool(cls) and (last == cls or last == '~' + cls)


def eh_extract(path, m):
    ''
    import eh
    txt = sh(xlat.OBJDUMP, 'llvm-objdump', '--macho', '--unwind-info', path)
    lo = m['lo']
    pers = {int(i): int(v, 16) + lo for i, v in re.findall(r'personality\[(\d+)\]: 0x([0-9a-f]+)', txt)}
    enc = {int(f, 16) + lo: int(e, 16) for f, e in re.findall(r'function offset=0x([0-9a-f]+), encoding(?:\[\d+\])?=0x([0-9a-f]+)', txt)}
    lsda = {}
    sec = txt.split('LSDA descriptors:')[1].split('Second level indices:')[0] if 'LSDA descriptors:' in txt else ''
    for f, l in re.findall(r'function offset=0x([0-9a-f]+), LSDA offset=0x([0-9a-f]+)', sec):
        lsda[int(f, 16) + lo] = int(l, 16) + lo
    segs = [s for s in m['segs'] if s[4]]
    fh = open(path, 'rb')
    def read(a, n):
        for _, vm, _, foff, fsz in segs:
            if vm <= a < vm + fsz:
                fh.seek(foff + a - vm); b = fh.read(min(n, vm + fsz - a)); return b + bytes(n - len(b))
        raise ValueError(f'LSDA read at 0x{a:x} outside the file')
    out, dwarf = {}, 0
    for f, l in lsda.items():
        e = enc.get(f, 0)
        pi = (e >> 28) & 3
        if not pi: raise SystemExit(f'{path}: function 0x{f:x} has an LSDA and no personality')
        out[f] = (pers[pi], eh.parse_lsda(read, l, f))
    for f, e in enc.items():
        if (e & 0x0f000000) == 0x03000000 and (e >> 28) & 3: dwarf += 1
    fh.close()
    m['eh_dwarf'] = dwarf
    return out


CPG_BASE = 0xFFFFFC000


def commpage_gate(images):
    ''
    src = os.path.join(S, 'shim_comp.c')
    txt = open(src).read()
    b, e = txt.find('/* CPG_TABLE_BEGIN'), txt.find('/* CPG_TABLE_END')
    if b < 0 or e < 0 or e < b:
        raise SystemExit(f'{src}: CPG_TABLE markers missing — cannot tell which commpage offsets the shim fills')
    known = {int(mo.group(1), 16) for mo in
             (re.match(r'\s*\{\s*(0x[0-9a-fA-F]+)\s*,', ln) for ln in txt[b:e].splitlines()) if mo}
    hits, cmpd, bad = {}, {}, []
    for img in images:
        lines = open(os.path.join(img['dir'], 'full.txt')).read().splitlines()
        fn = img['name']
        for i, ln in enumerate(lines):
            if ln.rstrip().endswith('>:'):
                fn = ln.strip().rstrip(':'); continue






            mb = re.search(r'\b(?:mov|orr)\s+(x\d+),(?:\s*xzr,)?\s*#(0x[0-9a-fA-F]+)', ln)
            base = int(mb.group(2), 16) if mb else None
            if base is None or not (0xFFFFF0000 <= base <= 0xFFFFFFFFF):



                ins = ln.split(':', 1)[1] if re.match(r'\s*[0-9a-f]+:', ln) else ln
                if 'fffffc' in ins and re.search(r'\b(ld|st)r?[bhsw]?\b.*\[', ins): bad.append((fn, ln.strip()))
                continue
            reg, addr = mb.group(1), base
            built = 0
            for j, nx in enumerate(lines[i + 1:i + 6]):
                mk = re.search(r'\bmovk\s+' + reg + r',\s*#(0x[0-9a-fA-F]+)', nx)
                if mk: addr = (addr & ~0xFFFF) | int(mk.group(1), 16); built = j + 1; break
                ma = re.search(r'\badd\s+' + reg + r',\s*' + reg + r',\s*#(0x[0-9a-fA-F]+)', nx)
                if ma: addr = addr + int(ma.group(1), 16); built = j + 1; break
            off = addr - CPG_BASE
            if off < 0 or off >= 0x4000: bad.append((fn, ln.strip())); continue







            win, operand = [], False
            for w in lines[i + 1 + built:i + 10 + built]:
                body = w.split(':', 1)[1] if re.match(r'\s*[0-9a-f]+:', w) else w
                dst = re.match(r'\s*[a-z.0-9]+\s+([xw]\d+)\b', body)
                if dst and dst.group(1)[1:] == reg[1:] and not re.match(r'\s*(?:st|cmp|cmn|tst|ccmp)', body):
                    srcs = re.findall(r'\b[xw](\d+)\b', body.split(',', 1)[1] if ',' in body else '')
                    if re.match(r'\s*(?:add|sub|and|orr|eor)\s', body) and reg[1:] in srcs and any(x != reg[1:] for x in srcs):
                        operand = True
                    win.append(w); break
                win.append(w)
            if operand and not any(re.search(r'\b(?:ld|st)\w*\s+\w+,\s*\[' + reg + r'\b', w) for w in win[:-1]):
                cmpd.setdefault(off, set()).add(fn); continue
            deref = any(re.search(r'\b(?:ld|st)\w*\s+\w+,\s*\[' + reg + r'\b', w) for w in win)


            compared = any(re.search(r'\b(?:cmp|cmn|subs|ccmp|ccmn|tst|bics|ands|adds)\b.*\b' + reg + r'\b', w) for w in win)
            if deref:                     hits.setdefault(off, set()).add(fn)
            elif compared:                cmpd.setdefault(off, set()).add(fn)
            else:                         hits.setdefault(off, set()).add(fn)
    if hits:
        print('commpage: reads ' + ', '.join(
            f'+{o:#05x} ({len(hits[o])} site{"" if len(hits[o]) == 1 else "s"})' for o in sorted(hits)))
    if cmpd:
        print('commpage: ' + ', '.join(f'+{o:#05x}' for o in sorted(cmpd))
              + ' used as a sentinel to compare against, never dereferenced — allowed, nothing to publish')
    unknown = sorted(o for o in hits if o not in known)
    if unknown or bad:
        for o in unknown:
            print(f'  +{o:#05x} is NOT filled by CPG_TABLE in shim_comp.c — read by: '
                  + ', '.join(sorted(hits[o])[:4]))
        for fn, ln in bad[:8]:
            print(f'  commpage address this scan cannot decode, in {fn}: {ln}')
        raise SystemExit('commpage: a read the shim does not fill would return a SILENT ZERO — measure the '
                         'value on a real arm64 Mac and add it to CPG_TABLE in shim_comp.c')


def analyze(img):
    ''
    path, m, out = img['path'], img['m'], img['dir']
    os.makedirs(out, exist_ok=True)
    dis = os.path.join(out, 'full.txt')

    import hashlib
    dkey = hashlib.sha256(open(path, 'rb').read() + STRIP.pattern.encode()).hexdigest()
    dstamp = dis + '.sha'
    cached = os.path.exists(dis) and os.path.exists(dstamp) and open(dstamp).read().strip() == dkey
    if not cached:
      with open(dis + '.tmp', 'w') as f:
        for ln in sh(xlat.OBJDUMP, 'llvm-objdump', '-d', '--no-show-raw-insn', '--section=__text', path).splitlines():


            f.write((ln if ln.rstrip().endswith('>:') else STRIP.sub('', ln)) + '\n')
      os.replace(dis + '.tmp', dis); open(dstamp, 'w').write(dkey)


    left = sum(1 for ln in open(dis) if '<' in ln.replace('<unknown>', '') and not ln.rstrip().endswith('>:'))
    if left: raise SystemExit(f'{path}: {left} instruction lines still carry a <symbol> annotation')



    st = re.findall(r'^([0-9a-fA-F]{8,})$', sh(xlat.OBJDUMP, 'llvm-objdump', '--macho', '--function-starts=addrs', path), re.M)
    if not st:








        tsec = m['sects'].get(('__TEXT', '__text'))
        if not tsec: raise SystemExit(f'{path}: no function starts (LC_FUNCTION_STARTS) and no __TEXT,__text')
        tlo, tsz = tsec[0], tsec[1]
        if m['entryoff'] is None: raise SystemExit(f'{path}: no function starts (LC_FUNCTION_STARTS) and no LC_MAIN')
        rec = {m['lo'] + m['entryoff']}
        for a_ in re.findall(r'^\s*[0-9a-f]+:\s+bl\s+0x([0-9a-f]+)', open(dis).read(), re.M):
            v = int(a_, 16)
            if tlo <= v < tlo + tsz: rec.add(v)

        _arch = 'arm64e' if 'arm64e' in sh('lipo', '-archs', path).split() else 'arm64'
        for ln in sh('nm', '-arch', _arch, '-n', path).splitlines():
            mnm = re.match(r'^([0-9a-f]{8,})\s+[tT]\s', ln)
            if mnm and tlo <= int(mnm.group(1), 16) < tlo + tsz: rec.add(int(mnm.group(1), 16))
        if not rec: raise SystemExit(f'{path}: no function starts (LC_FUNCTION_STARTS) and none could be recovered')
        st = [f'{v:x}' for v in sorted(rec)]
        print(f'starts: {path} has NO LC_FUNCTION_STARTS — {len(st)} recovered from LC_MAIN + bl targets in __text')
    starts = os.path.join(out, 'starts.txt')
    open(starts, 'w').write(''.join(f'{int(a, 16):016x}\n' for a in st))
    fsegs, rep = split_fns.split(dis, starts)
    img['fsegs'] = fsegs; img['nfn'] = len(fsegs)
    img['eh'] = eh_extract(path, m)
    stub_slot, stub_lines, cur = {}, {}, None






    sd = ''
    for sec in ('__stubs', '__auth_stubs'):
        try: sd += sh(xlat.OBJDUMP, 'llvm-objdump', '-d', '--no-show-raw-insn', f'--section={sec}', path) + '\n'
        except subprocess.CalledProcessError: pass
    for ln in sd.splitlines():
        ln = STRIP.sub('', ln)
        mm = re.match(r'\s*([0-9a-f]+):\s+(\w+)\s*(.*)', ln)
        if not mm: continue
        a, op, rest = int(mm.group(1), 16), mm.group(2), mm.group(3)
        if op == 'adrp':
            cur = [a, int(re.search(r'0x([0-9a-f]+)', rest).group(1), 16)]; stub_lines[a] = [ln]
        elif op == 'nop':



            cur = [a, None]; stub_lines[a] = [ln]
        elif op == 'add' and cur and cur[1] is not None:

            imm = re.search(r'#(0x[0-9a-f]+|\d+)\s*$', rest.strip())
            if not imm: raise SystemExit(f'{path}: stub at 0x{cur[0]:x} has an unexpected add: {ln.strip()}')
            cur[1] += int(imm.group(1), 0); stub_lines[cur[0]].append(ln)
        elif op == 'ldr' and cur:
            if cur[1] is None:
                lit = re.match(r'x16,\s*0x([0-9a-f]+)\s*$', rest.strip())
                if not lit: raise SystemExit(f'{path}: classic stub at 0x{cur[0]:x} has an unexpected load: {ln.strip()}')
                stub_slot[cur[0]] = int(lit.group(1), 16)
            else:
                off = re.search(r'#(0x[0-9a-f]+|\d+)\]', rest)
                stub_slot[cur[0]] = cur[1] + (int(off.group(1), 0) if off else 0)
            stub_lines[cur[0]].append(ln)
        elif op in ('br', 'braa', 'brab', 'braaz', 'brabz') and cur:

            stub_lines[cur[0]].append(ln); cur = None
    img['stub_slot'], img['stub_lines'] = stub_slot, stub_lines
    sel, cur = {}, None
    try: ods = sh(xlat.OBJDUMP, 'llvm-objdump', '-d', '--no-show-raw-insn', '--section=__objc_stubs', path)
    except subprocess.CalledProcessError: ods = ''
    for ln in ods.splitlines():
        mm = re.match(r'\s*([0-9a-f]+):\s+(\w+)\s+(.*)', STRIP.sub('', ln))
        if not mm: continue
        a, op, rest = int(mm.group(1), 16), mm.group(2), mm.group(3)
        if op == 'adrp' and rest.startswith('x1,'): cur = [a, int(re.search(r'0x([0-9a-f]+)', rest).group(1), 16)]
        elif op == 'ldr' and rest.startswith('x1,') and cur:
            off = re.search(r'#(0x[0-9a-f]+|\d+)\]', rest); sel[cur[0]] = cur[1] + (int(off.group(1), 0) if off else 0); cur = None
    img['objc_stub_sel'] = sel
    rebases, binds = [], []


    classic = 'LC_DYLD_CHAINED_FIXUPS' not in sh('xcrun', 'otool', '-l', path)
    slide = img.get('slide', 0) if classic else 0
    for ln in sh('xcrun', 'dyld_info', '-fixups', path).splitlines():
        mm = FIXROW.match(ln)
        if not mm:
            if re.match(r'\s+__\S+\s+\S+\s+0x[0-9A-Fa-f]+\s+\S', ln): raise SystemExit(f'unparsed fixup row: {ln!r}')
            continue
        a, kind, t = int(mm.group(1), 16), mm.group(2), mm.group(3)
        add = int(mm.group(4), 0) if mm.group(4) else 0
        if 'rebase' in kind: rebases.append((a, int(t, 16) + slide))
        else:
            lib, sym = t.split('/', 1); binds.append((a, lib, sym, add))
    if classic:




        nb = len(binds); binds = []
        od = lambda flag: sh('xcrun', 'llvm-objdump', '--macho', flag, path).splitlines()
        for ln in od('--bind'):
            mm = re.match(r'\s*\S+\s+\S+\s+0x([0-9a-fA-F]+)\s+\S+\s+(-?\d+)\s+(\S+)\s+(\S+)' + OBJDFLAG, ln)
            if mm: binds.append((int(mm.group(1), 16), mm.group(3), mm.group(4), int(mm.group(2))))
        for ln in od('--weak-bind'):
            mm = re.match(r'\s*\S+\s+\S+\s+0x([0-9a-fA-F]+)\s+\S+\s+(-?\d+)\s+(\S+)' + OBJDFLAG, ln)
            if mm: binds.append((int(mm.group(1), 16), '<weak-def-coalesce>', mm.group(3), int(mm.group(2))))
        for ln in od('--lazy-bind'):
            mm = re.match(r'\s*\S+\s+\S+\s+0x([0-9a-fA-F]+)\s+(\S+)\s+(\S+)' + OBJDFLAG, ln)
            if mm: binds.append((int(mm.group(1), 16), mm.group(2), mm.group(3), 0))


        rows_ = [m_ for m_ in (FIXROW.match(l_) for l_ in sh('xcrun', 'dyld_info', '-fixups', path).splitlines()) if m_]
        dyld_binds = {int(m_.group(1), 16) for m_ in rows_ if 'rebase' not in m_.group(2)}
        dyld_all = {int(m_.group(1), 16) for m_ in rows_}



        if not (dyld_binds <= {b_[0] for b_ in binds} <= dyld_all):
            raise SystemExit(f'{path}: classic bind tables and dyld_info disagree on WHICH slots are bound — refusing to guess')
    img['rebases'], img['binds'] = rebases, binds
    ex = {}
    for ln in sh('xcrun', 'dyld_info', '-exports', path).splitlines():
        mm = re.match(r'\s+0x([0-9A-Fa-f]+)\s+(\S+)', ln)
        if mm: ex[mm.group(2)] = int(mm.group(1), 16) + m['lo']
    img['exports'] = ex
    io = section_bytes(path, m, '__TEXT', '__init_offsets')
    img['inits'] = [m['lo'] + struct.unpack_from('<I', io, k)[0] for k in range(0, len(io), 4)]


    mif = next((v for (sg, sc), v in m['sects'].items() if sc == '__mod_init_func'), None)
    if mif and mif[1]:
        rb = dict(rebases)
        miss = [hex(a) for a in range(mif[0], mif[0] + mif[1], 8) if a not in rb]
        if miss: raise SystemExit(f'{path}: __mod_init_func slots with no rebase: {miss[:5]}')
        img['inits'] += [rb[a] for a in range(mif[0], mif[0] + mif[1], 8)]
    img['tlv'] = (m['sects'].get(('__DATA', '__thread_vars')), m['sects'].get(('__DATA', '__thread_data')),
                  m['sects'].get(('__DATA', '__thread_bss')))
    img['osec'] = {}
    for nm in ('__objc_selrefs', '__objc_classlist', '__objc_catlist', '__objc_classrefs', '__objc_superrefs',
               '__objc_protolist', '__objc_protorefs'):
        img['osec'][nm] = next((v[:2] for (sg, sc), v in m['sects'].items() if sc == nm), (0, 0))
    for nm in ('__swift5_proto', '__swift5_types', '__swift5_protos'):
        img['osec'][nm] = m['sects'].get(('__TEXT', nm), (0, 0))[:2]
    return img


_SHAPE_ADDR = re.compile(r'0x[0-9a-f]+')
_SHAPE_IMM = re.compile(r'#-?(?:0x[0-9a-f]+|\d+(?:\.\d+)?(?:e[-+]?\d+)?)')
_SHAPE_REG = re.compile(r'(?<![\w.])([xwqdshbvzp])\d+\b')


def insn_shape(line):
    ''
    p = abi_scan.parse_line(line)
    if not p: return None
    ops = _SHAPE_REG.sub(lambda m: m.group(1) + 'N', _SHAPE_IMM.sub('#I', _SHAPE_ADDR.sub('A', p[2])))
    return p[1] + ' ' + ops


def preflight_chunk(job):
    ''
    items, known, binds, aliases, nonabi = job[:5]
    arm2x86.ALIASES.clear(); arm2x86.ALIASES.update(aliases)
    arm2x86.NONABI.clear(); arm2x86.NONABI.update(nonabi)
    arm2x86.xr_sum_load(job[5] if len(job) > 5 else {})
    bad = []
    for a, text in items:
        try:
            arm2x86.Lifter(arm2x86.parse(text), f'fn_{a:x}', known, binds).define()
        except Exception as e:
            bad.append((a, f'{type(e).__name__}: {e}'[:200]))
    return bad







RETURNS_TWICE = frozenset({'setjmp', '_setjmp', 'sigsetjmp', '__sigsetjmp', 'savectx', 'vfork', 'getcontext'})
def _rt(sym):
    return ' returns_twice' if sym in RETURNS_TWICE else ''


def assemble(texts, known, binds):
    ''
    eh_decls = set()
    head = arm2x86._module_head().replace('define i64 @__arm2x86_call_arm(', 'define linkonce_odr i64 @__arm2x86_call_arm(')
    parts, used, defined = [head], {}, set()
    for text in texts:
        ins = arm2x86.parse(text)
        L = arm2x86.Lifter(ins, f'fn_{ins[0][0]:x}', known, binds)
        parts.append(L.define()); used.update(L.used_binds); defined.add(ins[0][0]); eh_decls |= L.eh_decls
    parts += sorted(eh_decls)
    body = '\n'.join(parts)
    called = {int(x, 16) for x in re.findall(r'@fn_([0-9a-f]+)\(', body)} - defined
    for a in sorted(called): parts.append(f'declare {ABI_RET} @fn_{a:x}({arm2x86.ABI_PARAMS})')
    for sym, (ret, kinds) in sorted(used.items()):
        parts.append(f'declare {ret} @{sym}({", ".join(arm2x86.BIND_TY[c] for c in kinds)}){_rt(sym)}')
    return parts, body



COMPILE_SIG = '; arm2x86 shard: opt -O2/-O1/-O0 (300 s each), llc -O2/-O0 (600 s) -mcpu={cpu} -mattr=+aes,+pclmul\n'


class ShardMemoryCap(Exception):
    ''


def _gb_env(name, default):
    try: return float(os.environ.get(name, default))
    except ValueError: return float(default)


def _free_percent():

    try:
        return int(subprocess.run(['/usr/sbin/sysctl', '-n', 'kern.memorystatus_level'], capture_output=True, text=True,
                                  timeout=5).stdout.strip())
    except (OSError, ValueError, subprocess.SubprocessError):
        return None


def _capped_run(cmd, timeout):





    cap_kb = int(_gb_env('ARM2X86_SHARD_GB', 3) * 1024 * 1024)
    floor = _gb_env('ARM2X86_FREE_FLOOR', 25)
    p = subprocess.Popen(cmd)
    t0 = time.time()
    while True:
        try:
            rc = p.wait(timeout=0.5)
            if rc: raise subprocess.CalledProcessError(rc, cmd)
            return
        except subprocess.TimeoutExpired:
            pass
        why = None
        if timeout is not None and time.time() - t0 > timeout:
            p.kill(); p.wait()
            raise subprocess.TimeoutExpired(cmd, timeout)
        try:
            rss = int(subprocess.run(['/bin/ps', '-o', 'rss=', '-p', str(p.pid)], capture_output=True, text=True,
                                     timeout=5).stdout.strip() or 0)
        except (OSError, ValueError, subprocess.SubprocessError):
            rss = 0
        if rss > cap_kb:
            why = f'{rss / 1048576:.1f} GB resident, cap {cap_kb / 1048576:.1f} GB'
        else:
            free = _free_percent()
            if free is not None and free < floor and rss > 512 * 1024:
                why = f'machine at {free} % free (floor {floor:.0f} %), this compile {rss / 1048576:.1f} GB'
        if why:
            p.kill(); p.wait()
            raise ShardMemoryCap(why)


def shard_plan(job):
    ''
    return job[15] if len(job) > 15 else None


def _compile_sig(cpu, plan):


    return COMPILE_SIG.format(cpu=cpu) + (f'; tier {plan}\n' if plan and plan.startswith('cold:') else '')


def _bsig(job, text, key):


    if os.environ.get('ARM2X86_BSIG') == '1' or shard_plan(job) or os.environ.get('ARM2X86_HOTONLY_BASE'):
        import hotonly
        hotonly.write_bsig(job[6], job[0], text, key)


def shard_ir(job):
    ''
    k, paths, known, binds, aliases, nonabi, out, cpu, eh, thisret, noop = job[:11]
    stub_cc = job[11] if len(job) > 11 else {}
    xin_slots = job[13] if len(job) > 13 else {}
    async_fns = job[12] if len(job) > 12 else ()





    arm2x86.ALIASES.clear(); arm2x86.ALIASES.update(aliases)
    arm2x86.NONABI.clear(); arm2x86.NONABI.update(nonabi)
    arm2x86.EH.clear(); arm2x86.EH.update(eh)
    arm2x86.THISRET.clear(); arm2x86.THISRET.update(thisret)
    arm2x86.NOOP_CALLS.clear(); arm2x86.NOOP_CALLS.update(noop)
    arm2x86.XIN_SLOTS.clear(); arm2x86.XIN_SLOTS.update(xin_slots)
    arm2x86.STUB_CC.clear(); arm2x86.STUB_CC.update(stub_cc)
    arm2x86.ASYNC_FNS.clear(); arm2x86.ASYNC_FNS.update(async_fns)
    arm2x86.xr_sum_load(job[14] if len(job) > 14 else {})
    parts, body = assemble([open(p).read() for p in paths], known, binds)
    import hashlib
    text = '\n'.join(parts)
    return text, hashlib.sha256((_compile_sig(cpu, shard_plan(job)) + text).encode()).hexdigest(), body


def lift_shard(job):
    ''
    k, paths, out, cpu = job[0], job[1], job[6], job[7]
    plan = shard_plan(job)
    o_done = os.path.join(out, f'shard{k:04d}.o')
    text, key, body = shard_ir(job)
    import hashlib
    ll = os.path.join(out, f'shard{k:04d}.ll')
    shaf = os.path.join(out, f'shard{k:04d}.sha')
    if os.path.exists(o_done):
        prev = open(shaf).read().strip() if os.path.exists(shaf) else None



        if prev is None and os.path.exists(ll) and os.path.getmtime(ll) <= os.path.getmtime(o_done):
            prev = hashlib.sha256((_compile_sig(cpu, plan)).encode() + open(ll, 'rb').read()).hexdigest()
            if prev == key: open(shaf + '.tmp', 'w').write(key); os.replace(shaf + '.tmp', shaf)
        if prev == key:
            _bsig(job, text, key)
            return k, o_done, len(paths), 0.0, -1
    if os.path.exists(shaf): os.remove(shaf)
    open(ll, 'w').write(text)
    t0 = time.time()







    memo_dir = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(ll))), 'optmemo'); os.makedirs(memo_dir, exist_ok=True)
    memo_f = os.path.join(memo_dir, os.path.basename(paths[0])[:-4] + '.txt') if paths else None
    memo = {}
    if memo_f and os.path.exists(memo_f):
        try:
            memo = dict(w.split('=', 1) for w in open(memo_f).read().split())
            if abs(int(memo.get('bytes', 0)) - len(text)) > 0.2 * len(text): memo = {}
        except ValueError:
            memo = {}
    _ts = _gb_env('ARM2X86_TIMEOUT_SCALE', 1)
    all_opt = (('-O2', int(300 * _ts)), ('-O1', int(300 * _ts)), ('-O0', None))
    start = [l for l, _ in all_opt].index(memo['opt']) if memo.get('opt') in ('-O2', '-O1', '-O0') else 0


    cold = plan.split(':')[1:3] if plan and plan.startswith('cold:') else None
    if cold: start = max(start, [l for l, _ in all_opt].index(cold[0]))
    want_opt, want_llc = (cold[0], cold[1]) if cold else ('-O2', '-O2')
    opt_lvls = all_opt[start:]
    for lvl, lim in opt_lvls:
        try:
            _capped_run([f'{LLVM}/opt', lvl, ll, '-o', ll[:-3] + '.bc'], lim); opt_used = lvl; break
        except subprocess.TimeoutExpired:
            print(f'  shard {k}: opt {lvl} passed {lim} s — falling back', flush=True)
        except ShardMemoryCap as e:
            if lvl == '-O0': raise RuntimeError(f'shard {k}: opt -O0 still over the memory cap ({e}); split this shard') from e
            print(f'  shard {k}: opt {lvl} {e} — falling back', flush=True)
    llc_lvls = (('-O0', None),) if memo.get('llc') == '-O0' or want_llc == '-O0' else ((want_llc, int(600 * _ts)), ('-O0', None))
    for lvl, lim in llc_lvls:
        try:
            _capped_run([f'{LLVM}/llc', lvl, '-mtriple=x86_64-apple-macosx', f'-mcpu={cpu}', '-mattr=+aes,+pclmul', '-filetype=obj',
                         ll[:-3] + '.bc', '-o', ll[:-3] + '.o.tmp'], lim); break
        except subprocess.TimeoutExpired:
            print(f'  shard {k}: llc {lvl} passed {lim} s — falling back', flush=True)
        except ShardMemoryCap as e:
            if lvl == '-O0': raise RuntimeError(f'shard {k}: llc -O0 still over the memory cap ({e}); split this shard') from e
            print(f'  shard {k}: llc {lvl} {e} — falling back', flush=True)
    os.replace(ll[:-3] + '.o.tmp', ll[:-3] + '.o')
    if memo_f:


        if opt_used != want_opt or lvl != want_llc:
            open(memo_f + '.tmp', 'w').write(f'opt={opt_used} llc={lvl} bytes={len(text)}\n'); os.replace(memo_f + '.tmp', memo_f)
        elif not cold and os.path.exists(memo_f):
            os.remove(memo_f)
    open(shaf + '.tmp', 'w').write(key); os.replace(shaf + '.tmp', shaf)
    os.remove(ll[:-3] + '.bc')
    _bsig(job, text, key)
    return k, ll[:-3] + '.o', len(paths), time.time() - t0, len(body)





ASYNC_RT_SYMS = {'_swift_task_switch', '_swift_task_future_wait', '_swift_task_future_wait_throwing', '_swift_continuation_await',
                 '_swift_asyncLet_get', '_swift_asyncLet_get_throwing', '_swift_asyncLet_wait', '_swift_asyncLet_wait_throwing',
                 '_swift_asyncLet_finish', '_swift_asyncLet_consume', '_swift_asyncLet_consume_throwing',
                 '_swift_taskGroup_wait_next_throwing', '_swift_taskGroup_waitAll', '_swift_task_suspend'}




SWIFT_RT_SYMS = {'_swift_willThrow', '_swift_willThrowTypedImpl'}

def swift_function_has_async_effect(expanded):
    return outer_async_effect(expanded)


def swift_async_effect_symbols(symbols):
    symbols = sorted(symbols)
    if not symbols:
        return set()
    result = subprocess.run(['xcrun', 'swift-demangle', '--expand'],
                            input='\n'.join(symbols)+'\n', text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True)
    blocks = re.split(r'^Demangling for ', result.stdout, flags=re.M)
    asynchronous = set()
    for block in blocks[1:]:
        symbol = block.splitlines()[0].strip()
        try:
            effect = swift_function_has_async_effect(block)
        except ValueError as error:
            raise ValueError(f'{symbol}: cannot qualify imported callee effect: {error}') from error
        if effect:
            asynchronous.add(symbol)
    if {block.splitlines()[0].strip() for block in blocks[1:]} != set(symbols):
        raise ValueError('swift-demangle did not return every imported callee')
    return asynchronous



def native_stub_calling_convention(symbol, async_tail=False, async_tu=(), async_effect=False):
    ''
    if symbol.startswith('_$s') and symbol.endswith('To'):
        return 1
    if symbol in SWIFT_RT_SYMS:
        return 2
    if symbol in ASYNC_RT_SYMS or symbol in async_tu or async_effect:
        return 3
    if symbol.startswith('_$s') and not symbol.endswith('To'):
        return 2


    return 1


NATIVE_ADAPTER_IR = '''
; rung 6 · the NATIVE-POINTER ADAPTER: translated code called a native function pointer. AAPCS64 and SysV both put integer
;   and float arguments in separate register classes, so x0..x7 -> rdi..r9 + stack and v0..v7 (low 64 bits) -> xmm0..7 is the
;   same call. Variadic-safe on the C path (AL is set). The target comes from this thread's slot, written by __arm2x86_lookup.
declare ptr @__arm2x86_tlv_get(ptr)
declare i64 @__arm2x86_cbarg(i64)
; 10-20 · shim_comp.c: the target image's Swift answer (set by __arm2x86_lookup) and the bounded arm64 stack-word copy
declare void @__arm2x86_stack_args(i64, ptr)
declare i64 @__arm2x86_async_ctx(i64)
declare void @__arm2x86_async_run(ptr)
; The callback door and native drain share a depth guard and one pending async call.
; The pending record includes stack arguments, so outlined fragments need no arity inference.
@__arm2x86_async_depth = external thread_local global i64
@__arm2x86_async_pend = external thread_local global [37 x i64]
define {ABI} @__arm2x86_native_adapter(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, <2 x i64> %q0, <2 x i64> %q1, <2 x i64> %q2, <2 x i64> %q3, <2 x i64> %q4, <2 x i64> %q5, <2 x i64> %q6, <2 x i64> %q7) {
entry:
  %stk = alloca [16 x i64], align 16
  %err = alloca swifterror ptr, align 8
  %arec = alloca [37 x i64], align 16
  %t = load i64, ptr @__arm2x86_native_target
  ; 10-20 · the stub's convention hint is consumed on EVERY path (the TLV branch too), so it never outlives this call
  %hint = load i8, ptr @__arm2x86_native_hint
  store i8 0, ptr @__arm2x86_native_hint
  %carry0 = load i8, ptr @__arm2x86_async_carry
  store i8 0, ptr @__arm2x86_async_carry
  ; Darwin TLV thunks preserve the caller's registers except x0. The lifted call reloads
  ; x1 and v1-v3 from the shared return file; publish their incoming values rather than
  ; letting an earlier unrelated call's return replace them. Keep v0 unchanged as well.
  %tlv_target = ptrtoint ptr @__arm2x86_tlv_get to i64
  %is_tlv = icmp eq i64 %t, %tlv_target
  br i1 %is_tlv, label %tlv, label %native
tlv:
  %desc = inttoptr i64 %a0 to ptr
  %address = call ptr @__arm2x86_tlv_get(ptr %desc)
  %tlv_x1 = getelementptr i8, ptr @__arm_xr, i64 8
  store i64 %a1, ptr %tlv_x1
  %tlv_v1 = getelementptr i8, ptr @__arm_xr, i64 272
  store <2 x i64> %q1, ptr %tlv_v1, align 16
  %tlv_v2 = getelementptr i8, ptr @__arm_xr, i64 288
  store <2 x i64> %q2, ptr %tlv_v2, align 16
  %tlv_v3 = getelementptr i8, ptr @__arm_xr, i64 304
  store <2 x i64> %q3, ptr %tlv_v3, align 16
  ; 10-20 · x2/x3 come back from every call now (XR_ABI_OUT): the thunk preserves them, so hand back what came in
  %tlv_x2 = getelementptr i8, ptr @__arm_xr, i64 16
  store i64 %a2, ptr %tlv_x2
  %tlv_x3 = getelementptr i8, ptr @__arm_xr, i64 24
  store i64 %a3, ptr %tlv_x3
  %tlv_x0 = ptrtoint ptr %address to i64
  %tlv_o1 = insertvalue {ABI} undef, i64 %tlv_x0, 0
  %tlv_o2 = insertvalue {ABI} %tlv_o1, <2 x i64> %q0, 1
  ret {ABI} %tlv_o2
native:
  %f = inttoptr i64 %t to ptr
DOUBLES
  ; 10-11 · this call has NO signature — the target is a dlsym result or a plug-in entry point — so nothing
  ;   has told us which argument is a callback. Any integer argument that is an EXACT known guest function start
  ;   is swapped for a trampoline here; everything else passes through untouched (see __arm2x86_cbarg).
  %c0 = call i64 @__arm2x86_cbarg(i64 %a0)
  %c1 = call i64 @__arm2x86_cbarg(i64 %a1)
  %c2 = call i64 @__arm2x86_cbarg(i64 %a2)
  %c3 = call i64 @__arm2x86_cbarg(i64 %a3)
  %c4 = call i64 @__arm2x86_cbarg(i64 %a4)
  %c5 = call i64 @__arm2x86_cbarg(i64 %a5)
  %c6 = call i64 @__arm2x86_cbarg(i64 %a6)
  %c7 = call i64 @__arm2x86_cbarg(i64 %a7)
  ; 10-21 · SWIFT ASYNC (hint 3): the target is swifttailcc. arm64 x22 (the async context) -> r14, x20 -> r13, and the
  ;   integer/float arguments are the same registers as swiftcc. There is no x8 sret (an async function's indirect result is an
  ;   ordinary leading argument) and no swifterror (errors come back as a result passed to the resume function). The callee's
  ;   context holds a GUEST resume function — __arm2x86_async_ctx swaps it for its trampoline before the native code runs.
  ;   Integer arguments beyond the native registers, guest stack words, and
  ;   swifterror travel in the record consumed by the assembly caller.
  %h_as = icmp ugt i8 %hint, 2
  br i1 %h_as, label %async, label %cont
async:
  %ax22p = getelementptr i8, ptr @__arm_xr, i64 176
  %ax22 = load i64, ptr %ax22p
  ; 10-21 · hint 3 is stored for EVERY `br` of an async guest function, so it also reaches ordinary native callees, and x22
  ;   is then whatever the guest left there: ControlCenter traced 7 such calls (resume slot 0x0, 0x3, 0x7fffffff7fffffff) and
  ;   the 8th x22 was non-canonical (#GP in the slot read). A real async context always has code in ResumeParent; when it
  ;   does not, this is not an async call, so it takes the ordinary Swift path below (cont, which treats hint>2 as swiftcc).
  %actxok = call i64 @__arm2x86_async_ctx(i64 %ax22)
  %actxv = icmp ne i64 %actxok, 0
  ; 10-22 · hint 5 = an async IMPORT stub: the callee is swifttailcc whatever x22 holds (see arm2x86.native_hint)
  %h_imp = icmp eq i8 %hint, 5
  %ago = or i1 %actxv, %h_imp
  br i1 %ago, label %async_go, label %cont
async_go:
  %ax20p = getelementptr i8, ptr @__arm_xr, i64 160
  %ax20 = load i64, ptr %ax20p
  %aself = inttoptr i64 %ax20 to ptr
  %actx = inttoptr i64 %ax22 to ptr
  ; Every pending call carries the same argument area as the immediate path.
  ; The drain's depth guard makes nested resumes return to its loop, so even
  ; stack-bearing calls do not accumulate native frames per stream element.
  %ax21p = getelementptr i8, ptr @__arm_xr, i64 168
  %ax21 = load i64, ptr %ax21p
  %asp = load i64, ptr @__arm_sp
  call void @__arm2x86_stack_args(i64 %asp, ptr %stk)
STACKWORDS
  %adep = load i64, ptr @__arm2x86_async_depth
  %adeep = icmp sgt i64 %adep, 0
  br i1 %adeep, label %async_defer, label %async_now
async_defer:
  store i64 %t, ptr @__arm2x86_async_pend
PENDSTORES
  ret {ABI} zeroinitializer
async_now:
  store i64 %t, ptr %arec
RECSTORES
  call void @__arm2x86_async_run(ptr %arec)
  ret {ABI} zeroinitializer
cont:
  ; 10-20 · ARGUMENTS PAST x7 LIVE ON THE arm64 STACK, and this call passed none of them: macOS 27's xprotect calls
  ;   ArgumentParser's CommandConfiguration.init with 8 register words + 7 stack words, and the native init read its
  ;   ninth argument from x86 stack garbage. 16 words from the arm64 sp follow x6/x7 on the x86 stack, in order — the
  ;   same place a SysV/Swift callee looks for its 7th+ integer argument. Extra words are harmless (the caller pops).
  ;   Read through the shim, never here: sp near the top of a thread's arm64 stack mapping must not fault.
  %spv = load i64, ptr @__arm_sp
  call void @__arm2x86_stack_args(i64 %spv, ptr %stk)
CSTACKWORDS
  ; 10-20 · WHICH CONVENTION: an import stub names it (hint 1 = C, 2 = Swift, by symbol); else the shim's answer for
  ;   the target's image (Swift metadata present).
  %imgsw = load i8, ptr @__arm2x86_native_swift
  %h_sw = icmp eq i8 %hint, 2
  %h_none = icmp eq i8 %hint, 0
  %i_sw = icmp ne i8 %imgsw, 0
  %by_img = and i1 %h_none, %i_sw
  %h_as2 = icmp ugt i8 %hint, 2
  %is_sw0 = or i1 %h_sw, %by_img
  %is_sw = or i1 %is_sw0, %h_as2
  br i1 %is_sw, label %swift, label %ccall
swift:
  ; 10-20 · SWIFT'S REGISTERS ARE NOT C'S ON EITHER SIDE. arm64: indirect result x8, self/context x20, error x21.
  ;   x86-64: indirect result RAX, self R13, error R12. The C call below put AL = 8 (the variadic vector count) where
  ;   the indirect result belongs: eslogger's Foundation.URL.init(fileURLWithPath:) wrote its URL to address 0x8
  ;   (SIGSEGV, fault 0x8, measured on macOS 27). swiftcc + sret/swiftself/swifterror is exactly that mapping (llc
  ;   22.1.8, checked: sret -> rax, swiftself -> r13, swifterror -> r12, 7th+ ints on the stack, returns
  ;   rax/rdx/rcx/r8 + xmm0-3 = arm64's x0-x3 + v0-v3). A non-variadic C function called this way sees the same
  ;   arguments — rax/r12/r13 mean nothing to it and it preserves r12/r13 — so only a VARIADIC C callee needs the C path.
  ;   10-21 · swiftasync (x22 -> r14) and swifttailcc async entry points are the `async` block above (hint 3), not this path.
  %x8p = getelementptr i8, ptr @__arm_xr, i64 64
  %x8v = load i64, ptr %x8p
  %x20p = getelementptr i8, ptr @__arm_xr, i64 160
  %x20v = load i64, ptr %x20p
  %x21p = getelementptr i8, ptr @__arm_xr, i64 168
  %x21v = load i64, ptr %x21p
  %sret = inttoptr i64 %x8v to ptr
  %self = inttoptr i64 %x20v to ptr
  %errin = inttoptr i64 %x21v to ptr
  store ptr %errin, ptr %err
  %sr = call swiftcc { i64, i64, i64, i64, double, double, double, double } %f(ptr sret(i8) %sret, i64 %c0, i64 %c1, i64 %c2, i64 %c3, i64 %c4, i64 %c5, i64 %c6, i64 %c7, double %d0, double %d1, double %d2, double %d3, double %d4, double %d5, double %d6, double %d7, STACKARGS, ptr swiftself %self, ptr swifterror %err)
  %errout = load ptr, ptr %err
  %erri = ptrtoint ptr %errout to i64
  store i64 %erri, ptr %x21p
  %sx0 = extractvalue { i64, i64, i64, i64, double, double, double, double } %sr, 0
  %sx1 = extractvalue { i64, i64, i64, i64, double, double, double, double } %sr, 1
  %sx2 = extractvalue { i64, i64, i64, i64, double, double, double, double } %sr, 2
  %sx3 = extractvalue { i64, i64, i64, i64, double, double, double, double } %sr, 3
  %sx1p = getelementptr i8, ptr @__arm_xr, i64 8
  store i64 %sx1, ptr %sx1p
  %sx2p = getelementptr i8, ptr @__arm_xr, i64 16
  store i64 %sx2, ptr %sx2p
  %sx3p = getelementptr i8, ptr @__arm_xr, i64 24
  store i64 %sx3, ptr %sx3p
SWIFTVEC
  %so1 = insertvalue {ABI} undef, i64 %sx0, 0
  %so2 = insertvalue {ABI} %so1, <2 x i64> %sv0, 1
  ret {ABI} %so2
ccall:
  ; 10-20 · rdx and xmm1 come back too: a 16-byte struct return (two words, or two doubles) is x0:x1 / d0:d1 on
  ;   arm64 and rax:rdx / xmm0:xmm1 here. WAS dropped — x1 after a native call through a pointer was whatever the
  ;   previous call left in the block. {i64, i64, double, double} still returns in registers (llc 22.1.8, checked).
  ; 10-20 · x21 IS CALLEE-SAVED ACROSS A C CALL, BUT ITS SLOT IS NOT: a native callee that calls back into translated
  ;   code goes through the door, and the door hands back the NATIVE caller's r12 as x21 (eslogger: swift_getWitnessTable
  ;   called a translated accessor with r12 = 1, the slot came back 1, and the translated caller reloaded x21 = 1 ->
  ;   SIGSEGV at 0x1 in checkTransitiveCompleteness). The C callee preserved r12, so the slot is put back as it came in.
  %cx21p = getelementptr i8, ptr @__arm_xr, i64 168
  %cx21 = load i64, ptr %cx21p
  %r = call { i64, i64, double, double } (i64, ...) %f(i64 %c0, i64 %c1, i64 %c2, i64 %c3, i64 %c4, i64 %c5, i64 %c6, i64 %c7, double %d0, double %d1, double %d2, double %d3, double %d4, double %d5, double %d6, double %d7, STACKARGS)
  %x = extractvalue { i64, i64, double, double } %r, 0
  %x1 = extractvalue { i64, i64, double, double } %r, 1
  %y = extractvalue { i64, i64, double, double } %r, 2
  %y1 = extractvalue { i64, i64, double, double } %r, 3
  %cx1p = getelementptr i8, ptr @__arm_xr, i64 8
  store i64 %x1, ptr %cx1p
  store i64 %cx21, ptr %cx21p
  %y1b = bitcast double %y1 to i64
  %v1 = insertelement <2 x i64> zeroinitializer, i64 %y1b, i32 0
  %cv1p = getelementptr i8, ptr @__arm_xr, i64 272
  store <2 x i64> %v1, ptr %cv1p, align 16
  %yb = bitcast double %y to i64
  %v = insertelement <2 x i64> zeroinitializer, i64 %yb, i32 0
  %o1 = insertvalue {ABI} undef, i64 %x, 0
  %o2 = insertvalue {ABI} %o1, <2 x i64> %v, 1
  ret {ABI} %o2
}
@__arm2x86_native_adapter_p = constant ptr @__arm2x86_native_adapter

; rung 1 · THE INTERPRETER'S DOOR. Same shape and the same reason as the native adapter above: the C side
;    cannot define a function returning {i64, <2 x i64>} (SysV classifies the equivalent struct MEMORY and
;    returns it through a hidden pointer, which is a different ABI), so the register marshalling is emitted
;    here and the work itself is a plain C call through pointers.
;    xs = x0..x30 then sp (32 slots) · vs = v0..v31. x8 and the Swift registers come in through @__arm_xr,
;    exactly as a lifted callee reads them.
declare i32 @__arm2x86_interp_run(i64, ptr, ptr)
@__arm2x86_interp_target = external thread_local global i64
define {ABI} @__arm2x86_interp_entry(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4, i64 %a5, i64 %a6, i64 %a7, <2 x i64> %q0, <2 x i64> %q1, <2 x i64> %q2, <2 x i64> %q3, <2 x i64> %q4, <2 x i64> %q5, <2 x i64> %q6, <2 x i64> %q7) {
entry:
  %xs = alloca [32 x i64], align 16
  %vs = alloca [32 x <2 x i64>], align 16
  store [32 x i64] zeroinitializer, ptr %xs
  store [32 x <2 x i64>] zeroinitializer, ptr %vs
  %t = load i64, ptr @__arm2x86_interp_target
  %ia0p = getelementptr [32 x i64], ptr %xs, i64 0, i64 0
  store i64 %a0, ptr %ia0p
  %iv0p = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 0
  store <2 x i64> %q0, ptr %iv0p
  %ia1p = getelementptr [32 x i64], ptr %xs, i64 0, i64 1
  store i64 %a1, ptr %ia1p
  %iv1p = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 1
  store <2 x i64> %q1, ptr %iv1p
  %ia2p = getelementptr [32 x i64], ptr %xs, i64 0, i64 2
  store i64 %a2, ptr %ia2p
  %iv2p = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 2
  store <2 x i64> %q2, ptr %iv2p
  %ia3p = getelementptr [32 x i64], ptr %xs, i64 0, i64 3
  store i64 %a3, ptr %ia3p
  %iv3p = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 3
  store <2 x i64> %q3, ptr %iv3p
  %ia4p = getelementptr [32 x i64], ptr %xs, i64 0, i64 4
  store i64 %a4, ptr %ia4p
  %iv4p = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 4
  store <2 x i64> %q4, ptr %iv4p
  %ia5p = getelementptr [32 x i64], ptr %xs, i64 0, i64 5
  store i64 %a5, ptr %ia5p
  %iv5p = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 5
  store <2 x i64> %q5, ptr %iv5p
  %ia6p = getelementptr [32 x i64], ptr %xs, i64 0, i64 6
  store i64 %a6, ptr %ia6p
  %iv6p = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 6
  store <2 x i64> %q6, ptr %iv6p
  %ia7p = getelementptr [32 x i64], ptr %xs, i64 0, i64 7
  store i64 %a7, ptr %ia7p
  %iv7p = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 7
  store <2 x i64> %q7, ptr %iv7p
  ; sp is the real guest stack pointer, published by every caller before the transfer
  %spv = load i64, ptr @__arm_sp
  %spp = getelementptr [32 x i64], ptr %xs, i64 0, i64 31
  store i64 %spv, ptr %spp
  ; x8 (sret) and the Swift registers the contract moves through @__arm_xr
  %xi8s = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 8
  %xi8 = load i64, ptr %xi8s
  %xi8d = getelementptr [32 x i64], ptr %xs, i64 0, i64 8
  store i64 %xi8, ptr %xi8d
  %xi20s = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 20
  %xi20 = load i64, ptr %xi20s
  %xi20d = getelementptr [32 x i64], ptr %xs, i64 0, i64 20
  store i64 %xi20, ptr %xi20d
  %xi21s = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 21
  %xi21 = load i64, ptr %xi21s
  %xi21d = getelementptr [32 x i64], ptr %xs, i64 0, i64 21
  store i64 %xi21, ptr %xi21d
  %xi22s = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 22
  %xi22 = load i64, ptr %xi22s
  %xi22d = getelementptr [32 x i64], ptr %xs, i64 0, i64 22
  store i64 %xi22, ptr %xi22d
  %rc = call i32 @__arm2x86_interp_run(i64 %t, ptr %xs, ptr %vs)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %good, label %bad
bad:
  ; the C side has already printed the reason, the instruction and the address
  call void @__arm2x86_interp_failed(i64 %t)
  unreachable
good:
  %x0p = getelementptr [32 x i64], ptr %xs, i64 0, i64 0
  %x0 = load i64, ptr %x0p
  %v0 = load <2 x i64>, ptr %vs
  ; publish what the contract says a callee returns besides x0/v0
  %xo1s = getelementptr [32 x i64], ptr %xs, i64 0, i64 1
  %xo1 = load i64, ptr %xo1s
  %xo1d = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 1
  store i64 %xo1, ptr %xo1d
  %xo2s = getelementptr [32 x i64], ptr %xs, i64 0, i64 2
  %xo2 = load i64, ptr %xo2s
  %xo2d = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 2
  store i64 %xo2, ptr %xo2d
  %xo3s = getelementptr [32 x i64], ptr %xs, i64 0, i64 3
  %xo3 = load i64, ptr %xo3s
  %xo3d = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 3
  store i64 %xo3, ptr %xo3d
  %xo21s = getelementptr [32 x i64], ptr %xs, i64 0, i64 21
  %xo21 = load i64, ptr %xo21s
  %xo21d = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 21
  store i64 %xo21, ptr %xo21d
  %vo1s = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 1
  %vo1 = load <2 x i64>, ptr %vo1s
  %vo1d = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 34
  store <2 x i64> %vo1, ptr %vo1d
  %vo2s = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 2
  %vo2 = load <2 x i64>, ptr %vo2s
  %vo2d = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 36
  store <2 x i64> %vo2, ptr %vo2d
  %vo3s = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 3
  %vo3 = load <2 x i64>, ptr %vo3s
  %vo3d = getelementptr [96 x i64], ptr @__arm_xr, i64 0, i64 38
  store <2 x i64> %vo3, ptr %vo3d
  %spo = load i64, ptr %spp
  store i64 %spo, ptr @__arm_sp
  %r1 = insertvalue {ABI} undef, i64 %x0, 0
  %r2 = insertvalue {ABI} %r1, <2 x i64> %v0, 1
  ret {ABI} %r2
}
declare void @__arm2x86_interp_failed(i64)
@__arm2x86_interp_entry_p = constant ptr @__arm2x86_interp_entry

; rung 1 · THE INTERPRETER'S NATIVE CALL. This is the whole reason the OS can do the interpreting: a
;    program being interpreted spends most of its time calling the real x86 frameworks, and C cannot make
;    this call — the proven shape is a VARIADIC `(i64, ...)` returning {i64, i64, double, double} (rax, rdx,
;    xmm0, xmm1) with 8 integers, 8 doubles and 16 stack words, exactly as __arm2x86_native_adapter above
;    does it. Taking the register file by pointer makes that same call reachable from the interpreter loop.
; Integer arguments go through @__arm2x86_cbarg first: an argument that is a known guest function start is
;    a CALLBACK, and native code must get a native-callable trampoline for it, not an arm64 address.
define void @__arm2x86_interp_native(i64 %t, ptr %xs, ptr %vs, i64 %asp) {
entry:
  %stk = alloca [16 x i64], align 16
  call void @__arm2x86_stack_args(i64 %asp, ptr %stk)
  %ns0p = getelementptr i64, ptr %stk, i64 0
  %ns0 = load i64, ptr %ns0p
  %ns1p = getelementptr i64, ptr %stk, i64 1
  %ns1 = load i64, ptr %ns1p
  %ns2p = getelementptr i64, ptr %stk, i64 2
  %ns2 = load i64, ptr %ns2p
  %ns3p = getelementptr i64, ptr %stk, i64 3
  %ns3 = load i64, ptr %ns3p
  %ns4p = getelementptr i64, ptr %stk, i64 4
  %ns4 = load i64, ptr %ns4p
  %ns5p = getelementptr i64, ptr %stk, i64 5
  %ns5 = load i64, ptr %ns5p
  %ns6p = getelementptr i64, ptr %stk, i64 6
  %ns6 = load i64, ptr %ns6p
  %ns7p = getelementptr i64, ptr %stk, i64 7
  %ns7 = load i64, ptr %ns7p
  %ns8p = getelementptr i64, ptr %stk, i64 8
  %ns8 = load i64, ptr %ns8p
  %ns9p = getelementptr i64, ptr %stk, i64 9
  %ns9 = load i64, ptr %ns9p
  %ns10p = getelementptr i64, ptr %stk, i64 10
  %ns10 = load i64, ptr %ns10p
  %ns11p = getelementptr i64, ptr %stk, i64 11
  %ns11 = load i64, ptr %ns11p
  %ns12p = getelementptr i64, ptr %stk, i64 12
  %ns12 = load i64, ptr %ns12p
  %ns13p = getelementptr i64, ptr %stk, i64 13
  %ns13 = load i64, ptr %ns13p
  %ns14p = getelementptr i64, ptr %stk, i64 14
  %ns14 = load i64, ptr %ns14p
  %ns15p = getelementptr i64, ptr %stk, i64 15
  %ns15 = load i64, ptr %ns15p
  %f = inttoptr i64 %t to ptr
  %g0 = getelementptr [32 x i64], ptr %xs, i64 0, i64 0
  %a0v = load i64, ptr %g0
  %n0 = call i64 @__arm2x86_cbarg(i64 %a0v)
  %h0 = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 0
  %q0v = load <2 x i64>, ptr %h0
  %e0 = extractelement <2 x i64> %q0v, i32 0
  %m0 = bitcast i64 %e0 to double
  %g1 = getelementptr [32 x i64], ptr %xs, i64 0, i64 1
  %a1v = load i64, ptr %g1
  %n1 = call i64 @__arm2x86_cbarg(i64 %a1v)
  %h1 = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 1
  %q1v = load <2 x i64>, ptr %h1
  %e1 = extractelement <2 x i64> %q1v, i32 0
  %m1 = bitcast i64 %e1 to double
  %g2 = getelementptr [32 x i64], ptr %xs, i64 0, i64 2
  %a2v = load i64, ptr %g2
  %n2 = call i64 @__arm2x86_cbarg(i64 %a2v)
  %h2 = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 2
  %q2v = load <2 x i64>, ptr %h2
  %e2 = extractelement <2 x i64> %q2v, i32 0
  %m2 = bitcast i64 %e2 to double
  %g3 = getelementptr [32 x i64], ptr %xs, i64 0, i64 3
  %a3v = load i64, ptr %g3
  %n3 = call i64 @__arm2x86_cbarg(i64 %a3v)
  %h3 = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 3
  %q3v = load <2 x i64>, ptr %h3
  %e3 = extractelement <2 x i64> %q3v, i32 0
  %m3 = bitcast i64 %e3 to double
  %g4 = getelementptr [32 x i64], ptr %xs, i64 0, i64 4
  %a4v = load i64, ptr %g4
  %n4 = call i64 @__arm2x86_cbarg(i64 %a4v)
  %h4 = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 4
  %q4v = load <2 x i64>, ptr %h4
  %e4 = extractelement <2 x i64> %q4v, i32 0
  %m4 = bitcast i64 %e4 to double
  %g5 = getelementptr [32 x i64], ptr %xs, i64 0, i64 5
  %a5v = load i64, ptr %g5
  %n5 = call i64 @__arm2x86_cbarg(i64 %a5v)
  %h5 = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 5
  %q5v = load <2 x i64>, ptr %h5
  %e5 = extractelement <2 x i64> %q5v, i32 0
  %m5 = bitcast i64 %e5 to double
  %g6 = getelementptr [32 x i64], ptr %xs, i64 0, i64 6
  %a6v = load i64, ptr %g6
  %n6 = call i64 @__arm2x86_cbarg(i64 %a6v)
  %h6 = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 6
  %q6v = load <2 x i64>, ptr %h6
  %e6 = extractelement <2 x i64> %q6v, i32 0
  %m6 = bitcast i64 %e6 to double
  %g7 = getelementptr [32 x i64], ptr %xs, i64 0, i64 7
  %a7v = load i64, ptr %g7
  %n7 = call i64 @__arm2x86_cbarg(i64 %a7v)
  %h7 = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 7
  %q7v = load <2 x i64>, ptr %h7
  %e7 = extractelement <2 x i64> %q7v, i32 0
  %m7 = bitcast i64 %e7 to double
  %r = call { i64, i64, double, double } (i64, ...) %f(i64 %n0, i64 %n1, i64 %n2, i64 %n3, i64 %n4, i64 %n5, i64 %n6, i64 %n7, double %m0, double %m1, double %m2, double %m3, double %m4, double %m5, double %m6, double %m7, i64 %ns0, i64 %ns1, i64 %ns2, i64 %ns3, i64 %ns4, i64 %ns5, i64 %ns6, i64 %ns7, i64 %ns8, i64 %ns9, i64 %ns10, i64 %ns11, i64 %ns12, i64 %ns13, i64 %ns14, i64 %ns15)
  %rx0 = extractvalue { i64, i64, double, double } %r, 0
  %rx1 = extractvalue { i64, i64, double, double } %r, 1
  %rv0 = extractvalue { i64, i64, double, double } %r, 2
  %rv1 = extractvalue { i64, i64, double, double } %r, 3
  ; x0, x1 and the low lanes of v0, v1 are everything AAPCS64 returns in registers
  %o0 = getelementptr [32 x i64], ptr %xs, i64 0, i64 0
  store i64 %rx0, ptr %o0
  %o1 = getelementptr [32 x i64], ptr %xs, i64 0, i64 1
  store i64 %rx1, ptr %o1
  %rv0b = bitcast double %rv0 to i64
  %rv1b = bitcast double %rv1 to i64
  %p0 = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 0
  %w0 = insertelement <2 x i64> zeroinitializer, i64 %rv0b, i32 0
  store <2 x i64> %w0, ptr %p0
  %p1 = getelementptr [32 x <2 x i64>], ptr %vs, i64 0, i64 1
  %w1 = insertelement <2 x i64> zeroinitializer, i64 %rv1b, i32 0
  store <2 x i64> %w1, ptr %p1
  ret void
}
@__arm2x86_interp_native_p = constant ptr @__arm2x86_interp_native
'''.replace('{ABI}', ABI_RET).replace('DOUBLES', '\n'.join(
    f'  %e{i} = extractelement <2 x i64> %q{i}, i32 0\n  %d{i} = bitcast i64 %e{i} to double' for i in range(8))).replace(
    'CSTACKWORDS', '\n'.join(f'  %csk{i}p = getelementptr i64, ptr %stk, i64 {i}\n  %csk{i} = load i64, ptr %csk{i}p' for i in range(16))).replace(
    'STACKWORDS', '\n'.join(f'  %sk{i}p = getelementptr i64, ptr %stk, i64 {i}\n  %sk{i} = load i64, ptr %sk{i}p' for i in range(16))).replace(
    'STACKARGS', ', '.join(f'i64 %csk{i}' for i in range(16))).replace(
    'RECSTORES', '\n'.join(
        [f'  %ri{i}p = getelementptr i64, ptr %arec, i64 {1 + i}\n  store i64 %c{i}, ptr %ri{i}p' for i in range(6)]
        + [f'  %rdb{i} = bitcast double %d{i} to i64\n  %rd{i}p = getelementptr i64, ptr %arec, i64 {7 + i}\n  store i64 %rdb{i}, ptr %rd{i}p'
           for i in range(8)]
        + ['  %rr13p = getelementptr i64, ptr %arec, i64 15\n  store i64 %ax20, ptr %rr13p',
           '  %rr14p = getelementptr i64, ptr %arec, i64 16\n  store i64 %ax22, ptr %rr14p',
           '  %rs6p = getelementptr i64, ptr %arec, i64 18\n  store i64 %c6, ptr %rs6p',
           '  %rs7p = getelementptr i64, ptr %arec, i64 19\n  store i64 %c7, ptr %rs7p',
           '  %re21p = getelementptr i64, ptr %arec, i64 36\n  store i64 %ax21, ptr %re21p']
        + [f'  %rstk{i}p = getelementptr i64, ptr %arec, i64 {20 + i}\n  store i64 %sk{i}, ptr %rstk{i}p' for i in range(16)])).replace(
    'PENDSTORES', '\n'.join(
        [f'  %pi{i}p = getelementptr i64, ptr @__arm2x86_async_pend, i64 {1 + i}\n  store i64 %c{i}, ptr %pi{i}p' for i in range(6)]
        + [f'  %pdb{i} = bitcast double %d{i} to i64\n  %pd{i}p = getelementptr i64, ptr @__arm2x86_async_pend, i64 {7 + i}\n'
           f'  store i64 %pdb{i}, ptr %pd{i}p' for i in range(8)]
        + ['  %pr13p = getelementptr i64, ptr @__arm2x86_async_pend, i64 15\n  store i64 %ax20, ptr %pr13p',
           '  %pr14p = getelementptr i64, ptr @__arm2x86_async_pend, i64 16\n  store i64 %ax22, ptr %pr14p',
           '  %ps6p = getelementptr i64, ptr @__arm2x86_async_pend, i64 18\n  store i64 %c6, ptr %ps6p',
           '  %ps7p = getelementptr i64, ptr @__arm2x86_async_pend, i64 19\n  store i64 %c7, ptr %ps7p',
           '  %pe21p = getelementptr i64, ptr @__arm2x86_async_pend, i64 36\n  store i64 %ax21, ptr %pe21p',
           '  %pvp = getelementptr i64, ptr @__arm2x86_async_pend, i64 17\n  store i64 1, ptr %pvp']
        + [f'  %pstk{i}p = getelementptr i64, ptr @__arm2x86_async_pend, i64 {20 + i}\n  store i64 %sk{i}, ptr %pstk{i}p' for i in range(16)])).replace(
    'SWIFTVEC', '\n'.join(
        f'  %sd{i} = extractvalue {{ i64, i64, i64, i64, double, double, double, double }} %sr, {4 + i}\n'
        f'  %sb{i} = bitcast double %sd{i} to i64\n  %sv{i} = insertelement <2 x i64> zeroinitializer, i64 %sb{i}, i32 0'
        + (f'\n  %sv{i}p = getelementptr i8, ptr @__arm_xr, i64 {256 + 16 * i}\n  store <2 x i64> %sv{i}, ptr %sv{i}p, align 16' if i else '')
        for i in range(4)))


def main(exe, out, jobs=None):


    if not jobs:
        try:
            mem_gb = int(subprocess.run(['/usr/sbin/sysctl', '-n', 'hw.memsize'], capture_output=True, text=True,
                                        timeout=5).stdout) / 2**30
        except (OSError, ValueError, subprocess.SubprocessError):
            mem_gb = 16
        jobs = max(1, min(os.cpu_count() or 4, int((mem_gb - 8) // _gb_env('ARM2X86_SHARD_GB', 3))))
    jobs = int(jobs)


    cpu = os.environ.get('ARM2X86_CPU', 'x86-64-v3')
    t_start = time.time()
    os.makedirs(out, exist_ok=True)
    exe = os.path.abspath(exe); exe_dir = os.path.dirname(exe)
    main_thin = thin_arm64(exe, os.path.join(out, 'main.arm64'))
    mm = macho(main_thin)






    MH_EXECUTE = 2
    bundle = mm['entryoff'] is None
    if bundle:
        if mm['filetype'] == MH_EXECUTE:
            raise SystemExit(f'{exe}: MH_EXECUTE with no LC_MAIN — refusing to guess an entry point')




        BUNDLE_BASE = int(os.environ.get('ARM2X86_BUNDLE_BASE', '0x200000000'), 0)
        if mm['lo'] != BUNDLE_BASE:
            reb = os.path.join(out, 'main.rebased.arm64')
            subprocess.run([sys.executable, os.path.join(S, 'rebase_macho.py'), main_thin, reb, hex(BUNDLE_BASE)], check=True)
            main_thin = reb; mm = macho(reb)
        print(f'image: filetype {mm["filetype"]} with no LC_MAIN — translating as a BUNDLE/DYLIB, '
              f'rebased to 0x{mm["lo"]:x}, entered through its exports')
    images = [{'name': os.path.basename(exe), 'kind': 'main', 'path': main_thin, 'orig': exe, 'm': mm, 'base': mm['lo'],
               'dir': os.path.join(out, 'img0'), 'id': None}]

    todo, seen, cur = [(exe_dir, mm)], {exe}, (mm['hi'] + 0xFFFFFF) & ~0xFFFFFF
    libdir = os.path.join(out, 'MacOS-arm2x86'); os.makedirs(libdir, exist_ok=True)
    while todo:
        ldir, m0 = todo.pop(0)
        for dep in m0['deps']:







            if dep in SUBST: p = SUBST[dep]
            elif re.search(r'/lib(c\+\+abi|unwind)[.\d]*\.dylib$', dep): continue
            else: p = resolve_dep(dep, ldir, exe_dir, m0['rpaths'] + mm['rpaths'])
            if not p or p in seen or not os.path.exists(p): continue
            seen.add(p)
            if not set(sh('lipo', '-archs', p).split()) & {'arm64', 'arm64e'}: continue
            name = os.path.basename(p)
            thin = thin_arm64(p, os.path.join(libdir, name + '.thin'))
            lm0 = macho(thin); base = cur
            reb = os.path.join(libdir, name + '.arm64')
            subprocess.run([sys.executable, os.path.join(S, 'rebase_macho.py'), thin, reb, hex(base)], check=True)
            lm = macho(reb); cur = (lm['hi'] + 0xFFFFFF) & ~0xFFFFFF
            images.append({'name': name, 'kind': 'lib', 'path': reb, 'orig': p, 'm': lm, 'base': base,
                           'slide': 0,
                           'dir': os.path.join(out, f'img{len(images)}'), 'id': lm0['id']})
            todo.append((os.path.dirname(p), lm0))
    hi_all = cur
    print('images: ' + ', '.join(f"{i['name']} @0x{i['base']:x}" for i in images) + f'; address space 0x{mm["lo"]:x}..0x{hi_all:x}')
    t = time.time()
    for img in images: analyze(img)
    print(f'analysed {sum(i["nfn"] for i in images)} functions in {time.time() - t:.0f} s')
    commpage_gate(images)

    leaf = {os.path.splitext(os.path.basename(img['id'] or img['name']))[0]: img for img in images if img['kind'] == 'lib'}

    leaf.update({re.sub(r'(\.\d+)+$', '', k): v for k, v in list(leaf.items())})
    order = images
    recs, slot_sym, slot_add, missing = [], {}, {}, []
    for img in images:
        recs += img['rebases']
        for a, lib, sym, add in img['binds']:
            tgt = None
            if lib == '<weak-def-coalesce>':
                tgt = next((o['exports'][sym] for o in order if sym in o['exports']), None)
            elif lib in leaf:
                tgt = leaf[lib]['exports'].get(sym)
                if tgt is None: missing.append(f'{lib}/{sym}')
            if tgt is not None:
                recs.append((a, tgt + add))



                slot_sym.pop(a, None); slot_add.pop(a, None)
            else:
                slot_sym[a] = sym; slot_add[a] = add; recs.append((a, 0))
    known = set()
    for img in images:
        for _, ls in img['fsegs']: known.add(int(re.match(r'^\s*([0-9a-f]+):', ls[0]).group(1), 16))
    internal_by_slot = {a: v for a, v in recs if v}




    eh_abs, EHF, eh_bad = set(), {}, []
    def eh_ti(v, ind):
        if v is None: return None
        if ind:
            if v in slot_sym:
                if slot_add.get(v): raise SystemExit(f'type_info GOT slot 0x{v:x} has an addend')
                s = slot_sym[v]; return s[1:] if s.startswith('_') else s
            v = internal_by_slot.get(v) or next((t for a, t in img_rebases_all if a == v), None)
            if not v: raise SystemExit('a type_info GOT slot resolves to nothing')
        eh_abs.add(v); return f'__arm2x86_ti_{v:x}'
    img_rebases_all = [r for img in images for r in img['rebases']]







    fhs = {}
    def cstr(a):
        for img_ in images:
            for _, vm, _, foff, fsz in img_['m']['segs']:
                if fsz and vm <= a < vm + fsz:
                    fh = fhs.get(img_['path']) or fhs.setdefault(img_['path'], open(img_['path'], 'rb'))
                    fh.seek(foff + a - vm); return fh.read(4096).split(b'\0')[0]
        return None
    name_at = {a + 8 for a, s in slot_sym.items() if s.startswith('__ZTVN10__cxxabiv1')}
    canon, nfix = {}, 0
    for i_, (a, v) in enumerate(recs):
        if a in name_at and v >> 63:
            s_ = cstr(v & ~(1 << 63))
            if not s_: raise SystemExit(f'type_info name at 0x{a:x} -> 0x{v:x} reads nothing')
            recs[i_] = (a, canon.setdefault(s_, v & ~(1 << 63))); nfix += 1
    for fh in fhs.values(): fh.close()
    print(f'rtti: {len(name_at)} type_info objects, {nfix} non-unique names -> {len(canon)} canonical strings (bit 63 cleared)')
    for img in images:
        for f, (pslot, sites) in img['eh'].items():
            if not any(lp for _, _, lp, _ in sites): continue
            ps = slot_sym.get(pslot)










            if ps not in ('___gxx_personality_v0', '___objc_personality_v0', '__swift_exceptionPersonality'):
                raise SystemExit(f'function 0x{f:x}: personality {ps!r} is not one the native runtime has')
            ss = []
            for st, en, lp, ch in sites:
                cl = tuple((flt, (tuple(eh_ti(x, ind) for x in v) if flt < 0 else eh_ti(v, ind) if flt > 0 else None))
                           for flt, v, ind in ch)
                ss.append((st, en, lp, cl))
            EHF[f] = {'pers': ps[1:], 'sites': ss}
    dw = sum(img['m'].get('eh_dwarf', 0) for img in images)
    print(f'eh: {len(EHF)} functions with landing pads, {sum(len(v["sites"]) for v in EHF.values())} call sites, '
          f'{len(eh_abs)} program-defined types; {dw} DWARF-unwind functions with a personality (LSDA in __eh_frame: NOT read)')
    stub_slot, objc_sel, aliases = {}, {}, {}
    for img in images:
        stub_slot.update(img['stub_slot']); objc_sel.update(img['objc_stub_sel'])
    for stub, slot in stub_slot.items():
        v = internal_by_slot.get(slot)
        if v and v in known: aliases[stub] = v
    native_stub_slot = {s: sl for s, sl in stub_slot.items() if s not in aliases}
    sig = json.load(open(os.path.join(S, 'sigdb.json')))
    binds, thunks, unbound = xlat.make_binds(native_stub_slot, slot_sym, objc_sel, sig)

    CXX = {'_CGSServerOperationState': '__arm2x86_abi_CGSServerOperationState',
           '_SLSDisplayGetTiming': '__arm2x86_sls_display_get_timing',
           '__ZNKSt3__115basic_stringbufIcNS_11char_traitsIcEENS_9allocatorIcEEE3strEv': '__arm2x86_cxx_stringbuf_str',
           '__ZNKSt3__18ios_base6getlocEv': '__arm2x86_cxx_ios_getloc',
           '__ZNKSt3__14__fs10filesystem4path13__parent_pathEv': '__arm2x86_cxx_path_parent_path',
           '__ZNKSt3__14__fs10filesystem4path6__stemEv': '__arm2x86_cxx_path_stem',
           '__ZNSt3__19to_stringEj': '__arm2x86_cxx_to_string_u',
           '_CFStringGetBytes': '__arm2x86_abi_CFStringGetBytes', '_CGDisplayBounds': '__arm2x86_abi_CGDisplayBounds',
           '_NSPointInRect': '__arm2x86_abi_NSPointInRect', '_CAFrameRateRangeMake': '__arm2x86_abi_CAFrameRateRangeMake',



           '_CGRectGetWidth': '__arm2x86_abi_CGRectGetWidth',
           '_CGRectGetHeight': '__arm2x86_abi_CGRectGetHeight',
           '_CGRectGetMinX': '__arm2x86_abi_CGRectGetMinX',
           '_CGRectGetMinY': '__arm2x86_abi_CGRectGetMinY',
           '_CGRectGetMaxX': '__arm2x86_abi_CGRectGetMaxX',
           '_CGRectGetMaxY': '__arm2x86_abi_CGRectGetMaxY',
           '_CGRectGetMidX': '__arm2x86_abi_CGRectGetMidX',
           '_CGRectGetMidY': '__arm2x86_abi_CGRectGetMidY',
           '_CGRectIsEmpty': '__arm2x86_abi_CGRectIsEmpty',
           '_CGRectIsNull': '__arm2x86_abi_CGRectIsNull',
           '_CGRectIsInfinite': '__arm2x86_abi_CGRectIsInfinite',
           '_CGRectContainsRect': '__arm2x86_abi_CGRectContainsRect',
           '_CGRectIntersectsRect': '__arm2x86_abi_CGRectIntersectsRect',
           '_CGRectIntersection': '__arm2x86_abi_CGRectIntersection',
           '_CGRectUnion': '__arm2x86_abi_CGRectUnion',
           '_CGRectInset': '__arm2x86_abi_CGRectInset',
           '_CGRectOffset': '__arm2x86_abi_CGRectOffset',
           '_CGRectIntegral': '__arm2x86_abi_CGRectIntegral',
           '_CGRectContainsPoint': '__arm2x86_abi_CGRectContainsPoint',
           '_CGContextFillRect': '__arm2x86_abi_CGContextFillRect',
           '_CGContextClearRect': '__arm2x86_abi_CGContextClearRect',
           '_CGContextClipToRect': '__arm2x86_abi_CGContextClipToRect',
           '_CGContextDrawImage': '__arm2x86_abi_CGContextDrawImage',
           '_CGEventGetLocation': '__arm2x86_abi_CGEventGetLocation',
           '_CGEventSetLocation': '__arm2x86_abi_CGEventSetLocation',
           '_CGGetDisplaysWithRect': '__arm2x86_abi_CGGetDisplaysWithRect',
           '_CGGetDisplaysWithPoint': '__arm2x86_abi_CGGetDisplaysWithPoint',

           '_swift_once': '__arm2x86_abi_swift_once',

           '_CATransform3DConcat': '__arm2x86_abi_gen_CATransform3DConcat',
           '_CATransform3DEqualToTransform': '__arm2x86_abi_gen_CATransform3DEqualToTransform',
           '_CATransform3DGetAffineTransform': '__arm2x86_abi_gen_CATransform3DGetAffineTransform',
           '_CATransform3DIsAffine': '__arm2x86_abi_gen_CATransform3DIsAffine',
           '_CATransform3DMakeRotation': '__arm2x86_abi_gen_CATransform3DMakeRotation',
           '_CATransform3DMakeScale': '__arm2x86_abi_gen_CATransform3DMakeScale',
           '_CATransform3DMakeTranslation': '__arm2x86_abi_gen_CATransform3DMakeTranslation',
           '_CATransform3DScale': '__arm2x86_abi_gen_CATransform3DScale',
           '_CATransform3DTranslate': '__arm2x86_abi_gen_CATransform3DTranslate',
           '_CFArrayAppendArray': '__arm2x86_abi_gen_CFArrayAppendArray',
           '_CFArrayApplyFunction': '__arm2x86_abi_gen_CFArrayApplyFunction',
           '_CFArrayContainsValue': '__arm2x86_abi_gen_CFArrayContainsValue',
           '_CFDataGetBytes': '__arm2x86_abi_gen_CFDataGetBytes',
           '_CFStringCompareWithOptions': '__arm2x86_abi_gen_CFStringCompareWithOptions',
           '_CFStringCompareWithOptionsAndLocale': '__arm2x86_abi_gen_CFStringCompareWithOptionsAndLocale',
           '_CFStringCreateWithSubstring': '__arm2x86_abi_gen_CFStringCreateWithSubstring',
           '_CFStringFindAndReplace': '__arm2x86_abi_gen_CFStringFindAndReplace',
           '_CFStringFindWithOptions': '__arm2x86_abi_gen_CFStringFindWithOptions',
           '_CFStringGetCharacters': '__arm2x86_abi_gen_CFStringGetCharacters',
           '_CFStringReplace': '__arm2x86_abi_gen_CFStringReplace',
           '_CFStringTokenizerCopyBestStringLanguage': '__arm2x86_abi_gen_CFStringTokenizerCopyBestStringLanguage',
           '_CFWriteStreamGetError': '__arm2x86_abi_gen_CFWriteStreamGetError',
           '_CGAffineTransformConcat': '__arm2x86_abi_gen_CGAffineTransformConcat',
           '_CGAffineTransformInvert': '__arm2x86_abi_gen_CGAffineTransformInvert',
           '_CGAffineTransformIsIdentity': '__arm2x86_abi_gen_CGAffineTransformIsIdentity',
           '_CGAffineTransformMakeRotation': '__arm2x86_abi_gen_CGAffineTransformMakeRotation',
           '_CGAffineTransformMakeScale': '__arm2x86_abi_gen_CGAffineTransformMakeScale',
           '_CGAffineTransformMakeTranslation': '__arm2x86_abi_gen_CGAffineTransformMakeTranslation',
           '_CGAffineTransformScale': '__arm2x86_abi_gen_CGAffineTransformScale',
           '_CGAffineTransformTranslate': '__arm2x86_abi_gen_CGAffineTransformTranslate',
           '_CGContextConcatCTM': '__arm2x86_abi_gen_CGContextConcatCTM',
           '_CGContextGetCTM': '__arm2x86_abi_gen_CGContextGetCTM',
           '_CGContextSetShadowWithColor': '__arm2x86_abi_gen_CGContextSetShadowWithColor',
           '_CGDisplayCreateImageForRect': '__arm2x86_abi_gen_CGDisplayCreateImageForRect',
           '_CGEventCreateMouseEvent': '__arm2x86_abi_gen_CGEventCreateMouseEvent',
           '_CGImageCreateWithImageInRect': '__arm2x86_abi_gen_CGImageCreateWithImageInRect',
           '_CGPDFPageGetBoxRect': '__arm2x86_abi_gen_CGPDFPageGetBoxRect',
           '_CGPDFPageGetDrawingTransform': '__arm2x86_abi_gen_CGPDFPageGetDrawingTransform',
           '_CGPathCreateWithRect': '__arm2x86_abi_gen_CGPathCreateWithRect',
           '_CGPathGetBoundingBox': '__arm2x86_abi_gen_CGPathGetBoundingBox',
           '_CGPointApplyAffineTransform': '__arm2x86_abi_gen_CGPointApplyAffineTransform',
           '_CGPointCreateDictionaryRepresentation': '__arm2x86_abi_gen_CGPointCreateDictionaryRepresentation',
           '_CGPointEqualToPoint': '__arm2x86_abi_gen_CGPointEqualToPoint',
           '_CGRectApplyAffineTransform': '__arm2x86_abi_gen_CGRectApplyAffineTransform',
           '_CGRectStandardize': '__arm2x86_abi_gen_CGRectStandardize',
           '_CGSizeCreateDictionaryRepresentation': '__arm2x86_abi_gen_CGSizeCreateDictionaryRepresentation',
           '_CGWindowListCreateImage': '__arm2x86_abi_gen_CGWindowListCreateImage',
           '_CTFontGetBoundingBox': '__arm2x86_abi_gen_CTFontGetBoundingBox',
           '_CTFramesetterSuggestFrameSizeWithConstraints': '__arm2x86_abi_gen_CTFramesetterSuggestFrameSizeWithConstraints',
           '_NSAccessibilityFrameInView': '__arm2x86_abi_gen_NSAccessibilityFrameInView',
           '_NSContainsRect': '__arm2x86_abi_gen_NSContainsRect',
           '_NSDrawThreePartImage': '__arm2x86_abi_gen_NSDrawThreePartImage',
           '_NSEdgeInsetsEqual': '__arm2x86_abi_gen_NSEdgeInsetsEqual',
           '_NSEqualPoints': '__arm2x86_abi_gen_NSEqualPoints',
           '_NSEqualRects': '__arm2x86_abi_gen_NSEqualRects',
           '_NSEqualSizes': '__arm2x86_abi_gen_NSEqualSizes',
           '_NSInsetRect': '__arm2x86_abi_gen_NSInsetRect',











           '_CATransform3DInvert': '__arm2x86_abi_gen_CATransform3DInvert',
           '_CATransform3DIsIdentity': '__arm2x86_abi_gen_CATransform3DIsIdentity',
           '_CATransform3DMakeAffineTransform': '__arm2x86_abi_gen_CATransform3DMakeAffineTransform',
           '_CATransform3DRotate': '__arm2x86_abi_gen_CATransform3DRotate',
           '_CFArrayBSearchValues': '__arm2x86_abi_gen_CFArrayBSearchValues',
           '_CFArrayGetCountOfValue': '__arm2x86_abi_gen_CFArrayGetCountOfValue',
           '_CFArrayGetFirstIndexOfValue': '__arm2x86_abi_gen_CFArrayGetFirstIndexOfValue',
           '_CFArrayGetLastIndexOfValue': '__arm2x86_abi_gen_CFArrayGetLastIndexOfValue',
           '_CFArrayGetValues': '__arm2x86_abi_gen_CFArrayGetValues',
           '_CFArrayReplaceValues': '__arm2x86_abi_gen_CFArrayReplaceValues',
           '_CFArraySortValues': '__arm2x86_abi_gen_CFArraySortValues',
           '_CFAttributedStringCreateWithSubstring': '__arm2x86_abi_gen_CFAttributedStringCreateWithSubstring',
           '_CFAttributedStringGetAttributeAndLongestEffectiveRange': '__arm2x86_abi_gen_CFAttributedStringGetAttributeAndLongestEffectiveRange',
           '_CFAttributedStringGetAttributesAndLongestEffectiveRange': '__arm2x86_abi_gen_CFAttributedStringGetAttributesAndLongestEffectiveRange',
           '_CFAttributedStringGetBidiLevelsAndResolvedDirections': '__arm2x86_abi_gen_CFAttributedStringGetBidiLevelsAndResolvedDirections',
           '_CFAttributedStringGetStatisticalWritingDirections': '__arm2x86_abi_gen_CFAttributedStringGetStatisticalWritingDirections',
           '_CFAttributedStringRemoveAttribute': '__arm2x86_abi_gen_CFAttributedStringRemoveAttribute',
           '_CFAttributedStringReplaceAttributedString': '__arm2x86_abi_gen_CFAttributedStringReplaceAttributedString',
           '_CFAttributedStringReplaceString': '__arm2x86_abi_gen_CFAttributedStringReplaceString',
           '_CFAttributedStringSetAttribute': '__arm2x86_abi_gen_CFAttributedStringSetAttribute',
           '_CFAttributedStringSetAttributes': '__arm2x86_abi_gen_CFAttributedStringSetAttributes',
           '_CFBitVectorContainsBit': '__arm2x86_abi_gen_CFBitVectorContainsBit',
           '_CFBitVectorFlipBits': '__arm2x86_abi_gen_CFBitVectorFlipBits',
           '_CFBitVectorGetBits': '__arm2x86_abi_gen_CFBitVectorGetBits',
           '_CFBitVectorGetCountOfBit': '__arm2x86_abi_gen_CFBitVectorGetCountOfBit',
           '_CFBitVectorGetFirstIndexOfBit': '__arm2x86_abi_gen_CFBitVectorGetFirstIndexOfBit',
           '_CFBitVectorGetLastIndexOfBit': '__arm2x86_abi_gen_CFBitVectorGetLastIndexOfBit',
           '_CFBitVectorSetBits': '__arm2x86_abi_gen_CFBitVectorSetBits',
           '_CFCalendarGetMaximumRangeOfUnit': '__arm2x86_abi_gen_CFCalendarGetMaximumRangeOfUnit',
           '_CFCalendarGetMinimumRangeOfUnit': '__arm2x86_abi_gen_CFCalendarGetMinimumRangeOfUnit',
           '_CFCalendarGetRangeOfUnit': '__arm2x86_abi_gen_CFCalendarGetRangeOfUnit',
           '_CFCharacterSetAddCharactersInRange': '__arm2x86_abi_gen_CFCharacterSetAddCharactersInRange',
           '_CFCharacterSetCreateWithCharactersInRange': '__arm2x86_abi_gen_CFCharacterSetCreateWithCharactersInRange',
           '_CFCharacterSetRemoveCharactersInRange': '__arm2x86_abi_gen_CFCharacterSetRemoveCharactersInRange',
           '_CFDataDeleteBytes': '__arm2x86_abi_gen_CFDataDeleteBytes',
           '_CFDataFind': '__arm2x86_abi_gen_CFDataFind',
           '_CFDataReplaceBytes': '__arm2x86_abi_gen_CFDataReplaceBytes',
           '_CFReadStreamGetError': '__arm2x86_abi_gen_CFReadStreamGetError',
           '_CFStringCreateArrayWithFindResults': '__arm2x86_abi_gen_CFStringCreateArrayWithFindResults',
           '_CFStringDelete': '__arm2x86_abi_gen_CFStringDelete',
           '_CFStringFind': '__arm2x86_abi_gen_CFStringFind',
           '_CFStringFindCharacterFromSet': '__arm2x86_abi_gen_CFStringFindCharacterFromSet',
           '_CFStringFindWithOptionsAndLocale': '__arm2x86_abi_gen_CFStringFindWithOptionsAndLocale',
           '_CFStringGetHyphenationLocationBeforeIndex': '__arm2x86_abi_gen_CFStringGetHyphenationLocationBeforeIndex',
           '_CFStringGetLineBounds': '__arm2x86_abi_gen_CFStringGetLineBounds',
           '_CFStringGetParagraphBounds': '__arm2x86_abi_gen_CFStringGetParagraphBounds',
           '_CFStringGetRangeOfComposedCharactersAtIndex': '__arm2x86_abi_gen_CFStringGetRangeOfComposedCharactersAtIndex',
           '_CFStringTokenizerCreate': '__arm2x86_abi_gen_CFStringTokenizerCreate',
           '_CFStringTokenizerGetCurrentTokenRange': '__arm2x86_abi_gen_CFStringTokenizerGetCurrentTokenRange',
           '_CFStringTokenizerSetString': '__arm2x86_abi_gen_CFStringTokenizerSetString',
           '_CFURLGetByteRangeForComponent': '__arm2x86_abi_gen_CFURLGetByteRangeForComponent',
           '_CGAffineTransformMake': '__arm2x86_abi_gen_CGAffineTransformMake',
           '_CGAffineTransformRotate': '__arm2x86_abi_gen_CGAffineTransformRotate',
           '_CGContextAddEllipseInRect': '__arm2x86_abi_gen_CGContextAddEllipseInRect',
           '_CGContextAddRect': '__arm2x86_abi_gen_CGContextAddRect',
           '_CGContextBeginTransparencyLayerWithRect': '__arm2x86_abi_gen_CGContextBeginTransparencyLayerWithRect',
           '_CGContextClipToMask': '__arm2x86_abi_gen_CGContextClipToMask',
           '_CGContextConvertPointToDeviceSpace': '__arm2x86_abi_gen_CGContextConvertPointToDeviceSpace',
           '_CGContextConvertPointToUserSpace': '__arm2x86_abi_gen_CGContextConvertPointToUserSpace',
           '_CGContextConvertRectToDeviceSpace': '__arm2x86_abi_gen_CGContextConvertRectToDeviceSpace',
           '_CGContextConvertRectToUserSpace': '__arm2x86_abi_gen_CGContextConvertRectToUserSpace',
           '_CGContextConvertSizeToDeviceSpace': '__arm2x86_abi_gen_CGContextConvertSizeToDeviceSpace',
           '_CGContextConvertSizeToUserSpace': '__arm2x86_abi_gen_CGContextConvertSizeToUserSpace',
           '_CGContextDrawConicGradient': '__arm2x86_abi_gen_CGContextDrawConicGradient',
           '_CGContextDrawImageApplyingToneMapping': '__arm2x86_abi_gen_CGContextDrawImageApplyingToneMapping',
           '_CGContextDrawLayerAtPoint': '__arm2x86_abi_gen_CGContextDrawLayerAtPoint',
           '_CGContextDrawLayerInRect': '__arm2x86_abi_gen_CGContextDrawLayerInRect',
           '_CGContextDrawLinearGradient': '__arm2x86_abi_gen_CGContextDrawLinearGradient',
           '_CGContextDrawPDFDocument': '__arm2x86_abi_gen_CGContextDrawPDFDocument',
           '_CGContextDrawRadialGradient': '__arm2x86_abi_gen_CGContextDrawRadialGradient',
           '_CGContextDrawTiledImage': '__arm2x86_abi_gen_CGContextDrawTiledImage',
           '_CGContextFillEllipseInRect': '__arm2x86_abi_gen_CGContextFillEllipseInRect',
           '_CGContextGetClipBoundingBox': '__arm2x86_abi_gen_CGContextGetClipBoundingBox',
           '_CGContextGetPathBoundingBox': '__arm2x86_abi_gen_CGContextGetPathBoundingBox',
           '_CGContextGetPathCurrentPoint': '__arm2x86_abi_gen_CGContextGetPathCurrentPoint',
           '_CGContextGetTextMatrix': '__arm2x86_abi_gen_CGContextGetTextMatrix',
           '_CGContextGetTextPosition': '__arm2x86_abi_gen_CGContextGetTextPosition',
           '_CGContextGetUserSpaceToDeviceSpaceTransform': '__arm2x86_abi_gen_CGContextGetUserSpaceToDeviceSpaceTransform',
           '_CGContextPathContainsPoint': '__arm2x86_abi_gen_CGContextPathContainsPoint',
           '_CGContextSetPatternPhase': '__arm2x86_abi_gen_CGContextSetPatternPhase',
           '_CGContextSetShadow': '__arm2x86_abi_gen_CGContextSetShadow',
           '_CGContextSetTextMatrix': '__arm2x86_abi_gen_CGContextSetTextMatrix',
           '_CGContextStrokeEllipseInRect': '__arm2x86_abi_gen_CGContextStrokeEllipseInRect',
           '_CGContextStrokeRect': '__arm2x86_abi_gen_CGContextStrokeRect',
           '_CGContextStrokeRectWithWidth': '__arm2x86_abi_gen_CGContextStrokeRectWithWidth',
           '_CGDisplayMoveCursorToPoint': '__arm2x86_abi_gen_CGDisplayMoveCursorToPoint',
           '_CGDisplayScreenSize': '__arm2x86_abi_gen_CGDisplayScreenSize',
           '_CGEventGetUnflippedLocation': '__arm2x86_abi_gen_CGEventGetUnflippedLocation',
           '_CGFontGetFontBBox': '__arm2x86_abi_gen_CGFontGetFontBBox',
           '_CGLayerCreateWithContext': '__arm2x86_abi_gen_CGLayerCreateWithContext',
           '_CGLayerGetSize': '__arm2x86_abi_gen_CGLayerGetSize',
           '_CGPDFContextAddDestinationAtPoint': '__arm2x86_abi_gen_CGPDFContextAddDestinationAtPoint',
           '_CGPDFContextSetDestinationForRect': '__arm2x86_abi_gen_CGPDFContextSetDestinationForRect',
           '_CGPDFContextSetURLForRect': '__arm2x86_abi_gen_CGPDFContextSetURLForRect',
           '_CGPDFDocumentGetArtBox': '__arm2x86_abi_gen_CGPDFDocumentGetArtBox',
           '_CGPDFDocumentGetBleedBox': '__arm2x86_abi_gen_CGPDFDocumentGetBleedBox',
           '_CGPDFDocumentGetCropBox': '__arm2x86_abi_gen_CGPDFDocumentGetCropBox',
           '_CGPDFDocumentGetMediaBox': '__arm2x86_abi_gen_CGPDFDocumentGetMediaBox',
           '_CGPDFDocumentGetTrimBox': '__arm2x86_abi_gen_CGPDFDocumentGetTrimBox',
           '_CGPathAddEllipseInRect': '__arm2x86_abi_gen_CGPathAddEllipseInRect',
           '_CGPathAddRect': '__arm2x86_abi_gen_CGPathAddRect',
           '_CGPathAddRoundedRect': '__arm2x86_abi_gen_CGPathAddRoundedRect',
           '_CGPathContainsPoint': '__arm2x86_abi_gen_CGPathContainsPoint',
           '_CGPathCreateWithEllipseInRect': '__arm2x86_abi_gen_CGPathCreateWithEllipseInRect',
           '_CGPathCreateWithRoundedRect': '__arm2x86_abi_gen_CGPathCreateWithRoundedRect',
           '_CGPathGetCurrentPoint': '__arm2x86_abi_gen_CGPathGetCurrentPoint',
           '_CGPathGetPathBoundingBox': '__arm2x86_abi_gen_CGPathGetPathBoundingBox',
           '_CGPatternCreate': '__arm2x86_abi_gen_CGPatternCreate',
           '_CGRectCreateDictionaryRepresentation': '__arm2x86_abi_gen_CGRectCreateDictionaryRepresentation',
           '_CGRectDivide': '__arm2x86_abi_gen_CGRectDivide',
           '_CGShadingCreateAxial': '__arm2x86_abi_gen_CGShadingCreateAxial',
           '_CGShadingCreateAxialWithContentHeadroom': '__arm2x86_abi_gen_CGShadingCreateAxialWithContentHeadroom',
           '_CGShadingCreateRadial': '__arm2x86_abi_gen_CGShadingCreateRadial',
           '_CGShadingCreateRadialWithContentHeadroom': '__arm2x86_abi_gen_CGShadingCreateRadialWithContentHeadroom',
           '_CGSizeApplyAffineTransform': '__arm2x86_abi_gen_CGSizeApplyAffineTransform',
           '_CGSizeEqualToSize': '__arm2x86_abi_gen_CGSizeEqualToSize',
           '_CGWarpMouseCursorPosition': '__arm2x86_abi_gen_CGWarpMouseCursorPosition',
           '_CGWindowListCreateImageFromArray': '__arm2x86_abi_gen_CGWindowListCreateImageFromArray',
           '_CMTimeAbsoluteValue': '__arm2x86_abi_gen_CMTimeAbsoluteValue',
           '_CMTimeCodeFormatDescriptionCreate': '__arm2x86_abi_gen_CMTimeCodeFormatDescriptionCreate',
           '_CMTimeCodeFormatDescriptionGetFrameDuration': '__arm2x86_abi_gen_CMTimeCodeFormatDescriptionGetFrameDuration',
           '_CMTimeCompare': '__arm2x86_abi_gen_CMTimeCompare',
           '_CMTimeConvertScale': '__arm2x86_abi_gen_CMTimeConvertScale',
           '_CMTimeCopyAsDictionary': '__arm2x86_abi_gen_CMTimeCopyAsDictionary',
           '_CMTimeCopyDescription': '__arm2x86_abi_gen_CMTimeCopyDescription',
           '_CMTimeMake': '__arm2x86_abi_gen_CMTimeMake',
           '_CMTimeMakeFromDictionary': '__arm2x86_abi_gen_CMTimeMakeFromDictionary',
           '_CMTimeMakeWithEpoch': '__arm2x86_abi_gen_CMTimeMakeWithEpoch',
           '_CMTimeMakeWithSeconds': '__arm2x86_abi_gen_CMTimeMakeWithSeconds',
           '_CMTimeMaximum': '__arm2x86_abi_gen_CMTimeMaximum',
           '_CMTimeMinimum': '__arm2x86_abi_gen_CMTimeMinimum',
           '_CMTimeMultiply': '__arm2x86_abi_gen_CMTimeMultiply',
           '_CMTimeMultiplyByFloat64': '__arm2x86_abi_gen_CMTimeMultiplyByFloat64',
           '_CMTimeMultiplyByRatio': '__arm2x86_abi_gen_CMTimeMultiplyByRatio',
           '_CMTimeShow': '__arm2x86_abi_gen_CMTimeShow',
           '_CMTimeSubtract': '__arm2x86_abi_gen_CMTimeSubtract',
           '_CMVideoFormatDescriptionGetCleanAperture': '__arm2x86_abi_gen_CMVideoFormatDescriptionGetCleanAperture',
           '_CMVideoFormatDescriptionGetPresentationDimensions': '__arm2x86_abi_gen_CMVideoFormatDescriptionGetPresentationDimensions',
           '_CTFontCreateForString': '__arm2x86_abi_gen_CTFontCreateForString',
           '_CTFontCreateForStringWithLanguage': '__arm2x86_abi_gen_CTFontCreateForStringWithLanguage',
           '_CTFontDrawImageFromAdaptiveImageProviderAtPoint': '__arm2x86_abi_gen_CTFontDrawImageFromAdaptiveImageProviderAtPoint',
           '_CTFontGetBoundingRectsForGlyphs': '__arm2x86_abi_gen_CTFontGetBoundingRectsForGlyphs',
           '_CTFontGetMatrix': '__arm2x86_abi_gen_CTFontGetMatrix',
           '_CTFontGetOpticalBoundsForGlyphs': '__arm2x86_abi_gen_CTFontGetOpticalBoundsForGlyphs',
           '_CTFontGetTypographicBoundsForAdaptiveImageProvider': '__arm2x86_abi_gen_CTFontGetTypographicBoundsForAdaptiveImageProvider',
           '_CTFrameGetLineOrigins': '__arm2x86_abi_gen_CTFrameGetLineOrigins',
           '_CTFrameGetStringRange': '__arm2x86_abi_gen_CTFrameGetStringRange',
           '_CTFrameGetVisibleStringRange': '__arm2x86_abi_gen_CTFrameGetVisibleStringRange',
           '_CTFramesetterCreateFrame': '__arm2x86_abi_gen_CTFramesetterCreateFrame',
           '_CTLineGetBoundsWithOptions': '__arm2x86_abi_gen_CTLineGetBoundsWithOptions',
           '_CTLineGetImageBounds': '__arm2x86_abi_gen_CTLineGetImageBounds',
           '_CTLineGetStringIndexForPosition': '__arm2x86_abi_gen_CTLineGetStringIndexForPosition',
           '_CTLineGetStringRange': '__arm2x86_abi_gen_CTLineGetStringRange',
           '_CTRunDraw': '__arm2x86_abi_gen_CTRunDraw',
           '_CTRunGetAdvances': '__arm2x86_abi_gen_CTRunGetAdvances',
           '_CTRunGetBaseAdvancesAndOrigins': '__arm2x86_abi_gen_CTRunGetBaseAdvancesAndOrigins',
           '_CTRunGetGlyphs': '__arm2x86_abi_gen_CTRunGetGlyphs',
           '_CTRunGetImageBounds': '__arm2x86_abi_gen_CTRunGetImageBounds',
           '_CTRunGetPositions': '__arm2x86_abi_gen_CTRunGetPositions',
           '_CTRunGetStringIndices': '__arm2x86_abi_gen_CTRunGetStringIndices',
           '_CTRunGetStringRange': '__arm2x86_abi_gen_CTRunGetStringRange',
           '_CTRunGetTextMatrix': '__arm2x86_abi_gen_CTRunGetTextMatrix',
           '_CTRunGetTypographicBounds': '__arm2x86_abi_gen_CTRunGetTypographicBounds',
           '_CTTypesetterCreateLine': '__arm2x86_abi_gen_CTTypesetterCreateLine',
           '_CTTypesetterCreateLineWithOffset': '__arm2x86_abi_gen_CTTypesetterCreateLineWithOffset',
           '_CVImageBufferGetCleanRect': '__arm2x86_abi_gen_CVImageBufferGetCleanRect',
           '_CVImageBufferGetDisplaySize': '__arm2x86_abi_gen_CVImageBufferGetDisplaySize',
           '_CVImageBufferGetEncodedSize': '__arm2x86_abi_gen_CVImageBufferGetEncodedSize',
           '_DCSCopyTextDefinition': '__arm2x86_abi_gen_DCSCopyTextDefinition',
           '_DCSGetTermRangeInString': '__arm2x86_abi_gen_DCSGetTermRangeInString',
           '_HIDictionaryWindowShow': '__arm2x86_abi_gen_HIDictionaryWindowShow',
           '_NSAccessibilityPointInView': '__arm2x86_abi_gen_NSAccessibilityPointInView',
           '_NSCopyBits': '__arm2x86_abi_gen_NSCopyBits',
           '_NSDivideRect': '__arm2x86_abi_gen_NSDivideRect',
           '_NSDottedFrameRect': '__arm2x86_abi_gen_NSDottedFrameRect',
           '_NSDrawBitmap': '__arm2x86_abi_gen_NSDrawBitmap',
           '_NSDrawButton': '__arm2x86_abi_gen_NSDrawButton',
           '_NSDrawColorTiledRects': '__arm2x86_abi_gen_NSDrawColorTiledRects',
           '_NSDrawDarkBezel': '__arm2x86_abi_gen_NSDrawDarkBezel',
           '_NSDrawGrayBezel': '__arm2x86_abi_gen_NSDrawGrayBezel',
           '_NSDrawGroove': '__arm2x86_abi_gen_NSDrawGroove',
           '_NSDrawLightBezel': '__arm2x86_abi_gen_NSDrawLightBezel',
           '_NSDrawNinePartImage': '__arm2x86_abi_gen_NSDrawNinePartImage',
           '_NSDrawTiledRects': '__arm2x86_abi_gen_NSDrawTiledRects',
           '_NSDrawWhiteBezel': '__arm2x86_abi_gen_NSDrawWhiteBezel',
           '_NSDrawWindowBackground': '__arm2x86_abi_gen_NSDrawWindowBackground',
           '_NSEraseRect': '__arm2x86_abi_gen_NSEraseRect',
           '_NSFrameRect': '__arm2x86_abi_gen_NSFrameRect',
           '_NSFrameRectWithWidth': '__arm2x86_abi_gen_NSFrameRectWithWidth',
           '_NSFrameRectWithWidthUsingOperation': '__arm2x86_abi_gen_NSFrameRectWithWidthUsingOperation',
           '_NSHighlightRect': '__arm2x86_abi_gen_NSHighlightRect',
           '_NSRangeFromString': '__arm2x86_abi_gen_NSRangeFromString',
           '_NSReadPixel': '__arm2x86_abi_gen_NSReadPixel',
           '_NSShowAnimationEffect': '__arm2x86_abi_gen_NSShowAnimationEffect',
           '_NSStringFromRange': '__arm2x86_abi_gen_NSStringFromRange',
           '_SKSearchResultsGetInfoInRange': '__arm2x86_abi_gen_SKSearchResultsGetInfoInRange',
           '___CFRangeMake': '__arm2x86_abi_gen___CFRangeMake',
           '_proc_signal_delegate': '__arm2x86_abi_gen_proc_signal_delegate',
           '_proc_terminate_delegate': '__arm2x86_abi_gen_proc_terminate_delegate',
           '_NSIntegralRect': '__arm2x86_abi_gen_NSIntegralRect',
           '_NSIntegralRectWithOptions': '__arm2x86_abi_gen_NSIntegralRectWithOptions',
           '_NSIntersectionRange': '__arm2x86_abi_gen_NSIntersectionRange',
           '_NSIntersectionRect': '__arm2x86_abi_gen_NSIntersectionRect',
           '_NSIntersectsRect': '__arm2x86_abi_gen_NSIntersectsRect',
           '_NSIsEmptyRect': '__arm2x86_abi_gen_NSIsEmptyRect',
           '_NSMouseInRect': '__arm2x86_abi_gen_NSMouseInRect',
           '_NSOffsetRect': '__arm2x86_abi_gen_NSOffsetRect',
           '_NSPointFromString': '__arm2x86_abi_gen_NSPointFromString',
           '_NSRectClip': '__arm2x86_abi_gen_NSRectClip',
           '_NSRectFill': '__arm2x86_abi_gen_NSRectFill',
           '_NSRectFillUsingOperation': '__arm2x86_abi_gen_NSRectFillUsingOperation',
           '_NSRectFromString': '__arm2x86_abi_gen_NSRectFromString',
           '_NSSizeFromString': '__arm2x86_abi_gen_NSSizeFromString',
           '_NSStringFromPoint': '__arm2x86_abi_gen_NSStringFromPoint',
           '_NSStringFromRect': '__arm2x86_abi_gen_NSStringFromRect',
           '_NSStringFromSize': '__arm2x86_abi_gen_NSStringFromSize',
           '_NSUnionRange': '__arm2x86_abi_gen_NSUnionRange',
           '_NSUnionRect': '__arm2x86_abi_gen_NSUnionRect',
           '_SecTaskCreateWithAuditToken': '__arm2x86_abi_gen_SecTaskCreateWithAuditToken',



           '_swift_getObjCClassMetadata': '__arm2x86_abi_swift_getObjCClassMetadata',
           '_swift_getObjectType': '__arm2x86_abi_swift_getObjectType',
           '_swift_updateClassMetadata': '__arm2x86_abi_swift_updateClassMetadata',
           '_swift_updateClassMetadata2': '__arm2x86_abi_swift_updateClassMetadata2',
           '_swift_getObjCClassFromMetadata': '__arm2x86_abi_swift_getObjCClassFromMetadata',

           '_objc_opt_self': '__arm2x86_abi_objc_opt_self',
           '_objc_opt_class': '__arm2x86_abi_objc_opt_class',
           '_objc_opt_new': '__arm2x86_abi_objc_opt_new',
           '_objc_opt_isKindOfClass': '__arm2x86_abi_objc_opt_isKindOfClass',
           '_objc_opt_respondsToSelector': '__arm2x86_abi_objc_opt_respondsToSelector',



           '_objc_alloc': '__arm2x86_abi_objc_alloc',
           '_objc_alloc_init': '__arm2x86_abi_objc_alloc_init',
           '_objc_allocWithZone': '__arm2x86_abi_objc_allocWithZone',
           '_CFUUIDGetUUIDBytes': '__arm2x86_abi_CFUUIDGetUUIDBytes',
           '_CFUUIDCreateFromUUIDBytes': '__arm2x86_abi_CFUUIDCreateFromUUIDBytes',
           '_SLSManagedDisplayIteratorGetBounds': '__arm2x86_abi_SLSManagedDisplayIteratorGetBounds',
           '_SLSWindowIteratorGetBounds': '__arm2x86_abi_SLSWindowIteratorGetBounds',
           '_SLSWindowIteratorGetScreenRect': '__arm2x86_abi_SLSWindowIteratorGetScreenRect',
           '_SLSWindowIteratorGetFrameBounds': '__arm2x86_abi_SLSWindowIteratorGetFrameBounds',
           '_SLSWindowIteratorGetLastNonEmptyFrameBounds': '__arm2x86_abi_SLSWindowIteratorGetLastNonEmptyFrameBounds',

           '_SSLGetSupportedCiphers': '__arm2x86_abi_SSLGetSupportedCiphers', '_SSLSetEnabledCiphers': '__arm2x86_abi_SSLSetEnabledCiphers',
           '_SSLGetNegotiatedCipher': '__arm2x86_abi_SSLGetNegotiatedCipher',

           '_curl_easy_setopt': '__arm2x86_abi_curl_easy_setopt', '_curl_easy_getinfo': '__arm2x86_abi_curl_easy_getinfo',

           '__availability_version_check': '__arm2x86_abi_availability_version_check',



           '_CMTimeGetSeconds': '__arm2x86_abi_CMTimeGetSeconds', '_CMTimeAdd': '__arm2x86_abi_CMTimeAdd',
           '_CGAffineTransformEqualToTransform': '__arm2x86_abi_CGAffineTransformEqualToTransform',
           '_CGRectEqualToRect': '__arm2x86_abi_CGRectEqualToRect',
           '___sincos_stret': '__arm2x86_sincos_stret', '___sincosf_stret': '__arm2x86_sincosf_stret',
           '___sincospi_stret': '__arm2x86_sincospi_stret', '___sincospif_stret': '__arm2x86_sincospif_stret',
           '__ZNSt3__19to_stringEi': '__arm2x86_cxx_to_string_i',
           '__ZNSt3__19to_stringEl': '__arm2x86_cxx_to_string_l',
           '__ZNSt3__19to_stringEm': '__arm2x86_cxx_to_string_m',
           '__ZNSt3__19to_stringEx': '__arm2x86_cxx_to_string_x',
           '__ZNSt3__19to_stringEy': '__arm2x86_cxx_to_string_y',
           '__ZNSt3__19to_stringEf': '__arm2x86_cxx_to_string_f',
           '__ZNSt3__19to_stringEd': '__arm2x86_cxx_to_string_d',
           '__ZNSt3__1plIcNS_11char_traitsIcEENS_9allocatorIcEEEENS_12basic_stringIT_T0_T1_EEPKS6_RKS9_': '__arm2x86_cxx_plus_cstr_string'}

    XIN = {}
    for _n in [n for n in range(29) if n != 18]:
        CXX[f'_objc_retain_x{_n}'] = '__arm2x86_objc_retain_xin'; XIN[f'_objc_retain_x{_n}'] = _n
        CXX[f'_objc_release_x{_n}'] = '__arm2x86_objc_release_xin'; XIN[f'_objc_release_x{_n}'] = _n

        CXX[f'_swift_retain_x{_n}'] = '__arm2x86_swift_retain_xin'; XIN[f'_swift_retain_x{_n}'] = _n
        CXX[f'_swift_release_x{_n}'] = '__arm2x86_swift_release_xin'; XIN[f'_swift_release_x{_n}'] = _n
    xin_slots = {sl_: {'sym': CXX[sy_], 'argc': 0, 'args': '', 'ret': 'void', 'rf': 1, 'va': 1, 'xin': XIN[sy_]}
                 for sl_, sy_ in slot_sym.items() if sy_ in XIN}
    for stub, slot in native_stub_slot.items():
        if slot_sym.get(slot) in CXX:
            binds[stub] = {'sym': CXX[slot_sym[slot]], 'argc': 0, 'args': '', 'ret': 'void', 'rf': 1, 'va': 1}
            if slot_sym[slot] in XIN: binds[stub]['xin'] = XIN[slot_sym[slot]]



    cand = {s: slot_sym[sl] for s, sl in native_stub_slot.items() if slot_sym.get(sl, '').startswith('__ZN')}
    dem = dict(zip(sorted(set(cand.values())), subprocess.run(['xcrun', 'c++filt', '-_'], input='\n'.join(sorted(set(cand.values()))),
                                                              capture_output=True, text=True, check=True).stdout.splitlines()))
    thisret = {s for s, sym in cand.items() if ctor_dtor(dem.get(sym, ''))}
    noop = {s for s, sl in native_stub_slot.items() if slot_sym.get(sl) == '___chkstk_darwin'}
    noop |= {sl for sl, sym in slot_sym.items() if sym == '___chkstk_darwin'}
    for s in noop: binds.pop(s, None)

    asm_map = x86_asm_names({sym[1:] for sym in set(slot_sym.values()) if sym.startswith('_') and sym[1:] in sig})
    for b_ in binds.values():
        if not b_.get('rf') and b_['sym'] in asm_map: b_['sym'] = asm_map[b_['sym']]
    print(f'asm names: {len(asm_map)} imports have a different x86-64 symbol: {sorted(asm_map.items())[:12]}')
    print(f'noop: {len(noop)} ___chkstk_darwin stubs + GOT slots: their calls lift to nothing (the arm64 stack has a guard page)')
    for s in thisret: binds.pop(s, None)
    print(f'thisret: {len(thisret)} native constructor/destructor imports return `this` (of {len(cand)} C++ imports)')

    stubdir = os.path.join(out, 'stubfn'); os.makedirs(stubdir, exist_ok=True)
    stub_specs = []
    for img in images:
        for s, lines in img['stub_lines'].items():



            if s in aliases or s in binds or len(lines) not in (3, 4): continue
            p = os.path.join(stubdir, f'{s:x}.txt'); open(p, 'w').write('\n'.join(lines) + '\n'); stub_specs.append(p)
            known.add(s)
    if thisret - known: raise SystemExit(f'{len(thisret - known)} ctor/dtor stubs could not be lifted (not 3 or 4 instructions)')




    lifted_stubs = {int(os.path.basename(p_)[:-4], 16) for p_ in stub_specs}




    async_stubs = set()
    for img_ in images:
        for _, ls_ in img_['fsegs']:
            if not ls_: continue
            ps_ = [abi_scan.parse_line(l_) for l_ in ls_[:3]]
            if not any(p_ and p_[1] == 'orr' and p_[2].replace(' ', '') == 'x29,x29,#0x1000000000000000' for p_ in ps_): continue
            for l_ in ls_:
                p_ = abi_scan.parse_line(l_)
                if p_ and p_[1] == 'b':
                    t_ = abi_scan._target(p_[2])
                    if t_ in native_stub_slot: async_stubs.add(t_)




    async_tu = {v_[:-2] for v_ in slot_sym.values() if v_.endswith('Tu')}


    async_effect = swift_async_effect_symbols({slot_sym.get(native_stub_slot[s_], '')
                    for s_ in async_stubs if s_ in native_stub_slot
                    and slot_sym.get(native_stub_slot[s_], '').startswith('_$s')
                    and not slot_sym.get(native_stub_slot[s_], '').endswith('To')
                    and slot_sym.get(native_stub_slot[s_], '') not in async_tu})
    stub_cc = {s_: native_stub_calling_convention(slot_sym.get(sl_, ''),
                    async_tu=async_tu, async_effect=slot_sym.get(sl_, '') in async_effect)
               for s_, sl_ in native_stub_slot.items() if s_ in lifted_stubs and s_ not in thisret}
    print(f'stub cc: {sum(1 for v_ in stub_cc.values() if v_ == 3)} Swift ASYNC (swifttailcc) + '
          f'{sum(1 for v_ in stub_cc.values() if v_ == 2)} Swift (swiftcc) + {sum(1 for v_ in stub_cc.values() if v_ == 1)} C '
          f'untyped imports through the native adapter')
    print(f'binds: {len(binds)} typed natives, {len(stub_specs)} stubs lifted to the native adapter, {len(aliases)} stubs -> '
          f'translated functions, {len(missing)} internal symbols MISSING {missing[:5]}')



    t0 = time.time(); fmap = {}
    for img in images:
        for _, ls in img['fsegs']: fmap[int(re.match(r'^\s*([0-9a-f]+):', ls[0]).group(1), 16)] = ls
    why = {}

    stub_reads = {}
    for st_, b_ in binds.items():
        if b_.get('rf'): continue
        ni = nf = 0; rr = set()
        for c_ in b_.get('args', ''):
            if c_ == 'i':
                if ni < 8: rr.add(f'x{ni}')
                ni += 1
            else:
                if nf < 8: rr.add(f'v{nf}')
                nf += 1
        stub_reads[st_] = rr





    for st_, cc_ in stub_cc.items():
        if cc_ == 2 and st_ not in stub_reads:
            stub_reads[st_] = abi_scan.UNK | {'x8'}
    prev_nonabi = None
    if os.path.exists(os.path.join(out, 'nonabi.txt')):
        prev_nonabi = {int(l.split()[0], 16) for l in open(os.path.join(out, 'nonabi.txt')) if l.strip()}


    import hashlib, pickle

    jtab = image_jump_tables(images, fmap)
    print(f'abi: {len(jtab)} jump tables resolved to their cases', flush=True)
    hk = hashlib.sha256(open(os.path.join(S, 'abi_scan.py'), 'rb').read())
    hk.update(repr(sorted(jtab.items())).encode())
    for a_ in sorted(fmap): hk.update(f'{a_:x}\n'.encode()); hk.update('\n'.join(fmap[a_]).encode())
    hk.update(repr((sorted(known), sorted(aliases.items()), sorted((k_, sorted(v_)) for k_, v_ in stub_reads.items()))).encode())
    hk = hk.hexdigest(); cache_ = os.path.join(out, 'abi_cache.pkl')
    hit = pickle.load(open(cache_, 'rb')) if os.path.exists(cache_) else None
    if hit and hit[0] == hk:
        nonabi, why = hit[1], hit[2]; print('abi: cached (inputs identical)')
    else:
        nonabi = abi_scan.classify(fmap, known, aliases, why, stub_reads, jobs=jobs, jt=jtab)
        pickle.dump((hk, nonabi, why), open(cache_ + '.tmp', 'wb')); os.replace(cache_ + '.tmp', cache_)









    hfa_syms = {'__arm2x86_abi_CGDisplayBounds', '__arm2x86_abi_CAFrameRateRangeMake',
                '__arm2x86_abi_SLSManagedDisplayIteratorGetBounds', '__arm2x86_abi_SLSWindowIteratorGetBounds',
                '__arm2x86_abi_SLSWindowIteratorGetScreenRect',
                '__arm2x86_abi_SLSWindowIteratorGetFrameBounds', '__arm2x86_abi_SLSWindowIteratorGetLastNonEmptyFrameBounds',
                '__arm2x86_sincos_stret', '__arm2x86_sincosf_stret', '__arm2x86_sincospi_stret', '__arm2x86_sincospif_stret'}
    hfa_stubs = {s_ for s_, b_ in binds.items() if b_.get('sym') in hfa_syms}
    if hfa_stubs:
        _blpat = re.compile(r'\bbl\s+0x([0-9a-f]+)')
        _add = set()
        for a_, ls_ in fmap.items():
            if a_ in nonabi: continue
            for l_ in ls_:
                m_ = _blpat.search(l_)
                if m_ and int(m_.group(1), 16) in hfa_stubs: _add.add(a_); break
        for a_ in _add:
            why.setdefault(a_, 'calls an HFA-returning native: the {x0,v0} return contract would truncate v1-v3')
        nonabi |= _add
        print(f'abi: {len(_add)} callers of an HFA-returning native -> full register file (of {len(hfa_stubs)} such stubs)')


    relift = set()
    if prev_nonabi is not None and prev_nonabi != nonabi:
        delta = nonabi ^ prev_nonabi
        relift |= delta
        for a_, ls_ in fmap.items():
            for ln_ in ls_:
                m_ = re.search(r'\t(?:bl|b)\t(0x[0-9a-f]+)', ln_)
                if m_ and aliases.get(int(m_.group(1), 16), int(m_.group(1), 16)) in delta: relift.add(a_); break
        print(f'abi: {len(delta)} functions changed contract since the last run -> {len(relift)} functions to re-lift')
    if os.environ.get('ARM2X86_RELIFT'):
        relift |= {int(l.split()[0], 16) for l in open(os.environ['ARM2X86_RELIFT']) if l.strip()}


    CB_ = re.compile(r'^\s*([0-9a-f]+):\s+(?:b\.\w+|bc\.\w+|cbz|cbnz|tbz|tbnz)\s+.*?0x([0-9a-f]+)\s*$')
    ctail = set()
    for a_, ls_ in fmap.items():
        e_ = int(re.match(r'^\s*([0-9a-f]+):', ls_[-1]).group(1), 16) + 4
        for l_ in ls_:
            m_ = CB_.match(l_)
            if m_:
                t_ = int(m_.group(2), 16)
                if not (a_ <= t_ < e_) and t_ in known and t_ not in nonabi: ctail.add(t_)
    for t_ in ctail: nonabi.add(t_); why[t_] = 'conditional tail-branch target (split fragment)'
    print(f'abi: {len(ctail)} conditional tail-branch targets moved to the full register file')



    xr_sum = {} if os.environ.get('ARM2X86_XRTRIM') == '0' else abi_scan.xr_summaries(fmap, nonabi, aliases)
    xr_texts = {a_: '\n'.join(fmap[a_]) + '\n' for a_ in xr_sum}
    print(f'abi: {len(xr_sum)} of {len(nonabi)} off-contract functions move only the registers they name '
          f'(mean {sum(bin(m_).count("1") for m_ in xr_sum.values()) / max(1, len(xr_sum)):.1f} of 61)')

    for f_, e_ in EHF.items():
        aset = {int(re.match(r'^\s*([0-9a-f]+):', l_).group(1), 16) for l_ in fmap.get(f_, ())}
        if not aset: eh_bad.append(f'0x{f_:x} has an LSDA but is not a lifted function'); continue
        for _, _, lp_, _ in e_['sites']:
            if lp_ and lp_ not in aset: eh_bad.append(f'0x{f_:x}: landing pad 0x{lp_:x} outside the function')
    if eh_bad: raise SystemExit(f'eh: {len(eh_bad)} unsupported: {eh_bad[:8]}')
    ae_ = abi_scan.async_entries(fmap, why)
    async_set = set(ae_)

    ae_rep = next(((a_, '\n'.join(fmap[a_]) + '\n') for a_ in ae_ if a_ in fmap
                   and any((p_ := abi_scan.parse_line(l_)) and p_[1] == 'br' for l_ in fmap[a_])), None)
    del fmap
    open(os.path.join(out, 'nonabi.txt'), 'w').write(''.join(f'{a:x} {why.get(a, "")}\n' for a in sorted(nonabi)))
    print(f'abi: {len(nonabi)} functions off the AAPCS64 contract -> full register file ({time.time() - t0:.0f} s, nonabi.txt)')




    t0 = time.time(); seen, reps = set(), {}



    def pad_kind(cl):
        return tuple(sorted({'cleanup' if f == 0 else 'filter0' if f < 0 and not t else 'filterN' if f < 0
                             else 'catchall' if t is None else 'catch' for f, t in cl} or {'cleanup'}))
    eh_pick, eh_seen = set(), set()
    for f_, e_ in sorted(EHF.items()):
        for _, _, lp_, cl_ in e_['sites']:
            k_ = pad_kind(cl_)
            if lp_ and k_ not in eh_seen: eh_seen.add(k_); eh_pick.add(f_)
    eh_reps = {}
    for img in images:
        for _, ls in img['fsegs']:
            if eh_pick:
                a_ = int(re.match(r'^\s*([0-9a-f]+):', ls[0]).group(1), 16)
                if a_ in eh_pick: eh_reps[a_] = '\n'.join(ls) + '\n'
            for ln in ls:
                sh_ = insn_shape(ln)
                if sh_ and sh_ not in seen:
                    seen.add(sh_); a0 = int(re.match(r'^\s*([0-9a-f]+):', ls[0]).group(1), 16); reps[a0] = '\n'.join(ls) + '\n'
    items = sorted({**xr_texts, **reps}.items()); step = max(1, len(items) // (jobs * 4))
    bad = []
    with ProcessPoolExecutor(jobs) as ex:
        for part in ex.map(preflight_chunk, [(items[i:i + step], known, binds, aliases, nonabi, xr_sum) for i in range(0, len(items), step)]):
            bad += part
    open(os.path.join(out, 'preflight.txt'), 'w').write(''.join(f'{a:x} {m}\n' for a, m in bad))
    print(f'preflight: {len(seen)} instruction shapes, {len(reps)} functions lifted, {len(bad)} FAILED ({time.time() - t0:.0f} s, preflight.txt)')
    if bad:
        import collections
        for m, n in collections.Counter(re.sub(r'0x[0-9a-f]+|\b[0-9a-f]{8,}\b', 'A', m) for _, m in bad).most_common(25): print(f'  {n:5d}  {m}')
        if os.environ.get('ARM2X86_PREFLIGHT') != 'warn':
            raise SystemExit('preflight FAILED — fix the lifter first (or ARM2X86_PREFLIGHT=warn to build past it)')



    t0 = time.time()
    arm2x86.ALIASES.clear(); arm2x86.ALIASES.update(aliases); arm2x86.NONABI.clear(); arm2x86.NONABI.update(nonabi)
    arm2x86.xr_sum_load(xr_sum)
    arm2x86.EH.clear(); arm2x86.EH.update({a_: EHF[a_] for a_ in eh_reps})
    arm2x86.THISRET.clear(); arm2x86.THISRET.update(thisret)
    arm2x86.NOOP_CALLS.clear(); arm2x86.NOOP_CALLS.update(noop)
    arm2x86.XIN_SLOTS.clear(); arm2x86.XIN_SLOTS.update(xin_slots)
    arm2x86.STUB_CC.clear(); arm2x86.STUB_CC.update(stub_cc)
    arm2x86.ASYNC_FNS.clear(); arm2x86.ASYNC_FNS.update(async_set)
    texts = {a_: t_ for a_, t_ in reps.items() if a_ not in {b_ for b_, _ in bad}}
    texts.update(eh_reps)
    if ae_rep: texts[ae_rep[0]] = ae_rep[1]

    cc_reps = {min((a_ for a_, v_ in stub_cc.items() if v_ == c_), default=None) for c_ in (1, 2, 3)} - {None}
    texts.update({int(os.path.basename(p_)[:-4], 16): open(p_).read() for p_ in stub_specs
                  if int(os.path.basename(p_)[:-4], 16) in thisret | cc_reps})
    vparts, _ = assemble([texts[a_] for a_ in sorted(texts)], known, binds)
    arm2x86.EH.clear(); arm2x86.THISRET.clear(); arm2x86.NOOP_CALLS.clear(); arm2x86.XIN_SLOTS.clear(); arm2x86.STUB_CC.clear(); arm2x86.ASYNC_FNS.clear()
    vll = os.path.join(out, 'preflight.ll'); open(vll, 'w').write('\n'.join(vparts))
    vr = subprocess.run([f'{LLVM}/opt', '-passes=verify', '-disable-output', vll], capture_output=True, text=True)
    print(f'preflight module: {len(texts)} functions ({len(eh_reps)} landing-pad shapes {sorted(eh_seen)}), '
          f'LLVM verifier {"OK" if vr.returncode == 0 else "REFUSED"} ({time.time() - t0:.0f} s)')
    if vr.returncode:
        print(vr.stderr[:3000]); raise SystemExit('preflight module REFUSED by the LLVM verifier — fix the lifter first')



    import hashlib
    fp = hashlib.sha256()
    for f_ in ('arm2x86.py', 'xlat.py', 'xlat2.py', 'abi_scan.py', 'sigdb.json', 'split_fns.py', 'rebase_macho.py', 'eh.py',
               'vendor/libc++.1.0.dylib'):
        fp.update(open(os.path.join(S, f_), 'rb').read())
    fp = fp.hexdigest()[:16]
    stamp = os.path.join(out, 'shards', 'FINGERPRINT')
    old_o = [f_ for f_ in (os.listdir(os.path.join(out, 'shards')) if os.path.isdir(os.path.join(out, 'shards')) else []) if f_.endswith('.o')]
    if old_o:
        prev = open(stamp).read().split('\n')[-2].split()[0] if os.path.exists(stamp) and open(stamp).read().strip() else 'none'
        if prev != fp:
            print(f'lifter {prev} -> {fp}: shards recompile only where their IR changed')
    os.makedirs(os.path.join(out, 'shards'), exist_ok=True)
    with open(stamp, 'a') as f_: f_.write(f'{fp} {time.strftime("%Y-%m-%d %H:%M:%S")} {os.environ.get("ARM2X86_REUSE_SHARDS", "fresh")}\n')

    specs = []
    for img in images:
        fd = os.path.join(img['dir'], 'fn'); os.makedirs(fd, exist_ok=True)
        for _, ls in img['fsegs']:
            a0 = int(re.match(r'^\s*([0-9a-f]+):', ls[0]).group(1), 16)
            p = os.path.join(fd, f'{a0:x}.txt'); open(p, 'w').write('\n'.join(ls) + '\n'); specs.append((p, len(ls)))
        img['fsegs'] = None

    specs += [(p, sum(1 for _ in open(p))) for p in stub_specs]
    target = 60000



    hot_target = 8000
    hot = set()
    if os.environ.get('ARM2X86_HOT_LIST'):
        for ln in open(os.environ['ARM2X86_HOT_LIST']):
            w = ln.split()
            if w and w[0].startswith('fn_'): hot.add(int(w[0][3:], 16))
    def _pack(sp, tgt):
        out_, cur_, n_ = [], [], 0
        for p, c in sp:
            cur_.append(p); n_ += c
            if n_ >= tgt: out_.append(cur_); cur_, n_ = [], 0
        if cur_: out_.append(cur_)
        return out_
    _addr = lambda p: int(os.path.basename(p)[:-4], 16) if os.path.basename(p)[:-4].isalnum() else -1
    hot_specs = [x for x in specs if _addr(x[0]) in hot]
    shards = _pack(hot_specs, hot_target) + _pack([x for x in specs if _addr(x[0]) not in hot], target)
    n_hot = len(_pack(hot_specs, hot_target))
    if hot:
        print(f'hot list: {len(hot_specs)} of {len(hot)} listed functions in {n_hot} hot shards first', flush=True)
        with open(os.path.join(out, 'hot_list.txt.tmp'), 'w') as f_: f_.write(''.join(f'fn_{a_:x}\n' for a_ in sorted(hot)))
        os.replace(os.path.join(out, 'hot_list.txt.tmp'), os.path.join(out, 'hot_list.txt'))




    tier = os.environ.get('ARM2X86_TIER')
    hotonly_base = os.environ.get('ARM2X86_HOTONLY_BASE')
    if tier and tier not in ('-O1', '-O0'): raise SystemExit(f'ARM2X86_TIER={tier}: want -O1 or -O0')
    if (tier or hotonly_base) and not hot_specs:
        raise SystemExit('ARM2X86_TIER / ARM2X86_HOTONLY_BASE need ARM2X86_HOT_LIST naming functions of this image')
    if hotonly_base and os.path.realpath(hotonly_base) == os.path.realpath(out):
        raise SystemExit('ARM2X86_HOTONLY_BASE is this build\'s own output dir — the base must be another build')
    t_llc = os.environ.get('ARM2X86_TIER_LLC', '-O2')
    if t_llc not in ('-O2', '-O1', '-O0'): raise SystemExit(f'ARM2X86_TIER_LLC={t_llc}: want -O2, -O1 or -O0')
    plans = [('hot' if k_ < n_hot else f'cold:{tier}:{t_llc}') if tier else ('hot' if k_ < n_hot and hotonly_base else None)
             for k_ in range(len(shards))]
    sd = os.path.join(out, 'shards'); os.makedirs(sd, exist_ok=True)
    print(f'{len(specs)} functions in {len(shards)} shards on {jobs} workers', flush=True)
    objs, t = [None] * len(shards), time.time()
    with ProcessPoolExecutor(jobs) as ex:


        import pickle
        if relift:
            gone = 0
            for k, ps in enumerate(shards):
                if any(int(os.path.basename(p_)[:-4], 16) in relift for p_ in ps) and os.path.exists(os.path.join(sd, f'shard{k:04d}.o')):
                    os.remove(os.path.join(sd, f'shard{k:04d}.o')); gone += 1
            print(f'invalidated {gone} shards for re-lift', flush=True)
        shard_jobs = [(k, ps, known, binds, aliases, nonabi, sd, cpu,
                       {a_: EHF[a_] for a_ in (int(os.path.basename(p_)[:-4], 16) for p_ in ps) if a_ in EHF}, thisret, noop,
                       {a_: stub_cc[a_] for a_ in (int(os.path.basename(p_)[:-4], 16) for p_ in ps) if a_ in stub_cc},
                       tuple(a_ for a_ in (int(os.path.basename(p_)[:-4], 16) for p_ in ps) if a_ in async_set), xin_slots,
                       xr_sum,
                       plans[k])
                      for k, ps in enumerate(shards)]
        with open(os.path.join(out, 'jobs.pkl.tmp'), 'wb') as f_: pickle.dump(shard_jobs, f_)
        os.replace(os.path.join(out, 'jobs.pkl.tmp'), os.path.join(out, 'jobs.pkl'))
        if hotonly_base:
            import hotonly
            objs = hotonly.run_shards(ex, shard_jobs, n_hot, os.path.abspath(hotonly_base), lift_shard)
        else:
            futs = [ex.submit(lift_shard, j) for j in shard_jobs]; n_reused, n_built = 0, []
            for i, f in enumerate(futs):
                k, o, nf, dt, sz = f.result(); objs[k] = o
                if sz == -1: n_reused += 1
                else: n_built.append(k)
                if sz != -1 and (len(n_built) <= 20 or i == len(shards) - 1):
                    print(f'  shard {k}: {nf} fns, {sz >> 20} MB IR, opt+llc {dt:.0f} s  [{i + 1}/{len(shards)} at {time.time() - t:.0f} s]', flush=True)
    if not hotonly_base:
        print(f'shards: {n_reused} reused (IR identical), {len(n_built)} recompiled {n_built[:20]}', flush=True)

    entry = None if bundle else mm['lo'] + mm['entryoff']


    subst_paths = set(SUBST.values())
    lib_order = [i for i in images[1:] if i['orig'] in subst_paths] + [i for i in images[1:] if i['orig'] not in subst_paths]
    inits = [a for img in lib_order for a in img['inits']] + images[0]['inits']



    _adecl = next(l_ for l_ in arm2x86._module_head().splitlines() if l_.startswith('declare') and '@__arm2x86_native_adapter(' in l_)
    gm = [arm2x86._module_head().replace('define i64 @__arm2x86_call_arm(', 'define linkonce_odr i64 @__arm2x86_call_arm(')
          .replace(_adecl + '\n', ''), '@__arm2x86_ic_abi = constant i32 2']
    fnmap = {a: f'fn_{a:x}' for a in known}
    thunked = set()
    declared = set()
    for a, b in binds.items():
        if arm2x86.bind_is_fp(b):
            if b['sym'] not in thunked:
                gm.append(arm2x86.bind_thunk(b['sym'], b['ret'], arm2x86.bind_kinds(b))); thunked.add(b['sym'])


                if b['sym'] not in declared:
                    gm.append(f'declare {b["ret"]} @{b["sym"]}({", ".join(arm2x86.BIND_TY[c] for c in arm2x86.bind_kinds(b))}){_rt(b["sym"])}')
                    declared.add(b['sym'])
            fnmap[a] = f'__arm2x86_bindthunk_{b["sym"]}'
        else:
            fnmap[a] = b['sym']
    for a, nm in sorted(fnmap.items()):
        if nm.startswith('fn_'): gm.append(f'declare {ABI_RET} @{nm}({arm2x86.ABI_PARAMS})')
        elif nm not in declared and not nm.startswith('__arm2x86_bindthunk_'):
            b = binds[a]; gm.append(f'declare {b["ret"]} @{nm}({", ".join(arm2x86.BIND_TY[c] for c in arm2x86.bind_kinds(b))}){_rt(nm)}')
            declared.add(nm)
    rows = ', '.join(f'{{ i64, ptr }} {{ i64 {a}, ptr @{n} }}' for a, n in sorted(fnmap.items()))
    gm.append(f'@__arm2x86_fnmap = constant [{len(fnmap)} x {{ i64, ptr }}] [{rows}]')
    gm.append(f'@__arm2x86_fnmap_n = constant i64 {len(fnmap)}')






    rfc = sorted({b['sym'] for b in list(binds.values()) + list(xin_slots.values()) if b.get('rf')})
    gm.append(f'@__arm2x86_rfcallees = constant [{len(rfc)} x ptr] '
              f'[{", ".join(f"ptr @{s}" for s in rfc)}]' if rfc else
              '@__arm2x86_rfcallees = constant [0 x ptr] zeroinitializer')
    gm.append(f'@__arm2x86_rfcallees_n = constant i64 {len(rfc)}')

    gm.append(f'@__arm2x86_async_entries = constant [{len(ae_)} x i64] [{", ".join(f"i64 {a_}" for a_ in ae_)}]' if ae_ else
              '@__arm2x86_async_entries = constant [0 x i64] zeroinitializer')
    gm.append(f'@__arm2x86_async_entries_n = constant i64 {len(ae_)}')
    print(f'async entries: {len(ae_)} guest functions are entered with the Swift async convention (callback trampolines return retq $8)')












    exp_wrap, exp_addrs = [], []



    RESERVED = {'__mh_execute_header', '__mh_dylib_header', '__mh_bundle_header', '_main',
                '_NXArgc', '_NXArgv', '_environ', '___progname', 'dyld_stub_binder'}
    if bundle or os.environ.get('ARM2X86_EXPORTS') == '1':
        for nm, a in sorted(images[0]['exports'].items()):
            if a not in known or nm in RESERVED: continue
            exp_addrs.append(a)
            c = nm[1:] if nm.startswith('_') else nm
            exp_wrap.append(
                f'unsigned long {c}(unsigned long a0, unsigned long a1, unsigned long a2, unsigned long a3, '
                f'unsigned long a4, unsigned long a5) {{ __arm2x86_ensure_stack(); '
                f'return x_fn_{a:x}(a0, a1, a2, a3, a4, a5, 0, 0); }}')

        data_ex = sorted((n, a) for n, a in images[0]['exports'].items()
                         if a not in known and n not in RESERVED)
        for nm, a in data_ex:
            s = nm if nm.startswith('_') else '_' + nm
            gm.append(f'module asm ".globl {s}"'); gm.append(f'module asm "{s} = 0x{a:x}"')
        print(f'exports: {len(exp_wrap)} functions wrapped, {len(data_ex)} data symbols at their guest address'
              + (f' {[n for n, _ in data_ex][:5]}' if data_ex else ''))




        osec = images[0]['osec']
        runtime_reach = any(osec[k_][1] for k_ in ('__objc_classlist', '__objc_catlist', '__swift5_proto', '__swift5_types'))
        if bundle and not exp_wrap and not data_ex and not runtime_reach:
            raise SystemExit('a bundle/dylib with no export and no ObjC/Swift class is unreachable — refusing')
    for a in sorted(set(([entry] if entry is not None else []) + inits + exp_addrs)):
        if a in known: gm.append(arm2x86.export(f'x_fn_{a:x}', a, 8))
    gm.append(NATIVE_ADAPTER_IR); gm.append(xlat.CB_IR)
    for v in sorted(eh_abs):
        gm.append(f'module asm ".globl ___arm2x86_ti_{v:x}"'); gm.append(f'module asm "___arm2x86_ti_{v:x} = 0x{v:x}"')
    gll = os.path.join(sd, 'global.ll'); open(gll, 'w').write('\n'.join(gm))
    subprocess.run([f'{LLVM}/opt', '-O2', gll, '-o', gll[:-3] + '.bc'], check=True)
    subprocess.run([f'{LLVM}/llc', '-mtriple=x86_64-apple-macosx', f'-mcpu={cpu}', '-filetype=obj', gll[:-3] + '.bc',
                    '-o', gll[:-3] + '.o'], check=True)
    objs.append(gll[:-3] + '.o')

    kslots = []
    for a, s in sorted(slot_sym.items()):
        c = s[1:] if s.startswith('_') else s
        c = asm_map.get(c, c)
        c = xlat.native_import_wrapper(c)
        if c in ('vm_page_size', 'vm_page_mask', 'vm_page_shift'): c = '__arm2x86_id_' + c
        if c == '_tlv_bootstrap': c = '__arm2x86_tlv_get'
        if c == '__cxa_throw': c = '__arm2x86_cxa_throw'
        if c == '__chkstk_darwin': c = '__arm2x86_chkstk_darwin'
        if c == 'objc_retainBlock': c = '__arm2x86_objc_retainBlock'
        kslots.append(f'  {{0x{a:x}UL, "{c}", 0x{slot_add[a]:x}UL}}')
    umbrella = open(os.path.join(S, 'sigdb_umbrella.c')).read()
    per_image = []
    for img in images:
        o = img['osec']; tv, td, tb = img['tlv']
        if o['__objc_selrefs'][1]:
            per_image.append(f'    selrefs(0x{o["__objc_selrefs"][0]:x}UL, 0x{o["__objc_selrefs"][1]:x}UL, ps);')







        if any(o[k_][1] for k_ in ('__swift5_proto', '__swift5_types', '__swift5_protos')):
            per_image.append(f'    __arm2x86_swift_register(0x{o["__swift5_proto"][0]:x}UL, 0x{o["__swift5_proto"][1]:x}UL, '
                             f'0x{o["__swift5_types"][0]:x}UL, 0x{o["__swift5_types"][1]:x}UL, '
                             f'0x{o["__swift5_protos"][0]:x}UL, 0x{o["__swift5_protos"][1]:x}UL);')


        if o.get('__objc_protolist', (0, 0))[1] or o.get('__objc_protorefs', (0, 0))[1]:
            per_image.append(f'    __arm2x86_objc_protocols(0x{o["__objc_protolist"][0]:x}UL, 0x{o["__objc_protolist"][1] // 8:x}UL, '
                             f'0x{o["__objc_protorefs"][0]:x}UL, 0x{o["__objc_protorefs"][1] // 8:x}UL);')
        per_image.append(f'    __arm2x86_objc_register(0x{o["__objc_classlist"][0]:x}UL, 0x{o["__objc_classlist"][1] // 8:x}UL, '
                         f'0x{o["__objc_catlist"][0]:x}UL, 0x{o["__objc_catlist"][1] // 8:x}UL, 0x{o["__objc_classrefs"][0]:x}UL, '
                         f'0x{o["__objc_classrefs"][1] // 8:x}UL, 0x{o["__objc_superrefs"][0]:x}UL, 0x{o["__objc_superrefs"][1] // 8:x}UL);')





        if tv and tv[1]:
            parts = [x for x in (td, tb) if x and x[1]]
            lo_t = min(x[0] for x in parts); hi_t = max(x[0] + x[1] for x in parts)
            tdsz = (td[0] + td[1] - lo_t) if td and td[1] else 0
            per_image.append(f'    __arm2x86_tlv_register(0x{tv[0]:x}UL, {tv[1] // 24}UL, 0x{lo_t:x}UL, 0x{tdsz:x}UL, 0x{hi_t - lo_t:x}UL);')
    skipped = [a for a in inits if a not in known]
    if skipped: raise SystemExit(f'{len(skipped)} initializers are not lifted functions (first {[hex(a) for a in skipped[:5]]}) — refusing')
    initcalls = '\n'.join(f'    x_fn_{a:x}((unsigned long)argc, (unsigned long)argv, (unsigned long)envp, (unsigned long)apple, 0, 0, 0, 0);'
                          for a in inits if a in known)
    xdecl = '\n'.join(f'extern unsigned long x_fn_{a:x}(unsigned long, unsigned long, unsigned long, unsigned long, '
                      f'unsigned long, unsigned long, unsigned long, unsigned long);'
                      for a in sorted(set(([entry] if entry is not None else []) + inits + exp_addrs)) if a in known)
    if bundle:




        tailc = ('    return 0;\n}\n'
                 '__attribute__((constructor(102))) static void arm2x86_boot(int argc, char **argv, char **envp, char **apple) {\n'








                 '    extern void __arm2x86_ensure_stack(void); extern void crash_bt_install(void);\n'
                 '    crash_bt_install(); __arm2x86_ensure_stack();\n'
                 '    arm2x86_start(argc, argv, envp, apple);\n}\n'
                 '/* the exports: an x86 symbol per arm64 export, forwarding into the translated body */\n'
                 + '\n'.join(exp_wrap))
    else:
        tailc = (f'    unsigned long rc = x_fn_{entry:x}((unsigned long)argc, (unsigned long)argv, '
                 f'(unsigned long)envp, (unsigned long)apple, 0, 0, 0, 0);\n'
                 '    exit((int)rc);\n}\n'
                 'int main(int argc, char **argv, char **envp, char **apple) {\n'
                 '    return arm2x86_start(argc, argv, envp, apple);\n}'


                 + ('\n/* the exports: an x86 symbol per arm64 export, for a plugin to bind to */\n'
                    + '\n'.join(exp_wrap) if exp_wrap else ''))






    if bundle:
        selfpath = ('    {\n'
                    '        Dl_info di_;\n'
                    '        if (!dladdr((const void *)&xlat_self, &di_) || !di_.dli_fname) return;\n'
                    '        snprintf(p, sizeof p, "%s", di_.dli_fname);\n'
                    '    }')
        selfload = ('    /* map our own guest image now — the host already consumed ARM_IMAGE for its own */\n'





                    '    { extern void __arm2x86_load_list(const char *, const char *, const char *);\n'
                    '      __arm2x86_load_list(v, fx, 0); }')
    else:




        selfpath = ('    uint32_t n = sizeof p; if (_NSGetExecutablePath(p, &n) != 0) return;\n'
                    '    { const char *ai = getenv("ARM_IMAGE"); char me[4096];\n'
                    '      if (ai && realpath(p, me) && !strncmp(ai, me, strlen(me)) && (ai[strlen(me)] == 0 || ai[strlen(me)] == 0x40 || ai[strlen(me)] == 0x3a)) return; }')
        selfload = '    setenv("ARM_IMAGE", v, 1); setenv("ARM_FIXUPS", fx, 1);'
    rsv = hi_all - mm['lo']
    libnames = [i['name'] + '.arm64' for i in images[1:]]

    blobs = []
    for k, img in enumerate(images):
        lo_i, hi_i = img['m']['lo'], img['m']['hi']
        mine = [(a, v) for a, v in recs if lo_i <= a < hi_i]
        blobs.append(f'static const unsigned long long kFix{k}[] = {{ ' + ', '.join([f'0x{len(mine):x}ULL'] + [f'0x{a:x}ULL, 0x{v:x}ULL' for a, v in mine]) + ' };')
    if sum(1 for a, _ in recs if not any(i['m']['lo'] <= a < i['m']['hi'] for i in images)): raise SystemExit('a fixup lies outside every image')
    libarr = ', '.join('"' + l + '"' for l in libnames) or '0'



    translated = {img['orig'] for img in images} | {img['m']['id'] for img in images if img['m']['id']}
    dylibs, rpaths = [], []
    for img in images:
        for dep in img['m']['deps']:
            if dep in SUBST or dep in translated or os.path.basename(dep) in {os.path.basename(t) for t in translated}: continue






            if re.search(r'/lib(c\+\+abi|unwind)[.\d]*\.dylib$', dep): continue
            if dep not in dylibs: dylibs.append(dep)
        for rp in img['m']['rpaths']:
            if rp not in rpaths: rpaths.append(rp)
    dylib_c = ''.join(f'"{d}", ' for d in dylibs)
    rpath_c = ''.join(f'"{r}", ' for r in rpaths)
    print(f'deps: {len(dylibs)} dependencies dlopened at start-up, {len(rpaths)} rpath(s)')
    mainc = f'''/* generated by xlat2.py for {os.path.basename(exe)} — do not edit */
{umbrella}
#include <stdio.h>
FILE *a2x_diag_stream(void);   /* the runtime message stream (a2x_diag.h) */
#undef stderr
#define stderr (a2x_diag_stream())
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <syslog.h>
#include <err.h>
#include <wchar.h>
#include <dlfcn.h>
#include <libgen.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <objc/runtime.h>
#include <mach-o/dyld.h>
#include <mach-o/fat.h>
#include <mach/machine.h>
#include <libkern/OSByteOrder.h>
extern __thread unsigned long __arm_sp;
__attribute__((section("__ARMRSV,__rsv,zerofill"), used)) static char arm2x86_rsv[0x{rsv:x}UL];
char *const __arm2x86_rsv_base = arm2x86_rsv;
const unsigned long __arm2x86_rsv_len = sizeof arm2x86_rsv;
static void arm_va(va_list ap) {{ ap[0].gp_offset = 48; ap[0].fp_offset = 176; ap[0].overflow_arg_area = (void *)__arm_sp; ap[0].reg_save_area = NULL; }}
{xlat.CB_C}
{chr(10).join(thunks)}
static const struct {{ unsigned long slot; const char *sym; unsigned long add; }} kSlots[] = {{
{(',' + chr(10)).join(kslots)}
}};
/* 10-10 · THE IMAGE'S OWN DEPENDENCIES MUST BE IN THE PROCESS BEFORE A SINGLE SYMBOL IS BOUND — that is what dyld
   does, and the slot loop below is our dyld. WAS: dlsym(RTLD_DEFAULT, ...) against whatever the LINK happened to pull
   in, which is only the PUBLIC frameworks and /usr/lib (see the -framework/-l list in the link step). macOS 27 ships NO
   on-disk stub for a PrivateFramework, so the linker cannot name one — measured on 27's loginwindow: 145 of its 1063
   imports stayed at slot 0 (LFSM*, DisplayServices*, FMM*, CP_*, Swift FileVault) and the first call through one of them
   died in __arm2x86_unimplemented, ALTHOUGH the x86_64 dyld cache exports 1060 of the 1063 (probe: dlopen 82/83 ok,
   dlsym 1060 ok / 3 missing — the 3 are AppleInternal TapToRadarKit classes, which are soft-linked and absent on every
   shipping Mac). dlopen by PATH reaches a cache-only dylib, so loading the LC_LOAD_DYLIB list closes the whole gap. */
static const char *const kDylibs[] = {{ {dylib_c}NULL }};
static const char *const kRpaths[] = {{ {rpath_c}NULL }};
static int dl_try(const char *p) {{ return dlopen(p, RTLD_LAZY | RTLD_GLOBAL) != NULL; }}
static int dl_dep(const char *d, const char *exedir) {{
    char b[2048];
    if (d[0] != '@') return dl_try(d);
    /* @executable_path and @loader_path are the same directory for a main executable. */
    if (!strncmp(d, "@executable_path/", 17) || !strncmp(d, "@loader_path/", 13)) {{
        snprintf(b, sizeof b, "%s/%s", exedir, strchr(d + 1, '/') + 1); return dl_try(b);
    }}
    if (!strncmp(d, "@rpath/", 7)) {{
        for (unsigned i = 0; kRpaths[i]; i++) {{
            const char *r = kRpaths[i]; char rb[1024];
            if (!strncmp(r, "@executable_path/", 17) || !strncmp(r, "@loader_path/", 13))
                snprintf(rb, sizeof rb, "%s/%s", exedir, strchr(r + 1, '/') + 1);
            else if (r[0] == '@') continue;
            else snprintf(rb, sizeof rb, "%s", r);
            snprintf(b, sizeof b, "%s/%s", rb, d + 7);
            if (dl_try(b)) return 1;
        }}
    }}
    return 0;
}}
{xdecl}
void __arm2x86_tlv_register(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long);
void __arm2x86_swift_register(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long);
void __arm2x86_objc_register(unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long, unsigned long);
void __arm2x86_objc_protocols(unsigned long, unsigned long, unsigned long, unsigned long);
unsigned long __arm2x86_cb_unwrap(unsigned long t) {{
    unsigned long b = (unsigned long)__arm2x86_cb_slots;
    return (t >= b && t < b + 16UL * {xlat.CB_SLOTS} && (t - b) / 16 < cb_n) ? cb_fn[(t - b) / 16] : t;
}}
static void selrefs(unsigned long lo, unsigned long len, unsigned long ps) {{
    for (unsigned long p = lo; p < lo + len; p += 8) {{
        void *pg = (void *)(p & ~(ps - 1)); mprotect(pg, ps, PROT_READ | PROT_WRITE);
        *(SEL *)p = sel_registerName(*(const char **)p);
    }}
}}
static int arm2x86_start(int argc, char **argv, char **envp, char **apple) {{
    unsigned long ps = (unsigned long)sysconf(_SC_PAGESIZE);
    unsigned missing = 0;
    /* load the image's own dependencies FIRST (see kDylibs). A dependency that will not load is reported, never
       swallowed: a weak or AppleInternal one is legitimately absent, a real one is the reason a later bind is 0. */
    char exepath[2048]; uint32_t exesz = (uint32_t)sizeof exepath;
    if (_NSGetExecutablePath(exepath, &exesz) != 0) exepath[0] = 0;
    char exedirbuf[2048]; snprintf(exedirbuf, sizeof exedirbuf, "%s", exepath);
    const char *exedir = exepath[0] ? dirname(exedirbuf) : ".";
    unsigned dlok = 0, dlfail = 0;
    for (unsigned i = 0; kDylibs[i]; i++) {{
        if (dl_dep(kDylibs[i], exedir)) {{ dlok++; continue; }}
        if (dlfail++ < 20) fprintf(stderr, "[xlat2] dependency %s did not load: %s\\n", kDylibs[i], dlerror());
    }}
    if (dlfail) fprintf(stderr, "[xlat2] %u of %u dependencies did not load\\n", dlfail, dlok + dlfail);
    for (unsigned i = 0; i < sizeof kSlots / sizeof kSlots[0]; i++) {{
        void *p = dlsym(RTLD_DEFAULT, kSlots[i].sym);
        if (!p) {{ if (strcmp(kSlots[i].sym, "dyld_stub_binder") && missing++ < 20) fprintf(stderr, "[xlat2] import %s has no native definition — its slot stays 0\\n", kSlots[i].sym); continue; }}
        void *pg = (void *)(kSlots[i].slot & ~(ps - 1));
        if (mprotect(pg, ps, PROT_READ | PROT_WRITE) != 0) {{ perror("[xlat2] mprotect GOT"); return 120; }}
        *(unsigned long *)kSlots[i].slot = (unsigned long)p + kSlots[i].add;
    }}
    if (missing) fprintf(stderr, "[xlat2] %u imports have no native definition\\n", missing);
{chr(10).join(per_image)}
{initcalls}
{tailc}
{chr(10).join(blobs)}
static const unsigned long long *const kFixAll[] = {{ {', '.join(f'kFix{k}' for k in range(len(images)))} }};
const unsigned long long *const *const __arm2x86_fixups_blobs = kFixAll;
__attribute__((constructor(101))) static void xlat_self(void) {{
    char p[4096];
{selfpath}
    char rp[4096]; if (!realpath(p, rp)) return;
    int fd = open(rp, O_RDONLY); if (fd < 0) return;
    struct fat_header fh; unsigned long long off = 0;
    if (pread(fd, &fh, sizeof fh, 0) == sizeof fh && OSSwapBigToHostInt32(fh.magic) == FAT_MAGIC) {{
        uint32_t na = OSSwapBigToHostInt32(fh.nfat_arch);
        for (uint32_t i = 0; i < na; i++) {{ struct fat_arch fa;
            if (pread(fd, &fa, sizeof fa, sizeof fh + i * sizeof fa) != sizeof fa) break;
            if ((cpu_type_t)OSSwapBigToHostInt32((uint32_t)fa.cputype) == CPU_TYPE_ARM64) {{ off = OSSwapBigToHostInt32(fa.offset); break; }} }}
    }}
    close(fd);
    if (!off) {{ fprintf(stderr, "[xlat2] %s has no arm64 slice — nothing to run\\n", rp); return; }}
    static const char *libs[] = {{ {libarr} }};
    char dir[4096]; strncpy(dir, rp, sizeof dir - 1); dir[sizeof dir - 1] = 0; char *d = dirname(dir);
    static char v[65536]; snprintf(v, sizeof v, "%s@%llu", rp, off);
    static char fx[4096]; strcpy(fx, "@embedded0");
    for (unsigned i = 0; i < {len(libnames)}; i++) {{
        size_t l = strlen(v); snprintf(v + l, sizeof v - l, ":%s/MacOS-arm2x86/%s", d, libs[i]);
        size_t f2 = strlen(fx); snprintf(fx + f2, sizeof fx - f2, ":@embedded%u", i + 1);
    }}
{selfload}
}}
'''
    mp = os.path.join(out, 'main.c'); open(mp, 'w').write(mainc)

    linkfw, libs = [], []
    for img in images:
        for dep in img['m']['deps']:
            if dep in SUBST or dep in translated:
                continue



            mfw = re.match(r'/System/Library/(?:Private)?Frameworks/(\w+)\.framework/', dep)
            if mfw and mfw.group(1) not in linkfw: linkfw.append(mfw.group(1))
            ml = re.match(r'/usr/lib/lib([\w+-]+?)(\.[\d.]+)?\.dylib$', dep)
            if ml and ml.group(1) not in ('System', 'objc', 'c++') and '-l' + ml.group(1) not in libs: libs.append('-l' + ml.group(1))
    fl = os.path.join(out, 'objs.txt'); open(fl, 'w').write('\n'.join(objs) + '\n')
    xe = os.path.join(out, os.path.basename(exe) + '.x86')



    kind = (['-dynamiclib', '-Wl,-install_name,' + (mm['id'] or exe)] if mm['filetype'] == 6 else
            ['-bundle'] if bundle else ['-Wl,-no_pie', '-Wl,-image_base,0x400000000',


                                        '-Wl,-segaddr,__TEXT,0x400000000',
                                        '-Wl,-stack_size,' + os.environ.get('ARM2X86_STACK', '0x3C00000')])







    if exp_wrap and not bundle: kind.append('-Wl,-export_dynamic')



    if mm['filetype'] == 6 or bundle: kind.append('-Wl,-not_for_dyld_shared_cache')









    for seg_, sect_ in (('__TEXT', '__info_plist'), ('__TEXT', '__launchd_plist'), ('__RESTRICT', '__restrict'),
                        ('__CGPreLoginApp', '__cgpreloginapp')):
        if (seg_, sect_) not in mm['sects']: continue
        _, sz_, off_ = mm['sects'][(seg_, sect_)]
        with open(main_thin, 'rb') as f_:
            f_.seek(off_); blob_ = f_.read(sz_) if sz_ else b''
        if len(blob_) != sz_: raise SystemExit(f'{main_thin}: {seg_},{sect_} is {sz_} bytes but only {len(blob_)} could be read')
        sp_ = os.path.join(out, f'sect{seg_}{sect_}.bin')
        with open(sp_ + '.tmp', 'wb') as f_: f_.write(blob_)
        os.replace(sp_ + '.tmp', sp_)
        kind.append(f'-Wl,-sectcreate,{seg_},{sect_},{sp_}')
        print(f'sectcreate: {seg_},{sect_} ({sz_} bytes) copied into the x86_64 image')
    base = ['xcrun', 'clang', '-arch', 'x86_64', '-mmacosx-version-min=15.0', '-O1', '-w'] + kind + [
            f'-Wl,-segaddr,__ARMRSV,0x{mm["lo"]:x}', '-x', 'objective-c', mp, '-x', 'none',
            os.path.join(S, 'shim_comp.c'), os.path.join(S, 'identity.c'), os.path.join(S, 'objc_bridge.c'),
            os.path.join(S, 'tlv.c'), os.path.join(S, 'cxx_bridge.cpp'),
            os.path.join(S, 'callback_bridge.c'),







            os.path.join(S, 'sysreg_rt.c'),
            os.path.join(S, 'neon_rt.c'),




            os.path.join(S, 'interp', 'a64_rt.c'),





            os.path.join(S, 'interp', 'host_facts.c'), os.path.join(S, 'interp', 'vararg.c'),


            os.path.join(S, 'interp', 'swift_door.s'),
            os.path.join(S, 'interp', 'a64i.c'), os.path.join(S, 'interp', 'a64_util.c'),
            os.path.join(S, 'interp', 'a64_dpimm.c'), os.path.join(S, 'interp', 'a64_dpreg.c'),
            os.path.join(S, 'interp', 'a64_brsys.c'), os.path.join(S, 'interp', 'a64_ldst.c'),
            os.path.join(S, 'interp', 'a64_ldstruct.c'), os.path.join(S, 'interp', 'a64_fp.c'),
            os.path.join(S, 'interp', 'a64_fpsc.c'), os.path.join(S, 'interp', 'a64_simd.c'),
            os.path.join(S, 'interp', 'a64_simd3.c'), os.path.join(S, 'interp', 'a64_simdsh.c'),
            os.path.join(S, 'interp', 'a64_simdfp.c'), os.path.join(S, 'interp', 'a64_simdidx.c'),
            os.path.join(S, 'interp', 'a64_est.c'), os.path.join(S, 'interp', 'a64_crypto.c'),
            f'-Wl,-filelist,{fl}', '-lffi', '-lobjc', '-lc++', '-framework', 'Foundation', '-framework', 'AppKit',








            '-Wl,-U,__swift_exceptionPersonality']







    for _extra in [x for x in os.environ.get('ARM2X86_LINK_DYLIB', '').split(':') if x]:
        if not os.path.exists(_extra):
            raise SystemExit(f'ARM2X86_LINK_DYLIB: {_extra} does not exist')
        base.append(_extra)
        print(f'link dylib: {_extra} (install_name must exist on the target)')





    dropped = []




    for _ in range(len(libs) + len(linkfw) + 8):




        extra = [p for p in os.environ.get('ARM2X86_EXTRA_DYLIBS', '').split(':') if p]
        cmd = (base + ['-F' + os.path.join(sh('xcrun', '--show-sdk-path').strip(), 'System/Library/PrivateFrameworks')]
               + [x for fw in linkfw for x in ('-framework', fw)] + libs + extra + ['-o', xe])
        r = subprocess.run(cmd, capture_output=True, text=True)
        if r.returncode == 0: break


        gone_l = (set(re.findall(r"library ['\"]-?l?([\w+.-]+)['\"] not found", r.stderr))
                  | set(re.findall(r'library not found for -l([\w+.-]+)', r.stderr)))
        gone_f = (set(re.findall(r"framework ['\"]([\w+.-]+)['\"] not found", r.stderr))
                  | set(re.findall(r'framework not found ([\w+.-]+)', r.stderr))


                  | set(re.findall(r"cannot link directly with '([\w+.-]+)' because product being built is not an "
                                   r"allowed client", r.stderr)))
        if not gone_l and not gone_f:
            raise SystemExit(f'link failed and ld named no missing library:\n{r.stderr[-2000:]}')
        libs = [l for l in libs if l[2:] not in gone_l]
        linkfw = [f for f in linkfw if f not in gone_f]
        dropped += [f'-l{l}' for l in sorted(gone_l)] + [f'-framework {f}' for f in sorted(gone_f)]
    else:


        raise SystemExit(f'link still failing after dropping {dropped}\n{r.stderr[-2000:]}')
    if dropped:
        print(f'link: {len(dropped)} dependencies are not linkable on this system (no stub/.tbd) and are reached only '
              f'through the start-up dlopen: {", ".join(dropped)}')




    if mm.get('platform') == 6:
        subprocess.run(['xcrun', 'vtool', '-set-build-version', 'maccatalyst', mm['minos'], mm['sdk'], '-replace',
                        '-output', xe + '.tmp', xe], check=True)
        os.replace(xe + '.tmp', xe)
        print(f'platform: input is Mac Catalyst — x86_64 slice stamped macCatalyst {mm["minos"]} (sdk {mm["sdk"]})')
    uni = os.path.join(out, os.path.basename(exe))




    subprocess.run(['lipo', '-create', xe, main_thin, '-output', uni + '.tmp'], check=True); os.replace(uni + '.tmp', uni)





    ents = subprocess.run(['codesign', '-d', '--entitlements', '-', '--xml', exe],
                          capture_output=True, text=True).stdout
    sign = ['codesign', '-f', '-s', '-']
    if ents.lstrip().startswith('<'):
        ep = uni + '.entitlements.plist'
        with open(ep, 'w') as f:
            f.write(ents)
        sign += ['--entitlements', ep]
        print(f'entitlements: carried {ents.count("<key>")} keys from the original signature')
    else:
        print('entitlements: the original binary has none')




    ident = subprocess.run(['codesign', '-dv', exe], capture_output=True, text=True).stderr
    ident = next((l.split('=', 1)[1] for l in ident.splitlines() if l.startswith('Identifier=')), '')
    if ident:
        sign += ['-i', ident]
        print(f'identifier: carried {ident}')
    else:
        print('identifier: the original binary has none')
    subprocess.run(sign + [uni], check=True, capture_output=True)
    print(f'wrote {uni} + {len(libnames)} rebased libraries in {libdir}  ({time.time() - t_start:.0f} s total)')


if __name__ == '__main__':
    main(*sys.argv[1:])
