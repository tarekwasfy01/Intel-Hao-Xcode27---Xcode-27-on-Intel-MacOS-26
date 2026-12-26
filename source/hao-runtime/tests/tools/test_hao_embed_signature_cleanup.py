#!/usr/bin/env python3
"""Exercise stale ad-hoc signature removal on a disposable x86_64 Mach-O."""
import importlib.machinery
import importlib.util
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile

TOOLS = Path(__file__).resolve().parents[2] / "tools"
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("hao_embed", str(TOOLS / "hao-embed"))
spec = importlib.util.spec_from_loader(loader.name, loader)
hao_embed = importlib.util.module_from_spec(spec)
loader.exec_module(hao_embed)


def run():
    for tool in ("clang", "codesign", "lipo"):
        if shutil.which(tool) is None:
            print(f"SKIP: {tool} unavailable")
            return
    with tempfile.TemporaryDirectory(prefix="hao-signature-cleanup-") as temp:
        root = Path(temp)
        source = root / "probe.c"
        binary = root / "probe"
        entitlements = root / "old-entitlements.plist"
        source.write_text("int main(void) { return 0; }\n")
        subprocess.run(["clang", "-arch", "x86_64", str(source), "-o", str(binary)], check=True)
        entitlements.write_bytes(plistlib.dumps({
            "com.apple.private.test-restricted": True,
            "com.apple.security.cs.allow-jit": True,
        }))
        subprocess.run(["codesign", "--force", "--sign", "-", "--entitlements", str(entitlements), str(binary)],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        assert hao_embed.hao_codesig.signature_range(binary.read_bytes()) is not None
        assert hao_embed.remove_stale_signature(str(binary)) is True
        assert hao_embed.hao_codesig.signature_range(binary.read_bytes()) is None
        clean = root / "public-entitlements.plist"
        clean.write_bytes(plistlib.dumps({"com.apple.security.cs.allow-jit": True}))
        subprocess.run(["codesign", "--force", "--sign", "-", "--entitlements", str(clean), str(binary)],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        assert b"com.apple.private.test-restricted" not in binary.read_bytes()
        assert b"com.apple.security.cs.allow-jit" in binary.read_bytes()
    print("PASS: stale restricted-entitlement superblob removed before clean x86_64 ad-hoc signature")


if __name__ == "__main__":
    run()
