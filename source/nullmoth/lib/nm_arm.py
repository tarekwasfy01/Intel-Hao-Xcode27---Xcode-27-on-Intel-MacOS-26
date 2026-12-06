''
import argparse
import datetime
import fcntl
import hashlib
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import time

HOME = os.path.expanduser('~')
OUT_ROOT = os.path.join(HOME, 'Applications', 'NullMoth ARM')
SUPPORT = os.path.join(HOME, 'Library', 'Application Support', 'NullMoth', 'arm')
MANIFEST = os.path.join(SUPPORT, 'translated.json')
LOG_DIR = os.path.join(HOME, 'Library', 'Logs', 'NullMoth', 'arm')
WORK_ROOT = os.path.join(HOME, 'Library', 'Caches', 'NullMoth', 'arm', 'work')

EXIT_OK, EXIT_USAGE, EXIT_NOTHING, EXIT_REFUSED, EXIT_FAILED = 0, 2, 3, 4, 5

MH_MAGIC_64, FAT_MAGIC, FAT_MAGIC_64 = 0xFEEDFACF, 0xCAFEBABE, 0xCAFEBABF
CPU_ARM64, CPU_X86_64 = 0x0100000C, 0x01000007
MH_EXECUTE, MH_DYLIB, MH_BUNDLE = 2, 6, 8



RESTRICTED_ENTITLEMENT_PREFIXES = ('com.apple.developer.', 'com.apple.application-identifier', 'application-identifier',
                                   'keychain-access-groups', 'com.apple.private.', 'com.apple.rootless.')

MIN_FREE_BYTES = 3 << 30
DISK_MARGIN_BYTES = 5 << 30


def disk_need(recipe, held):
    ''
    need = (int(recipe.get('disk_gb', 0)) << 30) if recipe else 0
    return max(MIN_FREE_BYTES, need - held) + DISK_MARGIN_BYTES



class Run:
    ''

    def __init__(self, log_path):
        os.makedirs(os.path.dirname(log_path), exist_ok=True)
        self.log_path = log_path
        self.log = open(log_path, 'a', encoding='utf-8', errors='replace')
        self.pct = 0

    def emit(self, stage, pct, msg, **extra):
        self.pct = max(self.pct, int(pct))
        rec = {'stage': stage, 'pct': self.pct, 'msg': msg}
        rec.update(extra)
        sys.stdout.write(json.dumps(rec) + '\n')
        sys.stdout.flush()
        self.write(f'[{stage} {self.pct}%] {msg}')

    def write(self, line):
        self.log.write(time.strftime('%H:%M:%S ') + line.rstrip('\n') + '\n')
        self.log.flush()

    def fail(self, msg, code=EXIT_FAILED):
        self.emit('error', self.pct, msg, log=self.log_path)
        sys.exit(code)

    def cmd(self, args, check=True, **kw):
        ''
        self.write('$ ' + ' '.join(args))
        r = subprocess.run(args, capture_output=True, text=True, **kw)
        for stream in (r.stdout, r.stderr):
            for ln in stream.splitlines()[-200:]:
                self.write('  ' + ln)
        if check and r.returncode != 0:
            raise RuntimeError(f'{os.path.basename(args[0])} exited {r.returncode}: {(r.stderr or r.stdout).strip()[-400:]}')
        return r



def manifest_load():
    try:
        with open(MANIFEST, encoding='utf-8') as f:
            m = json.load(f)
        if isinstance(m, dict) and isinstance(m.get('apps'), list):
            return m
    except FileNotFoundError:
        pass
    except (OSError, ValueError) as e:
        raise SystemExit(f'nm-arm: the manifest {MANIFEST} cannot be read ({e}); not touching it')
    return {'version': 1, 'apps': []}


def manifest_save(m):
    os.makedirs(SUPPORT, exist_ok=True)
    tmp = MANIFEST + f'.tmp{os.getpid()}'
    with open(tmp, 'w', encoding='utf-8') as f:
        json.dump(m, f, indent=1, sort_keys=True)
        f.write('\n')
    os.replace(tmp, MANIFEST)


class ManifestLock:
    def __enter__(self):
        os.makedirs(SUPPORT, exist_ok=True)
        self.fd = os.open(os.path.join(SUPPORT, '.lock'), os.O_CREAT | os.O_RDWR, 0o600)
        fcntl.flock(self.fd, fcntl.LOCK_EX)
        return self

    def __exit__(self, *a):
        fcntl.flock(self.fd, fcntl.LOCK_UN)
        os.close(self.fd)


def is_inside(path, root):
    p, r = os.path.realpath(path), os.path.realpath(root)
    return p.startswith(r.rstrip('/') + '/')



