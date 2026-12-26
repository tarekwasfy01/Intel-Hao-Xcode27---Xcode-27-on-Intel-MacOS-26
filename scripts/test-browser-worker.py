#!/usr/bin/env python3
"""Local broker/adapter integration smoke. No phone or public listener needed."""
import base64, ctypes, json, os, re, ssl, struct, subprocess, tempfile, time
from pathlib import Path
from urllib.request import Request, urlopen

root = Path(__file__).resolve().parents[1]
tools = root / ".work/browser-worker"
with tempfile.TemporaryDirectory() as temp:
    state = Path(temp) / "state"
    proc = subprocess.Popen([str(tools / "hao-browser-worker"), "-state", str(state),
                             "-listen", "127.0.0.1:18766", "-web", str(tools / "worker-web")],
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        line = proc.stdout.readline()
        match = re.search(r"https://127.0.0.1:18766/#([0-9a-f]+)", line)
        assert match, line
        token = match.group(1)
        os.environ["INTEL_HAO_BROWSER_SOCKET"] = str(state / "worker.sock")
        lib = ctypes.CDLL(str(tools / "libhao_browser_leaf.dylib"))
        lib.hao_cpu_leaf.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t]
        import threading
        cpu = ctypes.create_string_buffer(0x420)
        struct.pack_into("<Q", cpu, 0, 41)
        struct.pack_into("<Q", cpu, 0x100, 0x2000)
        instruction = ctypes.c_uint32(0x91000400)
        results = []
        thread = threading.Thread(target=lambda: results.append(lib.hao_cpu_leaf(cpu, ctypes.byref(instruction), 1)))
        thread.start()
        headers = {"Authorization": "Bearer " + token}
        context = ssl._create_unverified_context()  # ephemeral local test certificate
        def request(path, data=None):
            req = Request("https://127.0.0.1:18766" + path, data=data, headers=headers)
            return urlopen(req, context=context, timeout=2).read()
        job = json.loads(request("/v1/job"))
        wire = bytearray(base64.b64decode(job["data"]))
        struct.pack_into("<Q", wire, 4, 0x2004)
        struct.pack_into("<Q", wire, 20, 42)
        request("/v1/result", json.dumps({"id": job["id"], "data": base64.b64encode(wire).decode()}).encode())
        thread.join(2)
        assert results == [1] and struct.unpack_from("<Q", cpu, 0)[0] == 42
        assert struct.unpack_from("<Q", cpu, 0x100)[0] == 0x2004
        print("Browser broker and Hao adapter smoke passed")
    finally:
        proc.terminate()
        proc.wait(timeout=5)
