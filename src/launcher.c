#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

static int read_line(const char *path, char *out, size_t cap)
{
    FILE *f = fopen(path, "r");
    if (!f) return -1;
    if (!fgets(out, (int)cap, f)) { fclose(f); return -1; }
    fclose(f);
    out[strcspn(out, "\r\n")] = '\0';
    return out[0] ? 0 : -1;
}

static int launcher_resource(char *out, size_t cap, const char *name)
{
    uint32_t n = PATH_MAX;
    char raw[PATH_MAX];
    if (_NSGetExecutablePath(raw, &n) != 0) return -1;
    char executable[PATH_MAX];
    if (!realpath(raw, executable)) return -1;
    char *marker = strstr(executable, "/Contents/MacOS/");
    if (!marker) return -1;
    size_t bundle_len = (size_t)(marker - executable);
    int written = snprintf(out, cap, "%.*s/Contents/Resources/%s",
                           (int)bundle_len, executable, name);
    return written > 0 && (size_t)written < cap ? 0 : -1;
}

static int make_dir(const char *path)
{
    char copy[PATH_MAX];
    size_t n = strlcpy(copy, path, sizeof copy);
    if (!n || n >= sizeof copy) return -1;
    for (char *p = copy + 1; *p; ++p) {
        if (*p != '/') continue;
        *p = '\0';
        if (mkdir(copy, 0700) != 0 && errno != EEXIST) return -1;
        *p = '/';
    }
    return mkdir(copy, 0700) == 0 || errno == EEXIST ? 0 : -1;
}

/* Resolve at launch time so Finder starts also discover a toolchain installed
 * after the launcher was built. The helper only inspects local installations. */
static int find_native_xcode(char *out, size_t cap)
{
    char helper[PATH_MAX];
    int fds[2], status;
    if (launcher_resource(helper, sizeof helper, "find-native-xcode26.sh") ||
        access(helper, R_OK) || pipe(fds)) return -1;
    pid_t pid = fork();
    if (pid == 0) {
        close(fds[0]);
        if (dup2(fds[1], STDOUT_FILENO) < 0) _exit(1);
        close(fds[1]);
        execl("/bin/bash", "bash", helper, (char *)NULL);
        _exit(1);
    }
    close(fds[1]);
    if (pid < 0) { close(fds[0]); return -1; }
    size_t used = 0;
    ssize_t n;
    char discard[256];
    while ((n = read(fds[0], discard, sizeof discard)) != 0) {
        if (n < 0) {
            if (errno == EINTR) continue;
            used = cap;
            break;
        }
        if (used < cap && (size_t)n < cap - used) {
            memcpy(out + used, discard, (size_t)n);
            used += (size_t)n;
        } else used = cap;
    }
    close(fds[0]);
    while (waitpid(pid, &status, 0) < 0) if (errno != EINTR) return -1;
    if (!WIFEXITED(status) || WEXITSTATUS(status) || !used || used >= cap) return -1;
    out[used] = '\0';
    out[strcspn(out, "\r\n")] = '\0';
    return out[0] == '/' ? 0 : -1;
}

static int ensure_ignored_plugin(const char *identifier)
{
    const char *existing = getenv("DVT_PLUG_INS_TO_IGNORE");
    size_t id_len = strlen(identifier);
    if (existing) {
        const char *p = existing;
        while (*p) {
            const char *end = strchr(p, ',');
            size_t len = end ? (size_t)(end - p) : strlen(p);
            if (len == id_len && memcmp(p, identifier, id_len) == 0) return 0;
            if (!end) break;
            p = end + 1;
        }
    }

    size_t old_len = existing ? strlen(existing) : 0;
    size_t total = old_len + (old_len ? 1 : 0) + id_len + 1;
    char *merged = malloc(total);
    if (!merged) return -1;
    if (old_len) snprintf(merged, total, "%s,%s", existing, identifier);
    else snprintf(merged, total, "%s", identifier);
    int result = setenv("DVT_PLUG_INS_TO_IGNORE", merged, 1);
    free(merged);
    return result;
}