def macho_info(path):
    ''
    try:
        with open(path, 'rb') as f:
            head = f.read(4096)
            if len(head) < 32:
                return None
            magic_le = struct.unpack_from('<I', head)[0]
            magic_be = struct.unpack_from('>I', head)[0]
            slices = []
            if magic_le == MH_MAGIC_64:
                cpu, _, ftype = struct.unpack_from('<IiI', head, 4)
                slices.append((cpu, ftype))
            elif magic_be in (FAT_MAGIC, FAT_MAGIC_64):
                n = struct.unpack_from('>I', head, 4)[0]
                if n > 32:
                    return None
                for i in range(n):
                    if magic_be == FAT_MAGIC:
                        cpu, _, off = struct.unpack_from('>IiI', head, 8 + i * 20)
                    else:
                        cpu, _, off = struct.unpack_from('>IiQ', head, 8 + i * 32)
                    f.seek(off)
                    h = f.read(16)
                    if len(h) < 16 or struct.unpack_from('<I', h)[0] not in (MH_MAGIC_64, 0xFEEDFACE):
                        slices.append((cpu, None))
                        continue
                    slices.append((cpu, struct.unpack_from('<I', h, 12)[0]))
            else:
                return None
    except OSError:
        return None
    archs, ft = set(), None
    for cpu, ftype in slices:
        if cpu == CPU_ARM64:
            archs.add('arm64')
            ft = ftype
        elif cpu == CPU_X86_64:
            archs.add('x86_64')
        else:
            archs.add(hex(cpu))
    return {'archs': archs, 'arm64_filetype': ft}


def scan_bundle(app):
    """Find ARM-only images, honoring local skip lists for a bounded Xcode trial."""
    programs, libraries = [], []
    skip_dirs = set(filter(None, os.environ.get('NM_ARM_SCAN_SKIP_DIRS', '').split(':')))
    skip_files = set(filter(None, os.environ.get('NM_ARM_SCAN_SKIP_FILES', '').split(':')))
    for d, dirs, files in os.walk(app):
        dirs[:] = [x for x in dirs if x not in skip_dirs and not os.path.islink(os.path.join(d, x))]
        for fn in files:
            if fn in skip_files:
                continue
            p = os.path.join(d, fn)
            if os.path.islink(p):
                continue
            mi = macho_info(p)
            if not mi or 'arm64' not in mi['archs'] or 'x86_64' in mi['archs']:
                continue
            (programs if mi['arm64_filetype'] == MH_EXECUTE else libraries).append(p)
    return programs, libraries


def enclosing_bundles(path, app):
    ''
    out, d = [], os.path.dirname(path)
    while is_inside(d, app):
        if os.path.splitext(d)[1] in ('.app', '.xpc', '.appex', '.framework', '.bundle', '.plugin', '.qlgenerator',
                                      '.mdimporter', '.systemextension', '.kext'):
            out.append(d)
        d = os.path.dirname(d)
    return out



def cpu_gate(root):
    r = subprocess.run([os.path.join(root, 'bin', 'nm-arm-cpu')], capture_output=True, text=True)
    try:
        return json.loads(r.stdout)
    except ValueError:
        return {'ok': False, 'why': f'the CPU check did not answer ({r.stderr.strip()[:200]})', 'target': None}


AMFI_BOOT_ARG = re.compile(r'(^|\s)(amfi=\S+|amfi_get_out_of_my_way=\S+|amfi_allow_any_signature=\S+)')


def amfi_relaxed():
    ''
    args = os.environ.get('NM_ARM_BOOT_ARGS')
    if args is None:
        try:
            args = subprocess.run(['/usr/sbin/nvram', 'boot-args'], capture_output=True, text=True, timeout=10).stdout
        except (OSError, subprocess.SubprocessError):
            return False
        args = args.split('\t', 1)[1] if '\t' in args else ''
    return bool(AMFI_BOOT_ARG.search(args))


def filtered_entitlements(run, exe, dest_plist):
    ''
    r = subprocess.run(['codesign', '-d', '--entitlements', '-', '--xml', exe], capture_output=True)
    blob = r.stdout.strip()
    if not blob.startswith(b'<'):
        return None
    try:
        ents = plistlib.loads(blob)
    except Exception as e:
        run.write(f'entitlements of {exe} unreadable ({e}); signing without entitlements')
        return None
    if amfi_relaxed():
        run.write('AMFI is relaxed by a boot argument: the original entitlements are kept as they are')
        dropped = []
    else:
        dropped = sorted(k for k in ents if k.startswith(RESTRICTED_ENTITLEMENT_PREFIXES))
    for k in dropped:
        del ents[k]
    if dropped:
        run.write(f'entitlements dropped (need a developer profile, impossible with an ad-hoc signature): {dropped}')
    if not ents:
        return None
    with open(dest_plist, 'wb') as f:
        plistlib.dump(ents, f)
    return dest_plist


def signing_identifier(exe):
    r = subprocess.run(['codesign', '-dv', exe], capture_output=True, text=True)
    for ln in r.stderr.splitlines():
        if ln.startswith('Identifier='):
            return ln.split('=', 1)[1].strip()
    return None


def llvm_dir(root):
    return os.environ.get('NM_ARM_LLVM') or os.path.join(root, 'llvm', 'bin')


