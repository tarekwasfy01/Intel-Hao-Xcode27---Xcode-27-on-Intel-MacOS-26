#!/usr/bin/env python3
"""The Xcode ad-hoc stub must not inherit Apple-restricted entitlements."""

import importlib.machinery
import importlib.util
from pathlib import Path
import sys

TOOLS = (Path(sys.argv[1]).resolve().parent if __name__ == "__main__" and len(sys.argv) > 1
         else Path(__file__).resolve().parents[2] / "tools")
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("hao_embed", str(TOOLS / "hao-embed"))
spec = importlib.util.spec_from_loader(loader.name, loader)
hao_embed = importlib.util.module_from_spec(spec)
loader.exec_module(hao_embed)


def test_public_entitlement_filter():
    original = {
        "application-identifier": "TEAM.com.apple.dt.Xcode",
        "com.apple.private.system_installd.connection": True,
        "com.apple.security.temporary-exception.files.absolute-path.read-only": ["/private/tmp/*"],
        "com.apple.security.cs.allow-jit": True,
        "com.apple.security.cs.disable-library-validation": True,
        "com.apple.security.get-task-allow": True,
    }
    assert hao_embed.stub_entitlements(original, public_only_mode=True, keep_library_validation=True) == {
        "com.apple.security.cs.allow-jit": True,
        "com.apple.security.get-task-allow": True,
    }


def test_xcode_installer_entitlement_is_scoped():
    original = {
        "application-identifier": "TEAM.com.apple.dt.Xcode",
        "com.apple.private.system_installd.connection": True,
        "com.apple.private.other": True,
        "com.apple.security.cs.allow-jit": True,
        "com.apple.security.cs.disable-library-validation": True,
    }
    expected = {
        "com.apple.security.cs.allow-jit": True,
        "com.apple.private.system_installd.connection": True,
    }
    assert hao_embed.stub_entitlements(
        original, public_only_mode=True, keep_library_validation=True,
        xcode_system_installer=True,
    ) == expected
    assert hao_embed.stub_entitlements(
        original, public_only_mode=True, keep_library_validation=True,
        xcode_system_installer=False,
    ) == {"com.apple.security.cs.allow-jit": True}


if __name__ == "__main__":
    test_public_entitlement_filter()
    test_xcode_installer_entitlement_is_scoped()
    print("PASS: system installer entitlement is preserved only for Xcode's primary stub")
