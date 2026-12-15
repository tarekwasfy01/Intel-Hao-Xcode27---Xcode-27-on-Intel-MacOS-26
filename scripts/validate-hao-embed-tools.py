#!/usr/bin/env python3
"""Verify that the shipped Hao embedder can import its local modules."""
import importlib
import pathlib
import sys

root = pathlib.Path(sys.argv[1]).resolve()
sys.dont_write_bytecode = True
sys.path.insert(0, str(root))
for name in ("hao_fat", "hao_codesig", "hao_root", "hao_macho", "stub_identity_gate"):
    expected = root / (name + ".py")
    if not expected.is_file():
        raise SystemExit(f"Missing Hao embedder dependency: {expected}")
    module = importlib.import_module(name)
    if pathlib.Path(module.__file__).resolve() != expected:
        raise SystemExit(f"Unexpected Hao embedder module: {module.__file__}")
print("Hao embedder dependencies verified.")