def run_xlat2(run, root, py, exe, out, jobs, target, pct_lo, pct_hi, label, src=None, extra_env=None):
    ''
    env = dict(os.environ)
    env.update(extra_env or {})
    env['ARM2X86_CPU'] = target
    env['ARM2X86_LLVM'] = llvm_dir(root)
    env['PYTHONUNBUFFERED'] = '1'
    args = [py, '-E', '-s', '-X', 'pycache_prefix=' + os.path.join(HOME, 'Library', 'Caches', 'NullMoth', 'arm', 'pycache'),
            os.path.join(src or os.path.join(root, 'lib', 'arm2x86'), 'xlat2.py'), exe, out]
    if jobs:
        args.append(str(jobs))
    run.write('$ ' + ' '.join(args) + f'  (ARM2X86_CPU={target})')
    span = pct_hi - pct_lo
    shard_re = re.compile(r'\[(\d+)/(\d+) at ')
    p = subprocess.Popen(args, cwd=out, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                         errors='replace', bufsize=1)
    tail = []
    for ln in p.stdout:
        run.write('  ' + ln)
        tail = (tail + [ln.rstrip()])[-30:]
        m = shard_re.search(ln)
        if m:
            i, n = int(m.group(1)), int(m.group(2))
            run.emit('translate', pct_lo + span * (0.25 + 0.65 * i / max(n, 1)), f'{label}: compiled {i} of {n} parts')
        elif ln.startswith('analysed '):
            run.emit('translate', pct_lo + span * 0.1, f'{label}: {ln.strip()}')
        elif re.match(r'\d+ functions in \d+ shards', ln):
            run.emit('translate', pct_lo + span * 0.25, f'{label}: {ln.strip()}')
        elif ln.startswith('wrote '):
            run.emit('translate', pct_hi, f'{label}: translated')
    rc = p.wait()
    if rc != 0:
        why = next((l for l in reversed(tail) if l.strip()), 'no output')
        raise RuntimeError(f'the translator stopped on {label} (exit {rc}): {why[-300:]}')








def foreign_files_in_macos(staging, original):
    ''
    bad = []
    top = os.path.join(staging, 'Contents', 'MacOS')
    for d, _, files in os.walk(top):
        for fn in files:
            p = os.path.join(d, fn)
            rel = os.path.relpath(p, staging)
            if os.path.islink(p) or os.path.lexists(os.path.join(original, rel)):
                continue
            with open(p, 'rb') as f:
                head = f.read(4)
            if len(head) < 4 or (struct.unpack('<I', head)[0] not in (MH_MAGIC_64, 0xFEEDFACE)
                                 and struct.unpack('>I', head)[0] not in (FAT_MAGIC, FAT_MAGIC_64)):
                bad.append(rel)
    return sorted(bad)


def recipe_problems(recipe):
    ''
    bad = []
    for rel in (recipe.get('extra_files') or {}):
        if os.path.normpath(rel).startswith(os.path.join('Contents', 'MacOS') + os.sep):
            bad.append(f'extra file {rel} would sit in Contents/MacOS, where only code may be (signing would fail)')
    return bad


def find_recipe(root, info):
    bid = info.get('CFBundleIdentifier')
    rdir = os.path.join(root, 'lib', 'recipes')
    if not bid or not os.path.isdir(rdir):
        return None
    for d in sorted(os.listdir(rdir)):
        f = os.path.join(rdir, d, 'recipe.json')
        if not os.path.isfile(f):
            continue
        with open(f, encoding='utf-8') as fh:
            r = json.load(fh)
        if bid in r.get('bundle_ids', []):
            r['_dir'] = os.path.join(rdir, d)
            return r
    return None


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(8 << 20), b''):
            h.update(b)
    return h.hexdigest()


def recipe_mismatches(recipe, app):
    bad = []
    for rel, want in sorted(recipe.get('match', {}).items()):
        p = os.path.join(app, rel)
        got = sha256_file(p) if os.path.isfile(p) else 'missing'
        if got != want:
            bad.append(rel)
    return bad


def recipe_env(recipe):
    env = {}
    for k, v in recipe.get('env', {}).items():
        env[k] = os.path.join(recipe['_dir'], v[len('@recipe/'):]) if v.startswith('@recipe/') else v
    return env


def stage_translator(root, recipe, work):
    ''
    src = os.path.join(root, 'lib', recipe.get('translator', 'arm2x86'))
    if not os.path.isfile(os.path.join(src, 'xlat2.py')):
        raise RuntimeError(f'the recipe needs translator {recipe.get("translator")}, which this package does not have')
    dst = os.path.join(work, 'translator')
    shutil.rmtree(dst, ignore_errors=True)
    shutil.copytree(src, dst)
    for f in recipe.get('runtime_overrides', []):
        shutil.copyfile(os.path.join(recipe['_dir'], 'runtime', f), os.path.join(dst, f))
    if recipe.get('optmemo'):
        memo = os.path.join(work, 'optmemo')
        os.makedirs(memo, exist_ok=True)
        md = os.path.join(recipe['_dir'], recipe['optmemo'])
        for f in os.listdir(md):
            shutil.copyfile(os.path.join(md, f), os.path.join(memo, f))
    return dst


def macho_load_commands(path, slice_off=0):
    with open(path, 'rb') as f:
        f.seek(slice_off)
        head = f.read(1 << 20)
    ncmds = struct.unpack_from('<I', head, 16)[0]
    off, out = 32, []
    for _ in range(ncmds):
        cmd, sz = struct.unpack_from('<II', head, off)
        out.append((cmd, head[off:off + sz]))
        off += sz
    return out


def fat_slices(path):
    with open(path, 'rb') as f:
        h = f.read(4096)
    magic, n = struct.unpack_from('>II', h)
    if magic != FAT_MAGIC:
        raise RuntimeError(f'{path} is not a fat file')
    return {struct.unpack_from('>I', h, 8 + 20 * i)[0]: struct.unpack_from('>I', h, 8 + 20 * i + 8)[0] for i in range(n)}


def vm_to_file(path, slice_off, va, length):
    for cmd, body in macho_load_commands(path, slice_off):
        if cmd == 0x19:
            vm, vs, fo, fs = struct.unpack_from('<QQQQ', body, 24)
            if vm <= va and va + length <= vm + fs:
                return slice_off + fo + va - vm
    raise RuntimeError(f'address {va:#x} is not in a file-backed segment of {path}')


