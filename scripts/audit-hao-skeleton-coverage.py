#!/usr/bin/env python3
"""Audit executable coverage without modifying Xcode or generating code."""
import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess
import sys

from skeleton_inventory import image_key, valid_pair


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tools", type=Path, required=True, help="directory containing hao_fat.py")
    parser.add_argument("--skeletons", type=Path, required=True)
    selection = parser.add_mutually_exclusive_group(required=True)
    selection.add_argument("--paths", type=Path, help="one executable path per line")
    selection.add_argument("--xcode", type=Path, help="scan the entire Xcode application")
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(args.tools.resolve()))
    import hao_fat

    if args.paths:
        paths = args.paths.read_text().splitlines()
    else:
        import importlib.util
        scanner = Path(__file__).with_name("list-xcode-universal-tools.py")
        spec = importlib.util.spec_from_file_location("hao_universal_scan", scanner)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        app = args.xcode.resolve()
        paths = subprocess.check_output(
            [sys.executable, str(args.tools / "hao-embed"), "--scan", str(app)], text=True
        ).splitlines()
        paths.extend(module.scan(str(app), str(args.tools.resolve())))

    records = []
    for path in dict.fromkeys(paths):
        if not path:
            continue
        record = {"path": path}
        try:
            parts = hao_fat.slices(Path(path).read_bytes())
            arm = next((data for cpu, _, data in parts if cpu == hao_fat.CPU_ARM64), None)
            host = next((data for cpu, _, data in parts if cpu == hao_fat.CPU_X86_64), None)
            if arm is None or len(arm) < 32 or int.from_bytes(arm[12:16], "little") != 2:
                record["status"] = "not-arm-executable"
            else:
                commands = list(hao_fat.load_commands(arm))
                platforms = sorted({int.from_bytes(arm[o+8:o+12], "little")
                                    for c, o, n in commands if c == 0x32 and n >= 24})
                record["platforms"] = platforms
                loads = set()
                if host is not None:
                    for cmd, off, size in hao_fat.load_commands(host):
                        if cmd not in (0xC, 0x80000018, 0x8000001F, 0x20, 0x80000023) or size < 24:
                            continue
                        name_offset = int.from_bytes(host[off+8:off+12], "little")
                        if 24 <= name_offset < size:
                            loads.add(host[off+name_offset:off+size].split(b"\0")[0].split(b"/")[-1])
                wrapped = {b"libhao.dylib", b"libhao_identity.dylib"} <= loads
                if wrapped:
                    record["status"] = "hao-linked"
                elif platforms and 1 not in platforms:
                    record["status"] = "non-macos-target"
                else:
                    key = image_key(path)
                    record["sha256"] = key
                    record["status"] = "skeleton-ready" if valid_pair(args.skeletons, key) else "skeleton-missing"
        except (OSError, ValueError, TypeError, IndexError) as error:
            record.update(status="unreadable", error=str(error))
        records.append(record)
    counts = dict(Counter(record["status"] for record in records))
    args.report.write_text(json.dumps({"counts": counts, "images": records}, indent=2) + "\n")
    print(json.dumps(counts, sort_keys=True))


if __name__ == "__main__":
    main()
