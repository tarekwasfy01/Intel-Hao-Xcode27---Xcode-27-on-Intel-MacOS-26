#pragma once
#include <spawn.h>
#include <stdbool.h>
#include <limits.h>

bool hao_spawn_attr_abi(const void *original);
bool hao_spawn_host_attr(const void *original, const posix_spawnattr_t *guest, posix_spawnattr_t *out);
bool hao_spawn_generation(const char *path);
void hao_spawn_process_start(void);
bool hao_spawn_embedded(const char *path);
bool hao_nullmoth_tool_path(const char *path, char out[PATH_MAX]);
bool hao_native_xcode_tool_path(const char *path, char out[PATH_MAX]);
/* Preserve the earlier exported entry point used by already-built Hao stubs. */
bool hao_native_asset_path(const char *path, char out[PATH_MAX]);
int hao_spawn_retry_exec(int error, const void *spawn, const char *path, int search,
                         char *const argv[], char *const envp[]);
int hao_spawn_retry_embedded(int error, const void *spawn, pid_t *pid, const char *path,
                             const posix_spawn_file_actions_t *actions,
                             const posix_spawnattr_t *attr, char *const argv[], char *const envp[]);