X86_NOPS = {7: bytes.fromhex('0f1f8000000000'), 8: bytes.fromhex('0f1f840000000000')}


def find_x86_zero_store(code, imm):
    ''
    want = struct.pack('<Q', imm)
    hits = []
    for i in range(len(code) - 10):
        rex, op = code[i], code[i + 1]
        if rex not in (0x48, 0x49) or not 0xB8 <= op <= 0xBF or code[i + 2:i + 10] != want:
            continue
        reg = (op - 0xB8) + (8 if rex == 0x49 else 0)
        j, low = i + 10, reg & 7
        srex = 0x49 if reg >= 8 else 0x48
        if code[j:j + 2] != bytes([srex, 0xC7]):
            continue
        if low == 4:
            st = bytes([srex, 0xC7, 0x04, 0x24]) + b'\0' * 4
        elif low == 5:
            st = bytes([srex, 0xC7, 0x45, 0x00]) + b'\0' * 4
        else:
            st = bytes([srex, 0xC7, low]) + b'\0' * 4
        if code[j:j + len(st)] == st:
            hits.append((j, st))
    return hits


def symbol_range(run, exe, sym):
    r = run.cmd(['nm', '-arch', 'x86_64', '-n', exe])
    rows = [l.split() for l in r.stdout.splitlines()]
    addrs = [(int(x[0], 16), x[2]) for x in rows if len(x) == 3 and re.match(r'^[0-9a-f]+$', x[0])]
    for k, (a, n) in enumerate(addrs):
        if n == sym:
            nxt = next((b for b, _ in addrs[k + 1:] if b > a), a + 4096)
            return a, nxt
    raise RuntimeError(f'symbol {sym} not found in the translated program')


def apply_patches(run, recipe, exe):
    ''
    sl = fat_slices(exe)
    done = []
    with open(exe, 'r+b') as f:
        for p in recipe.get('patches', []):
            if p['kind'] == 'x86_zero_store_nop':
                lo, hi = symbol_range(run, exe, p['function'])
                off = vm_to_file(exe, sl[CPU_X86_64], lo, hi - lo)
                f.seek(off)
                code = f.read(hi - lo)
                hits = find_x86_zero_store(code, int(p['movabs_imm'], 16))
                if len(hits) != 1:
                    raise RuntimeError(f'patch {p["function"]}: expected one zero store after movabs {p["movabs_imm"]}, found {len(hits)}')
                j, before = hits[0]
                after = X86_NOPS[len(before)]
                at = off + j
            elif p['kind'] == 'arm64_word':
                before, after = bytes.fromhex(p['before']), bytes.fromhex(p['after'])
                at = vm_to_file(exe, sl[CPU_ARM64], int(p['address'], 16), len(before))
            else:
                raise RuntimeError(f'unknown patch kind {p["kind"]}')
            f.seek(at)
            got = f.read(len(before))
            if got != before:
                raise RuntimeError(f'patch {p["kind"]}: found {got.hex()} where {before.hex()} was expected')
            f.seek(at)
            f.write(after)
            done.append({'kind': p['kind'], 'file_offset': at, 'before': before.hex(), 'after': after.hex()})
            run.write(f'patched {p["kind"]} at file offset {at}: {before.hex()} -> {after.hex()}')
    return done


def build_runtime_dylib(run, recipe, out):
    ''
    spec = recipe['runtime_dylib']
    dst = os.path.join(out, spec['name'])
    cmd = ['xcrun', 'clang', '-arch', 'x86_64', '-mmacosx-version-min=15.0', '-O2', '-w', '-fobjc-arc', '-dynamiclib',
           '-install_name', '@executable_path/../Frameworks/' + spec['name'],
           os.path.join(recipe['_dir'], 'runtime', spec['source']), '-o', dst]
    for fw in spec.get('frameworks', []):
        cmd += ['-framework', fw]
    for k, v in sorted(spec.get('defines', {}).items()):
        if not re.match(r'^[A-Z_][A-Z0-9_]*$', k) or not re.match(r'^[A-Za-z0-9._-]*$', v):
            raise RuntimeError(f'recipe define {k} is not a plain name/value')
        cmd.append(f'-D{k}="{v}"')
    run.cmd(cmd)
    return dst


def macho_uuid_base(path):
    ''
    off = 0
    with open(path, 'rb') as f:
        h = f.read(4096)
    if struct.unpack_from('>I', h)[0] == FAT_MAGIC:
        off = fat_slices(path)[CPU_ARM64]
    uid = base = None
    for cmd, body in macho_load_commands(path, off):
        if cmd == 0x1b:
            uid = body[8:24].hex()
        if cmd == 0x19 and body[8:24].split(b'\0')[0] == b'__TEXT':
            base = struct.unpack_from('<Q', body, 24)[0]
    return uid, base


