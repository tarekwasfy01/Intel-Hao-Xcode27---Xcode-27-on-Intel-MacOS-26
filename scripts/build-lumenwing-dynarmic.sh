#!/bin/bash
# Experimental native macOS build of Lumenwing's Unicorn ABI shim.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=${HAO_DYNARMIC_WORK:-"$root/.work/dynarmic-native"}
src=${DYNARMIC_SOURCE:-"$root/.work/dynarmic-port"}
inc=${UNICORN_INCLUDE:-"$root/.work/unicorn-python/unicorn/include"}
cmake=${CMAKE:-/usr/local/opt/cmake/bin/cmake}
[[ $(uname -s) == Darwin && $(uname -m) == x86_64 ]] || { echo "Requires Intel macOS" >&2; exit 69; }
[[ -x "$cmake" && -f "$src/CMakeLists.txt" && -f "$inc/unicorn/unicorn.h" ]] || {
  echo "Set CMAKE, DYNARMIC_SOURCE and UNICORN_INCLUDE to installed sources." >&2; exit 69;
}
mkdir -p "$work"
python3 - "$root/source/lumenwing/wsl/dynarmic_unicorn/unicorn_dynarmic.cpp" "$work/shim.cpp" <<'PY'
import pathlib, sys
s = pathlib.Path(sys.argv[1]).read_text()
s = s.replace("#include <dlfcn.h>", """#include <dlfcn.h>
#ifndef RTLD_DEEPBIND
#define RTLD_DEEPBIND 0
#endif
#ifndef MAP_NORESERVE
#define MAP_NORESERVE 0
#endif""")
s = s.replace('if (!path) path = "/root/macrun-tools/unicorn-src/unicorn-2.1.4/build-macrun/libunicorn.so.2";',
'''if (!path || !*path) {
            static char sibling[4096];
            Dl_info info{};
            if (!dladdr(reinterpret_cast<const void*>(&fallback), &info) || !info.dli_fname)
                return;
            std::string p(info.dli_fname);
            auto slash = p.find_last_of('/');
            if (slash == std::string::npos) return;
            p = p.substr(0, slash) + "/libunicorn.2.dylib";
            if (p.size() >= sizeof(sibling)) return;
            memcpy(sibling, p.c_str(), p.size() + 1);
            path = sibling;
        }''')
# Darwin distinguishes size_t from uint64_t in C++ declarations.
import re
s = re.sub(r'(uc_err uc_(?:mem_map|mem_map_ptr|mmio_map|mem_unmap|mem_protect)\([^\n]*?)size_t', r'\1uint64_t', s)
# Host API writes must disarm the SMC guard before copying. The caller
# invalidates the translated range with uc_ctl_remove_cache.
s = s.replace("return uc->copy(address, const_cast<void*>(bytes), size_t(size), true);",
              "uc->smc_unguard(address, address + size);\n    return uc->copy(address, const_cast<void*>(bytes), size_t(size), true);")
pathlib.Path(sys.argv[2]).write_text(s)
PY
"$cmake" -S "$root/ports/lumenwing-dynarmic" -B "$work/build" \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=x86_64 \
  -DBOOST_ROOT="${BOOST_ROOT:-$root/.work/boost_1_85_0}" -DBoost_NO_BOOST_CMAKE=ON \
  -DDYNARMIC_SOURCE="$src" -DPORT_SHIM="$work/shim.cpp" -DUNICORN_INCLUDE="$inc"
"$cmake" --build "$work/build" --target hao_lumenwing_dynarmic --parallel "${HAO_BUILD_JOBS:-4}"
out="$work/plugin"
mkdir -p "$out"
cp "$work/build/libhao_lumenwing_dynarmic.dylib" "$out/"
/usr/bin/install_name_tool -id @loader_path/libhao_lumenwing_dynarmic.dylib "$out/libhao_lumenwing_dynarmic.dylib"
# Dynarmic's stepped mode does not advance PC reliably on this port.
# Use the exclusive end address and validate the resulting PC instead.
python3 - "$root/source/hao-runtime/experimental/unicorn_leaf.c" "$work/dynarmic_leaf.c" <<'PYPORT'
from pathlib import Path
import sys
s = Path(sys.argv[1]).read_text()
s = s.replace("base + count * 4, 100000, count)", "base + count * 4, 0, 0)")
Path(sys.argv[2]).write_text(s)
PYPORT
/usr/bin/clang -arch x86_64 -O2 -dynamiclib -Dhao_unicorn_leaf=hao_dynarmic_leaf \
  -I"$root/source/hao-runtime/include" -I"$inc" \
  "$work/dynarmic_leaf.c" "$out/libhao_lumenwing_dynarmic.dylib" \
  -o "$out/libhao_dynarmic_leaf.dylib"
/usr/bin/codesign --force --sign - "$out/libhao_lumenwing_dynarmic.dylib"
/usr/bin/codesign --force --sign - "$out/libhao_dynarmic_leaf.dylib"
echo "Experimental leaf plugin: $out"