static int remove_ignored_plugin(const char *identifier)
{
    const char *existing = getenv("DVT_PLUG_INS_TO_IGNORE");
    if (!existing || !*existing) return 0;

    size_t input_len = strlen(existing);
    char *filtered = malloc(input_len + 1);
    if (!filtered) return -1;

    const char *p = existing;
    size_t used = 0;
    size_t id_len = strlen(identifier);
    while (*p) {
        const char *end = strchr(p, ',');
        size_t len = end ? (size_t)(end - p) : strlen(p);
        if (len && !(len == id_len && memcmp(p, identifier, id_len) == 0)) {
            if (used) filtered[used++] = ',';
            memcpy(filtered + used, p, len);
            used += len;
        }
        if (!end) break;
        p = end + 1;
    }
    filtered[used] = '\0';

    int result = used ? setenv("DVT_PLUG_INS_TO_IGNORE", filtered, 1)
                      : unsetenv("DVT_PLUG_INS_TO_IGNORE");
    free(filtered);
    return result;
}

int main(int argc, char **argv)
{
    char target_file[PATH_MAX], target[PATH_MAX], target_executable[PATH_MAX];
    char target_developer_dir[PATH_MAX], icon[PATH_MAX];
    char log_dir[PATH_MAX], log_path[PATH_MAX], guest_file[PATH_MAX], guest_root_file[PATH_MAX], nullmoth_cache[PATH_MAX], nullmoth_queue[PATH_MAX];
    char guest_path[PATH_MAX], guest_root[PATH_MAX];
    guest_file[0] = guest_root_file[0] = guest_path[0] = guest_root[0] = '\0';
    const char *home = getenv("HOME");
    const char *log_override = getenv("HAO_LAUNCHER_LOG_PATH");
    if (!home || launcher_resource(target_file, sizeof target_file, "TargetPath.txt") != 0 ||
        read_line(target_file, target, sizeof target) != 0) {
        dprintf(STDERR_FILENO, "launcher: missing target Xcode path in app Resources\n");
        return 78;
    }
    /* Never substitute another Xcode merely because it contains Hao. The
     * recorded path may refer to a different toolchain after a rename. */
    char candidate_main[PATH_MAX], candidate_runtime[PATH_MAX];
    if (snprintf(candidate_main, sizeof candidate_main, "%s/Contents/MacOS/Xcode", target) >= (int)sizeof candidate_main ||
        snprintf(candidate_runtime, sizeof candidate_runtime, "%s/Contents/MacOS/HaoRuntime/libhao.dylib", target) >= (int)sizeof candidate_runtime)
        return 78;
    if (access(candidate_main, X_OK) || access(candidate_runtime, R_OK)) {
        dprintf(STDERR_FILENO, "launcher: configured Hao Xcode target not found; rerun the installer\n");
        return 78;
    }
    (void)launcher_resource(guest_file, sizeof guest_file, "GuestLibcxxPath.txt");
    (void)launcher_resource(guest_root_file, sizeof guest_root_file, "GuestRootPath.txt");
    char framework_file[PATH_MAX], framework_root[PATH_MAX];
    if ((!getenv("INTEL_HAO_COREDEVICE_OVERLAY") || strcmp(getenv("INTEL_HAO_COREDEVICE_OVERLAY"), "NO")) &&
        !getenv("HAO_GUEST_FRAMEWORK_ROOT") &&
        launcher_resource(framework_file, sizeof framework_file, "GuestFrameworkRoot.txt") == 0 &&
        read_line(framework_file, framework_root, sizeof framework_root) == 0 &&
        access(framework_root, R_OK) == 0 &&
        setenv("HAO_GUEST_FRAMEWORK_ROOT", framework_root, 1) != 0) return 71;
    const char *backend = getenv("INTEL_HAO_ASSET_BACKEND");
    if (backend && strcmp(backend, "auto") && strcmp(backend, "xcode26") && strcmp(backend, "hao")) {
        dprintf(STDERR_FILENO, "launcher: invalid asset backend\n");
        return 64;
    }
    if (!backend || strcmp(backend, "hao")) {
        char native_dev[PATH_MAX];
        if (!getenv("HAO_NATIVE_XCODE_DEVELOPER_DIR") &&
            find_native_xcode(native_dev, sizeof native_dev) == 0) {
            if (setenv("HAO_NATIVE_XCODE_DEVELOPER_DIR", native_dev, 1) ||
                setenv("HAO_NATIVE_ASSET_DEVELOPER_DIR", native_dev, 1)) return 71;
        }
        if (backend && !strcmp(backend, "xcode26") && !getenv("HAO_NATIVE_XCODE_DEVELOPER_DIR")) {
            dprintf(STDERR_FILENO, "launcher: Xcode 26 fallback unavailable; prepare it in the installer\n");
            return 69;
        }
    } else {
        unsetenv("HAO_NATIVE_XCODE_DEVELOPER_DIR");
        unsetenv("HAO_NATIVE_ASSET_DEVELOPER_DIR");
    }
    if (snprintf(target_executable, sizeof target_executable, "%s/Contents/MacOS/Xcode", target) >= (int)sizeof target_executable ||
        snprintf(target_developer_dir, sizeof target_developer_dir, "%s/Contents/Developer", target) >= (int)sizeof target_developer_dir ||
        snprintf(icon, sizeof icon, "%s/Contents/Resources/Xcode.icns", target) >= (int)sizeof icon ||
        (!log_override && snprintf(log_dir, sizeof log_dir, "%s/Library/Logs/Intel-Hao-Xcode27", home) >= (int)sizeof log_dir) ||
        (!log_override && snprintf(log_path, sizeof log_path, "%s/launcher.log", log_dir) >= (int)sizeof log_path) ||
        snprintf(nullmoth_cache, sizeof nullmoth_cache, "%s/Library/Application Support/Intel-Hao-Xcode27/nullmoth-runtime-cache", home) >= (int)sizeof nullmoth_cache ||
        snprintf(nullmoth_queue, sizeof nullmoth_queue, "%s/Library/Application Support/Intel-Hao-Xcode27/nullmoth-misses.tsv", home) >= (int)sizeof nullmoth_queue ||
        (log_override && strlcpy(log_path, log_override, sizeof log_path) >= sizeof log_path)) {
        dprintf(STDERR_FILENO, "launcher: configured path is too long\n");
        return 78;
    }
    /* SwiftPM's manifest executable must run on the physical Intel host.
     * The optional compiler is local to the Mac and is never redistributed. */
    char native_file[PATH_MAX], native_dir[PATH_MAX], manifest_helper[PATH_MAX];
    if ((!getenv("INTEL_HAO_NATIVE_MANIFEST") || strcmp(getenv("INTEL_HAO_NATIVE_MANIFEST"), "NO") != 0) &&
        launcher_resource(native_file, sizeof native_file, "NativeSwiftDeveloperDir.txt") == 0 &&
        read_line(native_file, native_dir, sizeof native_dir) == 0 &&
        launcher_resource(manifest_helper, sizeof manifest_helper, "swift-manifest-host") == 0 &&
        access(native_dir, X_OK) == 0 && access(manifest_helper, X_OK) == 0 &&
        !getenv("SWIFT_EXEC_MANIFEST")) {
        if (setenv("INTEL_HAO_MANIFEST_DEVELOPER_DIR", native_dir, 1) != 0 ||
            setenv("INTEL_HAO_GUEST_DEVELOPER_DIR", target_developer_dir, 1) != 0 ||
            setenv("SWIFT_EXEC_MANIFEST", manifest_helper, 1) != 0) return 71;
        dprintf(STDERR_FILENO, "launcher: native SwiftPM manifest compiler configured: %s\n", native_dir);
    }
    if (!log_override && make_dir(log_dir) != 0) {
        dprintf(STDERR_FILENO, "launcher: cannot create log directory: %s\n", log_dir);
        return 73;
    }
    int fd = open(log_path, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd >= 0) {
        (void)dup2(fd, STDOUT_FILENO);
        (void)dup2(fd, STDERR_FILENO);
        if (fd > STDERR_FILENO) close(fd);
    }
    /* Browser workers are strictly opt-in. The plugin falls back to Hao when
     * the local broker or phone is unavailable. */
    char worker_marker[PATH_MAX], worker_plugin[PATH_MAX], worker_socket[PATH_MAX];
    if (snprintf(worker_marker, sizeof worker_marker, "%s/Library/Application Support/Intel-Hao-Xcode27/browser-worker-enabled", home) < (int)sizeof worker_marker &&
        snprintf(worker_plugin, sizeof worker_plugin, "%s/Library/Application Support/Intel-Hao-Xcode27/browser-tools/libhao_browser_leaf.dylib", home) < (int)sizeof worker_plugin &&
        snprintf(worker_socket, sizeof worker_socket, "%s/Library/Application Support/Intel-Hao-Xcode27/browser-worker/worker.sock", home) < (int)sizeof worker_socket &&
        access(worker_marker, F_OK) == 0 && access(worker_plugin, R_OK) == 0 && access(worker_socket, F_OK) == 0) {
        setenv("INTEL_HAO_BROWSER_SOCKET", worker_socket, 1);
        setenv("INTEL_HAO_CPU_BACKENDS", worker_plugin, 1);
        setenv("INTEL_HAO_BACKEND_MODE", "first", 1);
    }
    /* Launch the embedded x86_64 Hao stub through the ordinary Xcode
     * executable. Keep this path limited to launching; the transformed
     * executable does not inherit Apple's original signing identity. */
    if (setenv("HAO_CRASH_TRACE", "1", 1) != 0 ||
        (!getenv("HAO_VERBOSE") && setenv("HAO_VERBOSE", "0", 1) != 0) ||
        setenv("HAO_DIAG_TIME", "1", 1) != 0 ||
        setenv("HAO_AOT_USE", "1", 1) != 0 ||
        setenv("HAO_NULLMOTH_CACHE", nullmoth_cache, 1) != 0 ||
        setenv("HAO_NULLMOTH_MISS_QUEUE", nullmoth_queue, 1) != 0 ||
        setenv("HAO_NULLMOTH_ENABLE_PROVIDERS", "1", 1) != 0 ||
        setenv("HAO_NULLMOTH_PREFER_PROVIDER", "1", 1) != 0 ||
        setenv("HAO_GUI_ICON", icon, 1) != 0 ||
        setenv("DEVELOPER_DIR", target_developer_dir, 1) != 0 ||
        setenv("MallocNanoZone", "0", 1) != 0) {
        dprintf(STDERR_FILENO, "launcher: cannot set Hao environment: %s\n", strerror(errno));
        return 71;
    }
    if (ensure_ignored_plugin("com.apple.dt.IDEVisionSupportCore") != 0 ||
        remove_ignored_plugin("com.apple.dt.IDEiOSPlatformSupportCore") != 0) {
        dprintf(STDERR_FILENO, "launcher: cannot configure Xcode optional plug-in fallback: %s\n", strerror(errno));
        return 71;
    }
    dprintf(STDOUT_FILENO,
            "launcher: configured DVT_PLUG_INS_TO_IGNORE=%s; MallocNanoZone=%s; DEVELOPER_DIR=%s\n",
            getenv("DVT_PLUG_INS_TO_IGNORE"), getenv("MallocNanoZone"), getenv("DEVELOPER_DIR"));

    /* A previous Xcode crash leaves AppKit's "Reopen Windows" recovery
     * prompt in the way before the welcome flow. Ignore saved application
     * state for launcher starts, including an ordinary Finder double-click. */
    /* argv slots: runner, flags, target, original args, and trailing NULL. */
    char **child_argv = calloc((size_t)argc + 3, sizeof(*child_argv));
    if (!child_argv) {
        dprintf(STDERR_FILENO, "launcher: argv allocation failed\n");
        return 71;
    }
    if (guest_file[0] && read_line(guest_file, guest_path, sizeof guest_path) == 0) {
        if (setenv("HAO_TEST_GUEST_LIBCXX", guest_path, 1) != 0) {
            dprintf(STDERR_FILENO, "launcher: cannot set guest libc++ path: %s\n", strerror(errno));
            return 71;
        }
    }
    if (guest_root_file[0] && read_line(guest_root_file, guest_root, sizeof guest_root) == 0) {
        if (setenv("HAO_GUEST_ROOT", guest_root, 1) != 0) {
            dprintf(STDERR_FILENO, "launcher: cannot set guest root: %s\n", strerror(errno));
            return 71;
        }
        dprintf(STDOUT_FILENO, "launcher: HAO_GUEST_ROOT=%s\n", guest_root);
    }

    child_argv[0] = target_executable;
    child_argv[1] = "-ApplePersistenceIgnoreState";
    child_argv[2] = "YES";
    for (int i = 1; i < argc; ++i) child_argv[i + 2] = argv[i];
    child_argv[argc + 2] = NULL;

    execv(target_executable, child_argv);
    dprintf(STDERR_FILENO, "launcher: execv Xcode stub failed: %s\n", strerror(errno));
    return 127;
}