def write_mapped_config(run, recipe, app, out):
    ''
    mods = []
    for name in recipe.get('mapped_dylibs', []):
        mapped = os.path.join(out, 'MacOS-arm2x86', name + '.arm64')
        source = os.path.join(app, 'Contents', 'Frameworks', name)
        uid, base = macho_uuid_base(mapped)
        suid, _ = macho_uuid_base(source)
        if not uid or uid != suid:
            raise RuntimeError(f'{name}: the translated image and the original do not carry the same LC_UUID')
        exports = {}
        for ln in run.cmd(['nm', '-gU', mapped]).stdout.splitlines():
            a = ln.split()
            if len(a) == 3 and a[2].startswith('_'):
                exports[a[2][1:]] = int(a[0], 16)
        mods.append({'name': name, 'path': '../Frameworks/' + name, 'base': base, 'uuid': uid, 'exports': exports})
        run.write(f'mapped library {name}: base {base:#x}, {len(exports)} exports')
    with open(os.path.join(out, 'mapped-dylibs.json'), 'w') as f:
        json.dump(mods, f, indent=1)


def relink(run, recipe, tsrc, out, exe_name, orig_exe, extra_dylib=None):
    ''
    xe = os.path.join(out, exe_name + '.x86')
    link, armbase, stack = [], None, None
    for cmd, body in macho_load_commands(xe):
        if cmd == 0x19 and body[8:24].split(b'\0')[0] == b'__ARMRSV':
            armbase = struct.unpack_from('<Q', body, 24)[0]
        if cmd == 0x80000028:
            stack = struct.unpack_from('<QQ', body, 8)[1]
        if cmd in (12, 24, 31, 0x80000018, 0x8000001f):
            n = struct.unpack_from('<I', body, 8)[0]
            dep = body[n:].split(b'\0')[0].decode()
            fw = re.match(r'/System/Library/Frameworks/(\w+)\.framework/', dep)
            lib = re.match(r'/usr/lib/lib([\w+-]+?)(?:\.[\d.]+)?\.dylib$', dep)
            if fw:
                link += ['-framework', fw.group(1)]
            elif dep == '/usr/lib/libobjc.A.dylib':
                link.append('-lobjc')
            elif lib and lib.group(1) != 'System':
                link.append('-l' + lib.group(1))
            elif dep != '/usr/lib/libSystem.B.dylib':
                raise RuntimeError(f'relink: unexpected dependency {dep}')
    if armbase is None or stack is None:
        raise RuntimeError('relink: the translated program has no guest reservation or no stack size')
    rt = ['shim_comp.c', 'identity.c', 'objc_bridge.c', 'tlv.c', 'cxx_bridge.cpp', 'callback_bridge.c', 'sysreg_rt.c', 'neon_rt.c']
    it = ['a64_rt.c', 'host_facts.c', 'vararg.c', 'swift_door.s', 'a64i.c', 'a64_util.c', 'a64_dpimm.c', 'a64_dpreg.c',
          'a64_brsys.c', 'a64_ldst.c', 'a64_ldstruct.c', 'a64_fp.c', 'a64_fpsc.c', 'a64_simd.c', 'a64_simd3.c', 'a64_simdsh.c',
          'a64_simdfp.c', 'a64_simdidx.c', 'a64_est.c', 'a64_crypto.c']
    x2 = xe + '.relinked'
    command = (['xcrun', 'clang', '-arch', 'x86_64', '-mmacosx-version-min=15.0', '-O1', '-w', '-Wl,-no_pie']
               + (['-Wl,-export_dynamic'] if recipe['relink'].get('export_dynamic') else [])
               + ['-Wl,-image_base,0x400000000', '-Wl,-segaddr,__TEXT,0x400000000', f'-Wl,-stack_size,{stack:#x}',
                  f'-Wl,-segaddr,__ARMRSV,{armbase:#x}', '-x', 'objective-c', os.path.join(out, 'main.c'), '-x', 'none']
               + [os.path.join(tsrc, n) for n in rt] + [os.path.join(tsrc, 'interp', n) for n in it]
               + ['-Wl,-filelist,' + os.path.join(out, 'objs.txt')] + link
               + ([extra_dylib] if extra_dylib else [])
               + ['-Wl,-U,__swift_exceptionPersonality', '-o', x2])
    run.cmd(command)
    fat = os.path.join(out, exe_name)
    run.cmd(['lipo', '-create', x2, orig_exe, '-output', fat + '.tmp'])
    os.replace(fat + '.tmp', fat)
    os.remove(x2)


