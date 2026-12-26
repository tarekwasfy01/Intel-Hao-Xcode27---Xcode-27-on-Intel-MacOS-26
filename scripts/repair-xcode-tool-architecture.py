#!/usr/bin/env python3
"""Embed one verified Apple Xcode tool after a confirmed architecture failure.

Run --check without privileges. --apply requires root and a stopped Xcode.
Only regular, ARM-only Apple executables in two Xcode tool directories qualify.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import stat
import subprocess
import sys
import tempfile


def run(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True)


def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def inspect(xcode, tool, payload, embed):
    xcode, tool, payload, embed = map(Path, (xcode, tool, payload, embed))
    if not xcode.is_absolute() or xcode.resolve() != xcode or xcode.suffix != '.app':
        raise ValueError('Xcode must be an absolute, non-symlink app path')
    if not tool.is_absolute() or tool.resolve() != tool or not tool.is_file():
        raise ValueError('Tool must be an existing regular, non-symlink file')
    roots = (xcode / 'Contents/Developer/usr/bin',
             xcode / 'Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin')
    if tool.parent not in roots or not os.access(tool, os.X_OK):
        raise ValueError('Only executable files directly in Xcode tool directories are eligible')
    archs = run('/usr/bin/lipo', '-archs', str(tool)).stdout.split()
    if 'x86_64' in archs or not set(archs).intersection(('arm64', 'arm64e')):
        raise ValueError(f'Tool is not ARM-only: {archs}')
    arm = 'arm64e' if 'arm64e' in archs else 'arm64'
    signature = run('/usr/bin/codesign', '-d', '--arch', arm, '-vvv', str(tool)).stderr
    if 'TeamIdentifier=59GAB85EFG' not in signature:
        raise ValueError('Tool does not have the expected Apple Xcode signing identity')
    run('/usr/bin/codesign', '--verify', '--strict', '--arch', arm, str(tool))
    manifest = json.loads((payload / 'manifest.json').read_text())
    with (xcode / 'Contents/Info.plist').open('rb') as stream:
        info = plistlib.load(stream)
    if str(info['CFBundleVersion']) != manifest['xcode']['build']:
        raise ValueError('Xcode build does not match the runtime')
    if run('/usr/bin/sw_vers', '-buildVersion').stdout.strip() != manifest['target']['macos_build']:
        raise ValueError('macOS build does not match the runtime')
    runtime = xcode / 'Contents/MacOS/HaoRuntime'
    for name in ('libhao.dylib', 'libhao_identity.dylib'):
        if digest(runtime / name) != digest(payload / 'lib' / name):
            raise ValueError('Installed Xcode and repair payload use different Hao libraries')
    if not (payload / 'bin/hao-stub').is_file() or not embed.is_file():
        raise ValueError('Hao stub or embedder is missing')
    sys.path.insert(0, str(payload / 'tools'))
    import hao_macho
    wanted = manifest['cache']['uuid']
    for directory in ('/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld',
                      '/System/Library/dyld',
                      '/System/Volumes/Preboot/Cryptexes/Rosetta/System/Library/dyld'):
        for name in ('dyld_shared_cache_x86_64', 'dyld_shared_cache_x86_64h'):
            cache = Path(directory) / name
            if cache.is_file() and hao_macho.Cache(str(cache)).uuid == wanted:
                return tool, payload, embed, runtime, cache
    raise ValueError('No matching host dyld cache for this Hao payload')


def apply(tool, payload, embed, runtime, cache):
    if os.geteuid() != 0:
        raise ValueError('Administrator authorization is required')
    processes = run('/bin/ps', '-axo', 'command=').stdout.splitlines()
    xcode_root = str(runtime.parents[2]) + '/'
    if any(p.strip().startswith(xcode_root) for p in processes):
        raise ValueError('Xcode or one of its tools is still running')
    original_hash = digest(tool)
    backup_dir = Path('/Library/Application Support/Intel-Hao-Xcode27/repair-backups') / original_hash
    backup_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    backup = backup_dir / tool.name
    with tempfile.TemporaryDirectory(prefix='.hao-repair-', dir=tool.parent) as temp:
        stage = Path(temp)
        output = stage / 'embedded'
        relative = os.path.relpath(runtime, tool.parent)
        run(sys.executable, str(embed), '--translate', '--keep-library-validation',
            '--public-entitlements-only', '--x86-cache', str(cache),
            '--stub', str(payload / 'bin/hao-stub'), '--bundle-runtime', relative,
            '--save-skeletons', str(stage / 'skeletons'), '--out', str(output), str(tool))
        archs = run('/usr/bin/lipo', '-archs', str(output)).stdout.split()
        loads = run('/usr/bin/otool', '-arch', 'x86_64', '-L', str(output)).stdout
        if 'x86_64' not in archs or f'@loader_path/{relative}/libhao.dylib' not in loads:
            raise ValueError('Generated tool does not reference the expected Hao runtime')
        sig = subprocess.run(['/usr/bin/codesign', '-d', '--arch', 'x86_64',
                              '--entitlements', '-', '--xml', str(output)], capture_output=True, check=True)
        ent = plistlib.loads(sig.stdout[sig.stdout.index(b'<?xml'):])
        if not ent.get('com.apple.security.cs.allow-jit') or ent.get('com.apple.security.cs.disable-library-validation'):
            raise ValueError('Generated tool has incompatible entitlements')
        if digest(tool) != original_hash:
            raise ValueError('Tool changed during repair')
        run('/usr/bin/ditto', str(tool), str(backup))
        if digest(backup) != original_hash:
            raise ValueError('Backup verification failed')
        os.chmod(output, stat.S_IMODE(tool.stat().st_mode))
        os.replace(output, tool)
    print(f'[Hao repair] Embedded {tool}; original retained at {backup}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apply', action='store_true')
    for name in ('xcode', 'tool', 'payload', 'embed'):
        parser.add_argument(name)
    args = parser.parse_args()
    try:
        values = inspect(args.xcode, args.tool, args.payload, args.embed)
        if args.apply:
            apply(*values)
        else:
            print(f'[Hao repair] Eligible for embedding: {values[0]}')
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as exc:
        print(f'[Hao repair] Refused or failed: {exc}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
