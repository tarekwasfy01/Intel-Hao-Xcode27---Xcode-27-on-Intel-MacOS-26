#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <errno.h>
#include <stdlib.h>
#include <limits.h>
#include <sys/types.h>
#include <sys/wait.h>

extern int hao_spawn_retry_embedded(int, const void *, pid_t *, const char *,
    const posix_spawn_file_actions_t *, const posix_spawnattr_t *, char *const [], char *const []);
extern int hao_spawn_retry_search(int, const void *, pid_t *, const char *,
    const posix_spawn_file_actions_t *, const posix_spawnattr_t *, char *const [], char *const []);

static int mock_spawn(pid_t *pid, const char *path, const posix_spawn_file_actions_t *actions,
    const posix_spawnattr_t *attr, char *const argv[], char *const env[])
{
    int routed = 0, argv0 = 0, value = 0;
    for (size_t i = 0; env && env[i]; i++) {
        if (!strncmp(env[i], "HAO_ROUTED_PATH=", 16)) routed = 1;
        if (!strcmp(env[i], "HAO_ROUTED_ARGV0=custom-name")) argv0 = 1;
        if (!strcmp(env[i], "TEST_VALUE=yes")) value = 1;
    }
    const char *base = strrchr(path, '/');
    return base && !strcmp(base, "/hao") && argv && !strcmp(argv[1], "--") &&
        !strcmp(argv[3], "argument") && routed && argv0 && value && attr ? 73 : 74;
}

int main(int argc, char **argv)
{
    if (argc != 2) return 2;
    char *args[] = {"custom-name", "argument", NULL};
    char *env[] = {"TEST_VALUE=yes", NULL};
    pid_t pid = 0;
    int result = hao_spawn_retry_embedded(EBADARCH, (const void *)mock_spawn,
        &pid, argv[1], NULL, NULL, args, env);
    int unchanged = hao_spawn_retry_embedded(EACCES, (const void *)mock_spawn,
        &pid, argv[1], NULL, NULL, args, env);
    printf("ARM child route: %s; non-architecture error preserved: %s\n",
        result == 73 ? "PASS" : "FAIL", unchanged == EACCES ? "PASS" : "FAIL");
    if (result != 73 || unchanged != EACCES) return 1;
    result = hao_spawn_retry_embedded(EBADARCH, (const void *)posix_spawn,
        &pid, argv[1], NULL, NULL, args, env);
    int status = 0;
    int passed = !result && waitpid(pid, &status, 0) == pid &&
        WIFEXITED(status) && WEXITSTATUS(status) == 42;
    printf("Real Hao child execution: %s (spawn=%d, wait status=%d)\n",
        passed ? "PASS" : "FAIL", result, status);
    if (!passed) return 1;
    char directory[PATH_MAX];
    if (strlen(argv[1]) >= sizeof directory) return 2;
    strcpy(directory, argv[1]);
    char *slash = strrchr(directory, '/');
    if (!slash) return 2;
    *slash = 0;
    if (setenv("PATH", directory, 1)) return 2;
    result = hao_spawn_retry_search(EBADARCH, (const void *)posix_spawn,
        &pid, slash + 1, NULL, NULL, args, env);
    status = 0;
    passed = !result && waitpid(pid, &status, 0) == pid &&
        WIFEXITED(status) && WEXITSTATUS(status) == 42;
    printf("PATH child execution: %s\n", passed ? "PASS" : "FAIL");
    return passed ? 0 : 1;
}