def cmd_translate(a):
    root, py = a.root, a.python
    app = os.path.abspath(a.app.rstrip('/'))
    name = os.path.splitext(os.path.basename(app))[0]
    stamp = datetime.datetime.utcnow().strftime('%Y%m%dT%H%M%SZ')
    safe = re.sub(r'[^A-Za-z0-9._ -]', '_', name) or 'App'
    run = Run(os.path.join(LOG_DIR, f'{safe}-{stamp}.log'))
    run.write(f'nm-arm {open(os.path.join(root, "VERSION")).read().strip()} translate {app}')
    run.emit('check', 1, f'Checking {name}')

    if not (app.endswith('.app') and os.path.isdir(app)):
        run.fail(f'{app} is not an application bundle (.app folder)', EXIT_USAGE)
    if is_inside(app, OUT_ROOT) or os.path.realpath(app) == os.path.realpath(OUT_ROOT):
        run.fail(f'{name} is already a translated copy made by nm-arm', EXIT_NOTHING)
    try:
        with open(os.path.join(app, 'Contents', 'Info.plist'), 'rb') as f:
            info = plistlib.load(f)
        exe_name = info['CFBundleExecutable']
    except Exception as e:
        run.fail(f'{name}: cannot read Contents/Info.plist ({e})', EXIT_USAGE)
    main_exe = os.path.join(app, 'Contents', 'MacOS', exe_name)
    mi = macho_info(main_exe)
    if not mi:
        run.fail(f'{name}: {main_exe} is not a Mach-O program', EXIT_USAGE)
    if 'x86_64' in mi['archs']:
        run.fail(f'{name} already contains Intel (x86_64) code and runs on this Mac as it is: nothing to translate.',
                 EXIT_NOTHING)
    if 'arm64' not in mi['archs']:
        run.fail(f'{name} has neither arm64 nor x86_64 code ({sorted(mi["archs"])}): nothing nm-arm can translate.',
                 EXIT_NOTHING)

    recipe = None if a.no_recipe else find_recipe(root, info)
    if recipe:
        bad = recipe_mismatches(recipe, app)
        if bad:
            run.fail(f'{name} differs from the version the {recipe["name"]} recipe was qualified on ({", ".join(bad)}). '
                     f'Let Steam verify or update the game files and try again, or run with --no-recipe for a plain '
                     f'translation that has not been qualified for this game.', EXIT_REFUSED)
        probs = recipe_problems(recipe)
        if probs:
            run.fail(f'the {recipe["name"]} recipe cannot be used: ' + '; '.join(probs), EXIT_FAILED)
        run.emit('check', 2, f'Using the {recipe["name"]} recipe (translator {recipe.get("translator")})')

    gate = cpu_gate(root)
    if a.target:

        target = a.target
        if not gate.get('ok') or (gate.get('target') == 'x86-64-v2' and target == 'x86-64-v3'):
            run.emit('check', 2, f'Building for {target} as asked; this Mac ({gate.get("target") or "refused"}) '
                                 f'may not be able to run the result')
    else:
        if not gate.get('ok'):
            run.fail(gate.get('why') or 'this Mac is not supported', EXIT_REFUSED)
        target = gate['target']
    run.write(f'cpu: {gate.get("model")} -> {target} {gate.get("mattr")} (from {gate.get("source")})')
    if gate.get('note'):
        run.emit('check', 2, gate['note'])

    os.makedirs(OUT_ROOT, exist_ok=True)
    need = max(MIN_FREE_BYTES, int(recipe.get('disk_gb', 0)) << 30) if recipe else MIN_FREE_BYTES

    wdir = os.path.join(WORK_ROOT, f'{safe}-{hashlib.sha1(app.encode()).hexdigest()[:10]}')
    held = sum(os.path.getsize(os.path.join(d, f)) for d, _, fs in os.walk(wdir) for f in fs
               if not os.path.islink(os.path.join(d, f))) if os.path.isdir(wdir) else 0
    need = disk_need(recipe, held)
    for d in (OUT_ROOT, HOME):
        st = os.statvfs(d)
        if st.f_bavail * st.f_frsize < need:
            run.fail(f'{name} needs about {need >> 30} GB free while it is translated, and the disk holding {d} has '
                     f'{(st.f_bavail * st.f_frsize) >> 30} GB; free some space first', EXIT_REFUSED)
    layout = (recipe or {}).get('layout') or {}
    container = os.path.join(OUT_ROOT, layout['container']) if layout.get('container') else None
    final = os.path.join(container or OUT_ROOT, safe + '.app')
    with ManifestLock():
        m = manifest_load()
        known = {os.path.realpath(e['output']) for e in m['apps']}
    if os.path.lexists(final) and os.path.realpath(final) not in known:
        run.fail(f'{final} exists and was not made by nm-arm; move it away first', EXIT_REFUSED)

    run.emit('scan', 3, f'Looking for arm64-only code in {name}')
    programs, libraries = scan_bundle(app)
    programs.sort(key=lambda p: (p != main_exe, p))
    if main_exe not in programs:
        run.fail(f'{name}: the main program is not an arm64-only executable', EXIT_NOTHING)
    if os.environ.get('NM_ARM_MAIN_ONLY') == '1':
        programs = [main_exe]
    run.write(f'programs to translate: {programs}')
    run.write(f'arm64-only libraries/plug-ins: {libraries}')

    work = os.path.join(WORK_ROOT, f'{safe}-{hashlib.sha1(app.encode()).hexdigest()[:10]}')
    os.makedirs(work, exist_ok=True)
    t0 = time.time()
    units, patched = [], []
    try:
        n = len(programs)
        for k, prog in enumerate(programs):
            rel = os.path.relpath(prog, app)
            out = os.path.join(work, f'unit{k}')
            os.makedirs(out, exist_ok=True)
            lo, hi = 5 + 85 * k / n, 5 + 85 * (k + 1) / n
            run.emit('translate', lo, f'Translating {rel}' + (f' ({k + 1} of {n})' if n > 1 else ''))
            if recipe and prog == main_exe:
                tsrc = stage_translator(root, recipe, work)
                run_xlat2(run, root, py, prog, out, a.jobs, target, lo, hi, rel, src=tsrc, extra_env=recipe_env(recipe))
                extra = build_runtime_dylib(run, recipe, out) if recipe.get('runtime_dylib') else None
                if recipe.get('mapped_dylibs'):
                    write_mapped_config(run, recipe, app, out)
                if recipe.get('relink'):
                    run.emit('translate', hi, f'{rel}: linking with the recipe runtime')
                    thin = os.path.join(out, 'main.arm64')
                    relink(run, recipe, tsrc, out, os.path.basename(prog), thin if os.path.isfile(thin) else prog, extra)
                patched = apply_patches(run, recipe, os.path.join(out, os.path.basename(prog)))
            else:
                run_xlat2(run, root, py, prog, out, a.jobs, target, lo, hi, rel)
            units.append((prog, rel, out))
    except (RuntimeError, OSError, subprocess.SubprocessError) as e:
        run.fail(f'{e}. Work kept in {work}')



    absorbed = set()
    for _, _, out in units:
        ld = os.path.join(out, 'MacOS-arm2x86')
        if os.path.isdir(ld):
            absorbed |= {f[:-len('.arm64')] for f in os.listdir(ld) if f.endswith('.arm64')}
    untranslated = [os.path.relpath(p, app) for p in libraries if os.path.basename(p) not in absorbed]
    if untranslated:
        run.write(f'not translated (not loaded by any translated program at link time): {untranslated}')

    run.emit('assemble', 91, f'Assembling {safe}.app')
    staging = os.path.join(OUT_ROOT, f'.{safe}.app.partial-{os.getpid()}')
    shutil.rmtree(staging, ignore_errors=True)
    try:
        run.cmd(['/usr/bin/ditto', '--norsrc', app, staging])
        for prog, rel, out in units:
            dst = os.path.join(staging, rel)
            built = os.path.join(out, os.path.basename(prog))
            shutil.copyfile(built, dst + '.nmtmp')
            shutil.copymode(prog, dst + '.nmtmp')
            os.replace(dst + '.nmtmp', dst)
            libsrc = os.path.join(out, 'MacOS-arm2x86')
            libdst = os.path.join(os.path.dirname(dst), 'MacOS-arm2x86')
            if os.path.isdir(libsrc):
                shutil.rmtree(libdst, ignore_errors=True)
                os.makedirs(libdst)
                for f in sorted(os.listdir(libsrc)):
                    if f.endswith('.arm64'):
                        shutil.copyfile(os.path.join(libsrc, f), os.path.join(libdst, f))
            spec = (recipe or {}).get('runtime_dylib') if prog == main_exe else None
            if spec:
                fwd = os.path.join(staging, 'Contents', 'Frameworks')
                os.makedirs(fwd, exist_ok=True)
                shutil.copyfile(os.path.join(out, spec['name']), os.path.join(fwd, spec['name']))
            if prog == main_exe and os.path.isfile(os.path.join(out, 'mapped-dylibs.json')):
                rd = os.path.join(staging, 'Contents', 'Resources', 'nm-arm')
                os.makedirs(rd, exist_ok=True)
                shutil.copyfile(os.path.join(out, 'mapped-dylibs.json'), os.path.join(rd, 'mapped-dylibs.json'))
        for rel, text in ((recipe or {}).get('extra_files') or {}).items():
            with open(os.path.join(staging, rel), 'w') as fh:
                fh.write(text)
        foreign = foreign_files_in_macos(staging, app)
        if foreign:
            raise RuntimeError('files that are not code were put in Contents/MacOS and would break signing: '
                               + ', '.join(foreign))

        run.cmd(['/usr/bin/xattr', '-dr', 'com.apple.quarantine', staging], check=False)

        run.emit('sign', 94, 'Signing (ad hoc)')
        bundles = set()
        for prog, rel, out in units:
            dst = os.path.join(staging, rel)
            libdst = os.path.join(os.path.dirname(dst), 'MacOS-arm2x86')
            if os.path.isdir(libdst):
                for f in sorted(os.listdir(libdst)):
                    if f.endswith('.arm64'):
                        run.cmd(['codesign', '-f', '-s', '-', os.path.join(libdst, f)])
            spec = (recipe or {}).get('runtime_dylib') if prog == main_exe else None
            if spec:
                run.cmd(['codesign', '-f', '-s', '-', os.path.join(staging, 'Contents', 'Frameworks', spec['name'])])
            sign = ['codesign', '-f', '-s', '-']
            ents = filtered_entitlements(run, prog, os.path.join(out, 'entitlements.plist'))
            if ents:
                sign += ['--entitlements', ents]
            ident = ((recipe or {}).get('relink') or {}).get('identifier') if prog == main_exe else None
            ident = ident or signing_identifier(prog)
            if ident:
                sign += ['-i', ident]
            run.cmd(sign + [dst])
            bundles.update(enclosing_bundles(dst, staging))
        bundles.add(staging)

        for b in sorted(bundles, key=lambda p: -p.count('/')):
            run.cmd(['codesign', '-f', '-s', '-', '--preserve-metadata=identifier,entitlements', b])
        v = run.cmd(['codesign', '--verify', '--deep', '--strict', staging], check=False)
        if v.returncode != 0:

            run.write('strict verification failed; re-signing every nested component ad hoc')
            run.cmd(['codesign', '-f', '--deep', '-s', '-', '--preserve-metadata=identifier,entitlements', staging])
            run.cmd(['codesign', '--verify', '--deep', '--strict', staging])

        run.emit('install', 98, f'Moving into {OUT_ROOT}')
        with ManifestLock():
            m = manifest_load()
            old = None
            if os.path.lexists(final):
                if os.path.realpath(final) not in {os.path.realpath(e['output']) for e in m['apps']}:
                    raise RuntimeError(f'{final} appeared during translation and was not made by nm-arm')
                old = final + f'.old-{os.getpid()}'
                os.rename(final, old)
            if container:
                os.makedirs(container, exist_ok=True)
            os.rename(staging, final)
            if old:
                shutil.rmtree(old, ignore_errors=True)
            if container and layout.get('link_siblings'):

                src_dir = os.path.dirname(app)
                for entry in sorted(os.listdir(src_dir)):
                    if entry == os.path.basename(app) or entry.startswith('.'):
                        continue
                    lnk = os.path.join(container, entry)
                    if os.path.islink(lnk):
                        os.remove(lnk)
                    if not os.path.lexists(lnk):
                        os.symlink(os.path.join(src_dir, entry), lnk)
            m['apps'] = [e for e in m['apps'] if os.path.realpath(e['output']) != os.path.realpath(final)]
            entry = {
                'name': safe, 'source': app, 'output': final, 'target': target, 'mattr': gate.get('mattr'),
                'created': stamp, 'version': open(os.path.join(root, 'VERSION')).read().strip(),
                'source_exe_sha256': sha256_file(main_exe),
                'translated': [rel for _, rel, _ in units], 'untranslated': untranslated, 'log': run.log_path,
                'seconds': round(time.time() - t0, 1),
            }
            if recipe:
                entry.update(recipe=recipe['name'], translator=recipe.get('translator'), patches=patched)
            if container:
                entry['container'] = container
            m['apps'].append(entry)
            manifest_save(m)
    except (RuntimeError, OSError) as e:
        shutil.rmtree(staging, ignore_errors=True)
        run.fail(f'{e}. Work kept in {work}')
    if not a.keep_work:
        shutil.rmtree(work, ignore_errors=True)
    note = f'; {len(untranslated)} arm64-only component(s) were not translated (see the log)' if untranslated else ''
    if recipe and recipe.get('note'):
        note += '. ' + recipe['note']
    run.emit('done', 100, f'{safe}.app is ready in {OUT_ROOT} ({time.time() - t0:.0f} s){note}', output=final,
             target=target, untranslated=untranslated)
    return EXIT_OK


