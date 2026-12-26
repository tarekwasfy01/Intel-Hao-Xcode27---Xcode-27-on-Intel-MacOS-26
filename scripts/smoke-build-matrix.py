#!/usr/bin/env python3
"""Run bounded, isolated Xcode/Hao smoke builds from a JSON project matrix."""
import argparse
import concurrent.futures
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import time

parser = argparse.ArgumentParser()
parser.add_argument("matrix", type=Path)
parser.add_argument("--output", required=True, type=Path)
parser.add_argument("--parallel", type=int, default=2)
parser.add_argument("--timeout", type=int, default=300)
parser.add_argument("--summarize", action="store_true", help="Analyze existing results without rebuilding")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = args.output.resolve()
output.mkdir(parents=True, exist_ok=True)
entries = json.loads(args.matrix.read_text())


def analyze(log):
    diagnostics = []
    signals = {"missing_headers": 0, "runtime_imports": 0, "cpu_errors": 0,
               "simulator_version_warnings": 0}
    with log.open(errors="replace") as stream:
        for line in stream:
            if re.search(r"fatal error: ['\"]?.*\.h(?:pp)?['\"]? file not found", line):
                signals["missing_headers"] += 1
            if "hao: unresolved import" in line:
                signals["runtime_imports"] += 1
            if "Bad CPU type" in line or "EBADARCH" in line:
                signals["cpu_errors"] += 1
            if "CoreSimulator is out of date" in line:
                signals["simulator_version_warnings"] += 1
            if re.search(r"fatal error:|\berror:|Bad CPU type|BUILD FAILED|CoreSimulator is out of date", line):
                if len(diagnostics) < 20:
                    diagnostics.append(line.strip()[:500])
    return {"signals": signals, "diagnostics": diagnostics}


def run(entry):
    name = entry["name"]
    if not name.replace("-", "").replace("_", "").isalnum():
        raise ValueError("Invalid matrix entry name")
    log = output / (name + ".log")
    cmd = ["/bin/bash", str(root / "scripts/xcodebuild-hao.sh"),
           "-project", entry["project"], "-scheme", entry["scheme"],
           "-sdk", entry["sdk"], "-destination", entry["destination"],
           "-configuration", entry.get("configuration", "Debug"),
           "-derivedDataPath", str(output / name), "-jobs", "4",
           "CODE_SIGNING_ALLOWED=NO", "COMPILER_INDEX_STORE_ENABLE=NO",
           *entry.get("settings", []), "build"]
    start = time.monotonic()
    with log.open("w") as stream:
        process = subprocess.Popen(cmd, stdout=stream, stderr=subprocess.STDOUT,
                                   start_new_session=True)
        try:
            code = process.wait(timeout=args.timeout)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGTERM)
            try:
                process.wait(timeout=8)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
            code = 124
    result = {"name": name, "exit": code, "seconds": round(time.monotonic()-start, 1),
              "log": str(log), **analyze(log)}
    print(json.dumps(result), flush=True)
    return result


if args.summarize:
    results = json.loads((output / "results.json").read_text())
    for result in results:
        result.update(analyze(output / (result["name"] + ".log")))
else:
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.parallel)) as pool:
        results = list(pool.map(run, entries))
(output / "results.json").write_text(json.dumps(results, indent=2) + "\n")
raise SystemExit(0 if all(r["exit"] == 0 for r in results) else 1)
