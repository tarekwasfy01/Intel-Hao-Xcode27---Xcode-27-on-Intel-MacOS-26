#!/bin/bash
set -euo pipefail
# Supply a Hao-embedded Xcode tool and a build directory. No installed files
# are changed. The copied host executable is only a cache-selection fixture.
tool=${1:?Usage: test-nullmoth-child-cache.sh embedded-tool runtime-build}
build=${2:?Usage: test-nullmoth-child-cache.sh embedded-tool runtime-build}
build=$(cd "$build" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/private/tmp}/hao-cache-test.XXXXXX")
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/test.c" <<'EOF'
#include <stdbool.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <errno.h>
#include <spawn.h>
#include <sys/wait.h>
extern bool hao_nullmoth_tool_path(const char *, char *);
extern int hao_spawn_retry_embedded(int, const void *, pid_t *, const char *,
    const posix_spawn_file_actions_t *, const posix_spawnattr_t *, char *const [], char *const []);
extern char **environ;
int main(int argc, char **argv) {
    char out[PATH_MAX];
    if (argc != 3) return 2;
    if (atoi(argv[2]) == 2) {
        pid_t pid;
        char *args[] = {argv[1], "nullmoth-route-fixture", NULL};
        int error = hao_spawn_retry_embedded(EBADARCH, (const void *)posix_spawn,
            &pid, argv[1], NULL, NULL, args, environ);
        int status;
        return error || waitpid(pid, &status, 0) != pid ||
               !WIFEXITED(status) || WEXITSTATUS(status);
    }
    bool selected = hao_nullmoth_tool_path(argv[1], out);
    if (selected) puts(out);
    return selected == (atoi(argv[2]) != 0) ? 0 : 1;
}
EOF
/usr/bin/clang -arch x86_64 "$tmp/test.c" -L"$build" -lhao -Wl,-rpath,"$build" -o "$tmp/test"
export HOME="$tmp/home" HAO_NULLMOTH_EXECUTABLES=1
export HAO_NULLMOTH_TOOL_FINGERPRINT=$(printf '%064d' 1)
digest=$(/usr/bin/shasum -a 256 "$tool" | /usr/bin/awk '{print $1}')
dir="$HOME/Library/Application Support/Intel-Hao-Xcode27/translations/xcode-tools/$HAO_NULLMOTH_TOOL_FINGERPRINT/$digest"
mkdir -p "$dir"
name=$(basename "$tool")
cp /bin/echo "$dir/$name"
printf '%s\n' "$digest" > "$dir/source.sha256"
/usr/bin/shasum -a 256 "$dir/$name" | /usr/bin/awk '{print $1}' > "$dir/output.sha256"
if ! "$tmp/test" "$tool" 1; then
    echo "Selection failed. Supply a tool embedded with this runtime's signed stub format." >&2
    exit 1
fi
"$tmp/test" "$tool" 2 | /usr/bin/grep -q nullmoth-route-fixture
printf 'corrupt' >> "$dir/$name"
"$tmp/test" "$tool" 0
HAO_NULLMOTH_EXECUTABLES=0 "$tmp/test" "$tool" 0
echo "NullMoth child cache selection and corruption rejection: PASS"