def cmd_list(a):
    with ManifestLock():
        m = manifest_load()
    apps = []
    for e in m['apps']:
        e = dict(e)
        e['path'] = e['output']
        e['exists'] = os.path.isdir(e['output'])
        apps.append(e)
    print(json.dumps({'apps': apps, 'output_dir': OUT_ROOT, 'manifest': MANIFEST}, indent=1))
    return EXIT_OK


def cmd_remove(a):
    want = a.app[:-4] if a.app.endswith('.app') else a.app
    with ManifestLock():
        m = manifest_load()
        hit = [e for e in m['apps'] if e['name'] == want or os.path.realpath(e['output']) == os.path.realpath(a.app)]
        if not hit:
            print(json.dumps({'ok': False, 'why': f'no translated app named {want} in {MANIFEST}'}))
            return EXIT_USAGE
        for e in hit:
            out = e['output']

            if not (is_inside(out, OUT_ROOT) and out.endswith('.app')):
                print(json.dumps({'ok': False, 'why': f'{out} is outside {OUT_ROOT}; refusing to delete it'}))
                return EXIT_REFUSED
            cont = e.get('container')
            if cont:
                if not (is_inside(cont, OUT_ROOT) and os.path.dirname(os.path.realpath(out)) == os.path.realpath(cont)):
                    print(json.dumps({'ok': False, 'why': f'{cont} is not a folder nm-arm made in {OUT_ROOT}'}))
                    return EXIT_REFUSED
                if os.path.isdir(cont):
                    for entry in os.listdir(cont):
                        pth = os.path.join(cont, entry)
                        if os.path.islink(pth):
                            os.remove(pth)
            if os.path.isdir(out) and not os.path.islink(out):
                shutil.rmtree(out)
            elif os.path.lexists(out):
                print(json.dumps({'ok': False, 'why': f'{out} is not a folder; refusing to delete it'}))
                return EXIT_REFUSED
        for e in hit:
            if e.get('container'):
                try:
                    os.rmdir(e['container'])
                except OSError:
                    pass
        m['apps'] = [e for e in m['apps'] if e not in hit]
        manifest_save(m)
    print(json.dumps({'ok': True, 'removed': [e['output'] for e in hit]}))
    return EXIT_OK


