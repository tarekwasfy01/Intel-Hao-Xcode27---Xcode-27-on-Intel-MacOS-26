#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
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
    (void)launcher_resource(guest_file, sizeof guest_file, "GuestLibcxxPath.txt");
    (void)launcher_resource(guest_root_file, sizeof guest_root_file, "GuestRootPath.txt");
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

