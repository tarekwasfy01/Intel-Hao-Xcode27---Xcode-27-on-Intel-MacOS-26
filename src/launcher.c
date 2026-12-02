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

int main(int argc, char **argv)
{
    char target_file[PATH_MAX], target[PATH_MAX], icon[PATH_MAX];
    char log_dir[PATH_MAX], log_path[PATH_MAX], guest_file[PATH_MAX];
    char guest_path[PATH_MAX], env_icon[PATH_MAX + 32], env_guest[PATH_MAX + 40];
    const char *home = getenv("HOME");
    if (!home || launcher_resource(target_file, sizeof target_file, "TargetPath.txt") != 0 ||
        read_line(target_file, target, sizeof target) != 0) {
        dprintf(STDERR_FILENO, "launcher: missing target Xcode path in app Resources\n");
        return 78;
    }
    if (launcher_resource(guest_file, sizeof guest_file, "GuestLibcxxPath.txt") != 0 ||
        snprintf(icon, sizeof icon, "%s/Contents/Resources/Xcode.icns", target) >= (int)sizeof icon ||
        snprintf(log_dir, sizeof log_dir, "%s/Library/Logs/Intel-Hao-Xcode27", home) >= (int)sizeof log_dir ||
        snprintf(log_path, sizeof log_path, "%s/launcher.log", log_dir) >= (int)sizeof log_path) {
        dprintf(STDERR_FILENO, "launcher: configured path is too long\n");
        return 78;
    }
    if (make_dir(log_dir) != 0) {
        dprintf(STDERR_FILENO, "launcher: cannot create log directory: %s\n", log_dir);
        return 73;
    }
    int fd = open(log_path, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd >= 0) {
        (void)dup2(fd, STDOUT_FILENO);
        (void)dup2(fd, STDERR_FILENO);
        if (fd > STDERR_FILENO) close(fd);
    }
    if (snprintf(env_icon, sizeof env_icon, "HAO_GUI_ICON=%s", icon) >= (int)sizeof env_icon) {
        dprintf(STDERR_FILENO, "launcher: icon path is too long\n");
        return 78;
    }

    char **child_argv = calloc((size_t)argc + 32, sizeof(*child_argv));
    if (!child_argv) {
        dprintf(STDERR_FILENO, "launcher: argv allocation failed\n");
        return 71;
    }
    size_t n = 0;
    child_argv[n++] = "/usr/bin/open";
    child_argv[n++] = "--stderr";
    child_argv[n++] = log_path;
    child_argv[n++] = "--env"; child_argv[n++] = "HAO_CRASH_TRACE=1";
    child_argv[n++] = "--env"; child_argv[n++] = "HAO_VERBOSE=0";
    child_argv[n++] = "--env"; child_argv[n++] = "HAO_DIAG_TIME=1";
    child_argv[n++] = "--env"; child_argv[n++] = env_icon;
    child_argv[n++] = "--env"; child_argv[n++] = "HAO_INTERP=1";
    child_argv[n++] = "--env"; child_argv[n++] = "HAO_NO_AOT=1";

    if (read_line(guest_file, guest_path, sizeof guest_path) == 0) {
        if (snprintf(env_guest, sizeof env_guest, "HAO_TEST_GUEST_LIBCXX=%s", guest_path) >= (int)sizeof env_guest) {
            dprintf(STDERR_FILENO, "launcher: guest libc++ path is too long\n");
            return 78;
        }
        child_argv[n++] = "--env";
        child_argv[n++] = env_guest;
    }

    child_argv[n++] = "-n";
    child_argv[n++] = "-a";
    child_argv[n++] = target;
    child_argv[n++] = "--args";
    for (int i = 1; i < argc; ++i) child_argv[n++] = argv[i];
    child_argv[n] = NULL;

    execv("/usr/bin/open", child_argv);
    dprintf(STDERR_FILENO, "launcher: execv /usr/bin/open failed: %s\n", strerror(errno));
    return 127;
}