def cmd_logs(a):
    os.makedirs(LOG_DIR, exist_ok=True)
    print(LOG_DIR)
    return EXIT_OK


def main():
    ap = argparse.ArgumentParser(prog='nm-arm')
    ap.add_argument('--root', required=True)
    ap.add_argument('--python', default=sys.executable)
    sub = ap.add_subparsers(dest='cmd', required=True)
    t = sub.add_parser('translate')
    t.add_argument('app')
    t.add_argument('--jobs', type=int, default=None)
    t.add_argument('--keep-work', action='store_true')
    t.add_argument('--no-recipe', action='store_true', help='ignore a per-app recipe and translate plainly')
    t.add_argument('--target', choices=('x86-64-v2', 'x86-64-v3'), default=None,
                   help='code level to build for instead of the one this Mac\'s CPU check chooses')
    sub.add_parser('list')
    r = sub.add_parser('remove')
    r.add_argument('app')
    sub.add_parser('logs')
    a = ap.parse_args()
    if a.cmd == 'translate' and a.jobs is not None and a.jobs < 1:
        ap.error('--jobs must be 1 or more')
    return {'translate': cmd_translate, 'list': cmd_list, 'remove': cmd_remove, 'logs': cmd_logs}[a.cmd](a)


if __name__ == '__main__':
    sys.exit(main())
