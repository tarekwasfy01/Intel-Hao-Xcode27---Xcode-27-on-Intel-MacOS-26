/* Recognize only the complete opaque spawn attribute shape for which this
 * runtime has a native ABI witness. Unknown attributes follow libSystem. */
#include "spawn_pref.h"
#include <dlfcn.h>
#include <mach/machine.h>
#include <mach-o/loader.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <crt_externs.h>
#include <malloc/malloc.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

bool hao_spawn_attr_abi(const void *original)
{
    static const unsigned char expected[] = {
        0x7c,0x05,0xb2,0x44,0xcd,0xe5,0x3c,0x39,0x83,0xab,0x59,0x55,0x9f,0x79,0x40,0xae
    };
    Dl_info info;
    if (!dladdr(original, &info) || !info.dli_fname ||
        strcmp(info.dli_fname, "/usr/lib/system/libsystem_kernel.dylib")) return false;
    uintptr_t base = (uintptr_t)info.dli_fbase;
    if ((uintptr_t)original != base + 0x6355 ||
        (uintptr_t)posix_spawnattr_init != base + 0x5f7d ||
        (uintptr_t)posix_spawnattr_destroy != base + 0x6665 ||
        (uintptr_t)posix_spawnattr_getflags != base + 0x10a22 ||
        (uintptr_t)posix_spawnattr_getarchpref_np != base + 0x10ae7 ||
        (uintptr_t)posix_spawnattr_setflags != base + 0x6092 ||
        (uintptr_t)posix_spawnattr_setbinpref_np != base + 0xa4fc) return false;
    const struct mach_header_64 *header = info.dli_fbase;
    if (!header || header->magic != MH_MAGIC_64 || header->cputype != CPU_TYPE_X86_64) return false;
    const unsigned char *p = (const unsigned char *)(header + 1);
    size_t remaining = header->sizeofcmds;
    for (uint32_t i = 0; i < header->ncmds; i++) {
        if (remaining < sizeof(struct load_command)) return false;
        const struct load_command *lc = (const void *)p;
        if (lc->cmdsize < sizeof(*lc) || lc->cmdsize > remaining) return false;
        if (lc->cmd == LC_UUID) {
            const struct uuid_command *uuid = (const void *)p;
            return lc->cmdsize == sizeof(*uuid) && !memcmp(uuid->uuid, expected, sizeof(expected));
        }
        remaining -= lc->cmdsize;
        p += lc->cmdsize;
    }
    return false;
}

/* On success the caller owns OUT and destroys it on a returning syscall.
 * No pointer field, unknown flag, or non-default state is copied. */
bool hao_spawn_host_attr(const void *original, const posix_spawnattr_t *guest, posix_spawnattr_t *out)
{
    if (!guest || !*guest || !hao_spawn_attr_abi(original) || malloc_size(*guest) != 256) return false;
    short flags;
    if (posix_spawnattr_getflags(guest, &flags) || (flags != 0 && flags != POSIX_SPAWN_SETEXEC)) return false;
    cpu_type_t arm = CPU_TYPE_ARM64, host = CPU_TYPE_X86_64;
    size_t actual = 0;
    if (posix_spawnattr_init(out)) return false;
    bool ok = malloc_size(*out) == 256 && !posix_spawnattr_setflags(out, flags) &&
              !posix_spawnattr_setbinpref_np(out, 1, &arm, &actual) && actual == 1 &&
              !memcmp(*guest, *out, 256) &&
              !posix_spawnattr_setbinpref_np(out, 1, &host, &actual) && actual == 1;
    if (!ok) posix_spawnattr_destroy(out);
    return ok;
}

#include "hao/macho.h"
#include <CommonCrypto/CommonDigest.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <libkern/OSByteOrder.h>
#include <mach-o/fat.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/acl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#define GENERATIONS "/private/var/db/hao-spawn-generations/"
#ifndef O_CLOFORK
/* Tahoe's SDK predates Darwin's close-on-fork open flag. O_CLOEXEC remains
 * active; on Tahoe these read-only descriptors can survive fork until close. */
#define O_CLOFORK 0
#endif
#define SAFE_OPEN (O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_CLOFORK | O_NONBLOCK)

static bool protected_node(int fd, bool directory, dev_t device)
{
    struct stat st;
    if (fstat(fd, &st) || st.st_uid || (st.st_mode & (022 | S_ISUID | S_ISGID)) ||
        st.st_dev != device || (directory ? !S_ISDIR(st.st_mode) :
        (!S_ISREG(st.st_mode) || st.st_nlink != 1))) return false;
    acl_t acl = acl_get_fd_np(fd, ACL_TYPE_EXTENDED);
    if (!acl) return errno == ENOENT;
    acl_entry_t entry;
    errno = 0;
    int status = acl_get_entry(acl, ACL_FIRST_ENTRY, &entry);
    bool empty = status < 0 && errno == EINVAL;
    acl_free(acl);
    return empty;
}

/* All namespace objects are permanently published in a root-managed
 * generation. Follow no pathname alias, including at the root of the store. */
static int open_member(const char *path)
{
    if (strncmp(path, GENERATIONS, sizeof(GENERATIONS)-1)) return -1;
    int fd = open("/", SAFE_OPEN | O_DIRECTORY);
    struct stat root;
    if (fd < 0) return -1;
    if (fstat(fd, &root) || !protected_node(fd, true, root.st_dev)) goto fail;
    for (const char *p = path + 1; *p;) {
        const char *end = strchr(p, '/');
        size_t size = end ? (size_t)(end-p) : strlen(p);
        char component[NAME_MAX + 1];
        if (!size || size > NAME_MAX || (size == 1 && *p == '.') ||
            (size == 2 && !memcmp(p, "..", 2)) || (end && !end[1])) goto fail;
        memcpy(component, p, size);
        component[size] = 0;
        int next = openat(fd, component, SAFE_OPEN | (end ? O_DIRECTORY : 0));
        if (next < 0) goto fail;
        close(fd); fd = next;
        if (!protected_node(fd, end != NULL, root.st_dev)) goto fail;
        if (!end) return fd;
        p = end + 1;
    }
fail:
    close(fd);
    return -1;
}

struct target_receipt {
    char magic[8];
    uint8_t sha256[32], host[21], guest[21];
};

static bool load_receipt(const char *path, struct target_receipt *receipt)
{
    if (strncmp(path, GENERATIONS, sizeof(GENERATIONS)-1)) return false;
    const char *generation = path + sizeof(GENERATIONS)-1;
    const char *slash = strchr(generation, '/');
    if (!slash || slash == generation || !slash[1] || !strncmp(slash+1, ".hao-receipts/", 14)) return false;
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(path, (CC_LONG)strlen(path), digest);
    const char alphabet[] = "0123456789abcdef";
    char hex[65], filename[PATH_MAX];
    for (size_t i = 0; i < sizeof digest; i++) {
        hex[2*i] = alphabet[digest[i] >> 4];
        hex[2*i+1] = alphabet[digest[i] & 15];
    }
    hex[64] = 0;
    if (snprintf(filename, sizeof filename, "%.*s/.hao-receipts/%s",
                 (int)(slash-path), path, hex) >= (int)sizeof filename) return false;
    int fd = open_member(filename);
    if (fd < 0) return false;
    struct stat st;
    bool ok = !fstat(fd, &st) && st.st_size == sizeof *receipt &&
              pread(fd, receipt, sizeof *receipt, 0) == sizeof *receipt &&
              !memcmp(receipt->magic, "haospwn1", 8);
    close(fd);
    return ok;
}

static bool host_binding(const uint8_t *bytes, size_t length, const struct target_receipt *receipt, hao_slice *arm)
{
    if (length < sizeof(struct mach_header_64)) return false;
    const struct mach_header_64 *h = (const void *)bytes;
    if (h->magic != MH_MAGIC_64 || h->cputype != CPU_TYPE_X86_64 ||
        h->cpusubtype != CPU_SUBTYPE_X86_64_ALL || h->filetype != MH_EXECUTE ||
        h->sizeofcmds > length - sizeof *h) return false;
    const uint8_t *cmds = (const void *)(h+1);
    char why[256]; int segments;
    if (hao_macho_check_cmds(cmds,h->sizeofcmds,h->ncmds,&segments,why,sizeof why)) return false;
    hao_slice native = {.bytes=bytes,.size=length,.cmds=cmds,.ncmds=h->ncmds};
    const hao_slice_record *marker = NULL;
    for (const uint8_t *p = cmds; p < cmds+h->sizeofcmds;) {
        const struct load_command *lc = (const void *)p;
        if (lc->cmd == LC_CODE_SIGNATURE) {
            const struct linkedit_data_command *sig = (const void *)p;
            if (native.sig_size) return false;
            native.sig_off = sig->dataoff; native.sig_size = sig->datasize;
        }
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const void *)p;
            const struct section_64 *section = (const void *)(seg+1);
            for (uint32_t i = 0; i < seg->nsects; i++) {
                const struct section_64 *s = section+i;
                if (strncmp(seg->segname,"__TEXT",16) || strncmp(s->segname,"__TEXT",16) ||
                    strncmp(s->sectname,HAO_SLICE_SECTION,16)) continue;
                if (marker || (s->flags & SECTION_TYPE) != S_REGULAR || s->size != sizeof *marker ||
                    seg->fileoff > length || seg->filesize > length-seg->fileoff ||
                    s->offset < seg->fileoff || s->addr < seg->vmaddr) return false;
                uint64_t delta = s->offset - seg->fileoff;
                if (delta != s->addr-seg->vmaddr ||
                    delta > seg->filesize || s->size > seg->filesize-delta ||
                    delta > seg->vmsize || s->size > seg->vmsize-delta) return false;
                marker = (const void *)(bytes+s->offset);
            }
        }
        p += lc->cmdsize;
    }
    return marker && !hao_slice_verify(&native,NULL,why,sizeof why) &&
           (size_t)((const uint8_t *)marker-bytes) + sizeof *marker <= native.sig.code_limit &&
           receipt->host[0] == native.sig.hash_type && !memcmp(receipt->host+1,native.sig.cdhash,20) &&
           !hao_libval_bound(marker,sizeof *marker,arm,why,sizeof why) &&
           receipt->guest[0] == arm->sig.hash_type && !memcmp(receipt->guest+1,arm->sig.cdhash,20);
}

/* Caller holds runtime loader lock for the existing slice and signer helpers. */
bool hao_spawn_generation(const char *path)
{
    struct target_receipt receipt;
    if (!load_receipt(path, &receipt)) return false;
    int fd = open_member(path);
    if (fd < 0) return false;
    struct stat st;
    bool ok = false;
    uint8_t digest[CC_SHA256_DIGEST_LENGTH], *bytes = MAP_FAILED;
    hao_slice *arm = NULL;
    if (fstat(fd,&st) || !(st.st_mode & 0111) || st.st_size < 48 || st.st_size > UINT32_MAX) goto out;
    bytes = mmap(NULL,st.st_size,PROT_READ,MAP_PRIVATE,fd,0);
    if (bytes == MAP_FAILED) goto out;
    CC_SHA256(bytes,(CC_LONG)st.st_size,digest);
    if (memcmp(digest,receipt.sha256,sizeof digest)) goto out;
    const struct fat_header *fat = (const void *)bytes;
    if (OSSwapBigToHostInt32(fat->magic) != FAT_MAGIC || OSSwapBigToHostInt32(fat->nfat_arch) != 2) goto out;
    const struct fat_arch *arch = (const void *)(fat+1);
    uint32_t hostoff = 0, hostlen = 0, armoff = 0, armlen = 0;
    for (int i = 0; i < 2; i++) {
        uint32_t off = OSSwapBigToHostInt32(arch[i].offset), len = OSSwapBigToHostInt32(arch[i].size);
        if (off < 48 || (off & 7) || !len || (uint64_t)off+len > (uint64_t)st.st_size) goto out;
        switch (OSSwapBigToHostInt32(arch[i].cputype)) {
        case CPU_TYPE_X86_64: hostoff = off; hostlen = len; break;
        case CPU_TYPE_ARM64: armoff = off; armlen = len; break;
        default: goto out;
        }
    }
    if (!hostlen || !armlen || ((uint64_t)hostoff+hostlen > armoff && (uint64_t)armoff+armlen > hostoff)) goto out;
    char why[256];
    arm = hao_slice_open(fd,why,sizeof why);
    ok = arm && arm->filetype == MH_EXECUTE && arm->off == armoff && arm->size == armlen &&
         host_binding(bytes+hostoff,hostlen,&receipt,arm) &&
         hao_spawn_signed_slice(path,CPU_TYPE_X86_64,CPU_SUBTYPE_X86_64_ALL,receipt.host+1) &&
         hao_spawn_signed_slice(path,CPU_TYPE_ARM64,arm->cpusubtype,receipt.guest+1);
out:
    if (arm) hao_slice_close(arm);
    if (bytes != MAP_FAILED) munmap(bytes,st.st_size);
    close(fd);
    return ok;
}

/* An in-place embedded Xcode helper can also be requested with an ARM
 * architecture preference. Verify the signed host/guest binding before
 * retrying that same executable with its Intel slice. No new path is chosen.
 */
static pid_t spawn_verify_owner;
__attribute__((constructor)) static void spawn_verify_init(void) { spawn_verify_owner = getpid(); }

static const char *native_xcode_developer_dir(void)
{
    const char *dev = getenv("HAO_NATIVE_XCODE_DEVELOPER_DIR");
    return dev ? dev : getenv("HAO_NATIVE_ASSET_DEVELOPER_DIR");
}

static bool xcode_executable_path(const char *path, char resolved[PATH_MAX])
{
    if (!path || !realpath(path, resolved)) return false;
    const char *end = strstr(resolved, ".app/Contents/");
    if (!end) return false;
    const char *name = end;
    while (name > resolved && name[-1] != '/') name--;
    return end - name >= 5 && !strncmp(name, "Xcode", 5);
}

static bool nm_hex(const char *s)
{
    if (!s || strlen(s) != 64) return false;
    for (unsigned i = 0; i < 64; i++)
        if (!((s[i] >= '0' && s[i] <= '9') || (s[i] >= 'a' && s[i] <= 'f'))) return false;
    return true;
}

static bool nm_hash(const char *path, char hex[65], bool user_owned)
{
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    struct stat st;
    if (fd < 0) return false;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) ||
        (user_owned && (st.st_uid != getuid() || (st.st_mode & 022)))) {
        close(fd); return false;
    }
    CC_SHA256_CTX ctx;
    unsigned char buf[65536], digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Init(&ctx);
    ssize_t n;
    while ((n = read(fd, buf, sizeof buf)) > 0) CC_SHA256_Update(&ctx, buf, (CC_LONG)n);
    close(fd);
    if (n < 0) return false;
    CC_SHA256_Final(digest, &ctx);
    const char digits[] = "0123456789abcdef";
    for (unsigned i = 0; i < sizeof digest; i++) {
        hex[2*i] = digits[digest[i] >> 4]; hex[2*i+1] = digits[digest[i] & 15];
    }
    hex[64] = 0;
    return true;
}

static bool nm_read_hash(const char *path, const char *expected)
{
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    struct stat st;
    char buf[66];
    if (fd < 0) return false;
    bool ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_uid == getuid() &&
              !(st.st_mode & 022) && read(fd, buf, sizeof buf) == 65 &&
              buf[64] == '\n' && !memcmp(buf, expected, 64);
    close(fd);
    return ok;
}

/* NullMoth executables are user-cache artifacts, never eligible in a
 * privileged process. Restrict routing to verified Hao-embedded Xcode tools.
 * The cache is separate from Hao's dylib provider format. */
bool hao_nullmoth_tool_path(const char *path, char out[PATH_MAX])
{
    const char *enabled = getenv("HAO_NULLMOTH_EXECUTABLES");
    const char *fp = getenv("HAO_NULLMOTH_TOOL_FINGERPRINT");
    const char *home = getenv("HOME");
    char resolved[PATH_MAX], base[PATH_MAX], dir[PATH_MAX], file[PATH_MAX], real[PATH_MAX];
    char digest[65], output_hash[65];
    struct stat st;
    if (!enabled || strcmp(enabled, "1") || !nm_hex(fp) || !home || home[0] != '/' ||
        getuid() != geteuid() || getgid() != getegid() || !getuid() || issetugid() ||
        getpid() != spawn_verify_owner || !xcode_executable_path(path, resolved) ||
        !nm_hash(resolved, digest, false)) return false;
    const char *name = strrchr(resolved, '/');
    if (!name || !name[1]) return false;
    if (snprintf(base, sizeof base, "%s/Library/Application Support/Intel-Hao-Xcode27/translations/xcode-tools/%s/%s",
                 home, fp, digest) >= (int)sizeof base ||
        !realpath(base, dir) || strcmp(base, dir) ||
        snprintf(file, sizeof file, "%s/source.sha256", dir) >= (int)sizeof file ||
        !nm_read_hash(file, digest) ||
        snprintf(file, sizeof file, "%s/output.sha256", dir) >= (int)sizeof file) return false;
    int fd = open(file, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return false;
    char line[66];
    bool ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_uid == getuid() &&
              !(st.st_mode & 022) && read(fd, line, sizeof line) == 65 && line[64] == '\n';
    close(fd);
    if (!ok) return false;
    memcpy(output_hash, line, 64); output_hash[64] = 0;
    if (!nm_hex(output_hash) || snprintf(out, PATH_MAX, "%s/%s", dir, name + 1) >= PATH_MAX ||
        !realpath(out, real) || strcmp(out, real) || lstat(out, &st) ||
        !S_ISREG(st.st_mode) || !(st.st_mode & 0111) || (st.st_mode & (022 | S_ISUID | S_ISGID))) return false;
    char actual[65];
    return nm_hash(out, actual, true) && !strcmp(actual, output_hash) && hao_spawn_embedded(resolved);
}

bool hao_spawn_embedded(const char *path)
{
    /* Security.framework verification is not safe in a fork child before exec. */
    if (getpid() != spawn_verify_owner) return false;
    char resolved[PATH_MAX];
    if (!xcode_executable_path(path, resolved)) return false;
    int fd = open(resolved, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return false;
    struct stat st;
    uint8_t *bytes = MAP_FAILED;
    hao_slice *arm = NULL;
    bool ok = false;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) || !(st.st_mode & 0111) ||
        st.st_size < 48 || st.st_size > UINT32_MAX) goto out;
    bytes = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    if (bytes == MAP_FAILED) goto out;
    const struct fat_header *fat = (const void *)bytes;
    if (OSSwapBigToHostInt32(fat->magic) != FAT_MAGIC ||
        OSSwapBigToHostInt32(fat->nfat_arch) != 2) goto out;
    const struct fat_arch *arch = (const void *)(fat + 1);
    uint32_t hostoff = 0, hostlen = 0, armoff = 0, armlen = 0;
    for (unsigned i = 0; i < 2; i++) {
        uint32_t off = OSSwapBigToHostInt32(arch[i].offset);
        uint32_t len = OSSwapBigToHostInt32(arch[i].size);
        if (off < 48 || (off & 7) || !len || (uint64_t)off + len > (uint64_t)st.st_size) goto out;
        switch (OSSwapBigToHostInt32(arch[i].cputype)) {
        case CPU_TYPE_X86_64: hostoff = off; hostlen = len; break;
        case CPU_TYPE_ARM64: armoff = off; armlen = len; break;
        default: goto out;
        }
    }
    if (hostlen < sizeof(struct mach_header_64) || !armlen ||
        ((uint64_t)hostoff + hostlen > armoff && (uint64_t)armoff + armlen > hostoff)) goto out;
    char why[256];
    arm = hao_slice_open(fd, why, sizeof why);
    if (!arm || arm->filetype != MH_EXECUTE || arm->off != armoff || arm->size != armlen ||
        hao_slice_verify(arm, NULL, why, sizeof why)) goto out;
    const struct mach_header_64 *h = (const void *)(bytes + hostoff);
    if (h->magic != MH_MAGIC_64 || h->cputype != CPU_TYPE_X86_64 ||
        h->cpusubtype != CPU_SUBTYPE_X86_64_ALL || h->sizeofcmds > hostlen - sizeof *h) goto out;
    const uint8_t *cmds = (const void *)(h + 1);
    int segments;
    if (hao_macho_check_cmds(cmds, h->sizeofcmds, h->ncmds, &segments, why, sizeof why)) goto out;
    hao_slice native = {.bytes = bytes + hostoff, .size = hostlen, .cmds = cmds, .ncmds = h->ncmds};
    for (const uint8_t *p = cmds; p < cmds + h->sizeofcmds;) {
        const struct load_command *lc = (const void *)p;
        if (lc->cmd == LC_CODE_SIGNATURE) {
            if (lc->cmdsize < sizeof(struct linkedit_data_command) || native.sig_size) goto out;
            const struct linkedit_data_command *sig = (const void *)p;
            native.sig_off = sig->dataoff;
            native.sig_size = sig->datasize;
        }
        p += lc->cmdsize;
    }
    if (hao_slice_verify(&native, NULL, why, sizeof why)) goto out;
    /* host_binding checks the marker, its signed extent and the guest binding.
     * Populate the expected hashes from the verified slices. */
    struct target_receipt receipt = {0};
    receipt.host[0] = native.sig.hash_type;
    memcpy(receipt.host + 1, native.sig.cdhash, 20);
    receipt.guest[0] = arm->sig.hash_type;
    memcpy(receipt.guest + 1, arm->sig.cdhash, 20);
    ok = host_binding(bytes + hostoff, hostlen, &receipt, arm) &&
         hao_spawn_signed_slice(resolved, CPU_TYPE_X86_64, CPU_SUBTYPE_X86_64_ALL, receipt.host + 1) &&
         hao_spawn_signed_slice(resolved, CPU_TYPE_ARM64, arm->cpusubtype, receipt.guest + 1);
out:
    if (arm) hao_slice_close(arm);
    if (bytes != MAP_FAILED) munmap(bytes, st.st_size);
    close(fd);
    return ok;
}

/* Use native Intel Xcode tools for a small allowlist with compatible CLI and
 * SDK-facing behavior. The native installation is selected by the launcher. */
bool hao_native_xcode_tool_path(const char *path, char out[PATH_MAX])
{
    const char *dev = native_xcode_developer_dir();
    char source[PATH_MAX], target[PATH_MAX], resolved[PATH_MAX];
    if (!dev || dev[0] != '/' || getuid() == 0 || getuid() != geteuid() ||
        getgid() != getegid() || issetugid() || getpid() != spawn_verify_owner ||
        !xcode_executable_path(path, source)) return false;
    const char *suffix = strstr(source, "/Contents/Developer/");
    if (!suffix) return false;
    const char *relative = suffix + strlen("/Contents/Developer/");
    if (strcmp(relative, "usr/bin/actool") && strcmp(relative, "usr/bin/ibtool") &&
        strcmp(relative, "usr/bin/ibtoold") &&
        strcmp(relative, "Toolchains/XcodeDefault.xctoolchain/usr/bin/clang-stat-cache"))
        return false;
    if (snprintf(target, sizeof target, "%s/%s", dev, relative) >= (int)sizeof target ||
        !realpath(target, resolved) || !strcmp(source, resolved) ||
        access(resolved, X_OK)) return false;
    /* Direct entry is already executing this stub. Its loaded marker identifies
     * the current image without revalidating an unrelated on-disk executable.
     * Child routing still requires the full signed binding verification. */
    char executable[PATH_MAX], current[PATH_MAX];
    uint32_t length = sizeof executable;
    unsigned long marker_size = 0;
    bool own_stub = !_NSGetExecutablePath(executable, &length) &&
        realpath(executable, current) && !strcmp(current, source) &&
        getsectiondata((const struct mach_header_64 *)_NSGetMachExecuteHeader(),
                       "__TEXT", "__hao_slice", &marker_size) && marker_size;
    if (!own_stub && !hao_spawn_embedded(source)) return false;
    strcpy(out, resolved);
    return true;
}

bool hao_native_asset_path(const char *path, char out[PATH_MAX])
{
    return hao_native_xcode_tool_path(path, out);
}

/* Remove guest loader settings before entering the native toolchain. */
static int spawn_native_xcode_tool(const void *spawn, pid_t *pid, const char *target,
                              const posix_spawn_file_actions_t *actions,
                              const posix_spawnattr_t *attr, char *const argv[],
                              char *const envp[])
{
    const char *dev = native_xcode_developer_dir();
    if (!dev || !spawn || !envp) return EINVAL;
    size_t count = 0;
    while (envp[count]) if (++count > ARG_MAX / sizeof(char *)) return E2BIG;
    char **clean = calloc(count + 2, sizeof *clean);
    size_t length = strlen(dev) + sizeof "DEVELOPER_DIR=";
    char *setting = malloc(length);
    if (!clean || !setting) { free(clean); free(setting); return ENOMEM; }
    snprintf(setting, length, "DEVELOPER_DIR=%s", dev);
    size_t n = 0;
    for (size_t i = 0; i < count; i++) {
        if (!strncmp(envp[i], "DYLD_", 5) || !strncmp(envp[i], "HAO_", 4) ||
            !strncmp(envp[i], "INTEL_HAO_", 10) || !strncmp(envp[i], "DEVELOPER_DIR=", 14))
            continue;
        clean[n++] = envp[i];
    }
    clean[n++] = setting;
    typedef int (*spawn_fn)(pid_t *, const char *, const posix_spawn_file_actions_t *,
                            const posix_spawnattr_t *, char *const [], char *const []);
    int result = ((spawn_fn)spawn)(pid, target, actions, attr, argv, clean);
    int saved = errno;
    free(setting);
    free(clean);
    errno = saved;
    return result;
}

/* Run an unembedded ARM-only Xcode helper through the adjacent Hao CLI.
 * The CLI verifies the guest signature before loading it. No path supplied
 * by the child environment selects the executable. */
static int spawn_arm_cli(const void *spawn, pid_t *pid, const char *path,
                         const posix_spawn_file_actions_t *actions,
                         const posix_spawnattr_t *attr,
                         char *const argv[], char *const envp[])
{
    char resolved[PATH_MAX], cli[PATH_MAX];
    if (!spawn || !argv || !argv[0] || geteuid() == 0 || issetugid() ||
        getpid() != spawn_verify_owner || !xcode_executable_path(path, resolved)) return EBADARCH;
    int fd = open(resolved, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return EBADARCH;
    struct stat st;
    char why[256];
    hao_slice *arm = NULL;
    bool ok = !fstat(fd, &st) && S_ISREG(st.st_mode) && (st.st_mode & 0111) &&
              !(st.st_mode & (S_ISUID | S_ISGID)) &&
              (arm = hao_slice_open(fd, why, sizeof why)) &&
              arm->filetype == MH_EXECUTE && !hao_slice_verify(arm, NULL, why, sizeof why);
    /* Reject a native slice rather than replacing an existing executable. */
    if (ok) {
        uint32_t magic = 0;
        if (pread(fd, &magic, sizeof magic, 0) != sizeof magic) ok = false;
        else if (magic == FAT_CIGAM || magic == FAT_CIGAM_64) {
            struct fat_header h;
            if (pread(fd, &h, sizeof h, 0) != sizeof h) ok = false;
            else {
                uint32_t count = OSSwapBigToHostInt32(h.nfat_arch);
                size_t width = magic == FAT_CIGAM_64 ? sizeof(struct fat_arch_64) : sizeof(struct fat_arch);
                if (!count || count > 64) ok = false;
                for (uint32_t i = 0; ok && i < count; i++) {
                    uint32_t cpu;
                    if (pread(fd, &cpu, sizeof cpu, sizeof h + (off_t)i * width) != sizeof cpu ||
                        OSSwapBigToHostInt32(cpu) == CPU_TYPE_X86_64) ok = false;
                }
            }
        } else if (magic != MH_MAGIC_64) ok = false;
    }
    if (arm) hao_slice_close(arm);
    close(fd);
    Dl_info info;
    if (!ok || !dladdr((const void *)spawn_arm_cli, &info) || !info.dli_fname ||
        info.dli_fname[0] != '/' || strlen(info.dli_fname) >= sizeof cli) return EBADARCH;
    strcpy(cli, info.dli_fname);
    char *slash = strrchr(cli, '/');
    if (!slash || (size_t)(slash - cli) + sizeof "/hao" > sizeof cli) return EBADARCH;
    strcpy(slash, "/hao");
    if (lstat(cli, &st) || !S_ISREG(st.st_mode) || !(st.st_mode & 0111) ||
        (st.st_mode & (S_ISUID | S_ISGID))) return EBADARCH;
    size_t argc = 0;
    while (argv[argc]) { if (++argc > ARG_MAX / sizeof(char *)) return E2BIG; }
    char **child = calloc(argc + 3, sizeof *child);
    if (!child) return ENOMEM;
    child[0] = cli; child[1] = "--"; child[2] = resolved;
    for (size_t i = 1; i < argc; i++) child[i + 2] = argv[i];
    /* Preserve argv[0] through the CLI's existing routed-start handshake. */
    typedef char **(*env_fn)(const char *, char *const [], char *const [], size_t *);
    env_fn make_env = (env_fn)dlsym(RTLD_DEFAULT, "hao_identity_exec_env2");
    size_t envlen = 0;
    char **routed = make_env ? make_env(resolved, argv, envp, &envlen) : NULL;
    if (!routed || routed == MAP_FAILED) { free(child); return EBADARCH; }
    typedef int (*spawn_fn)(pid_t *, const char *, const posix_spawn_file_actions_t *,
                            const posix_spawnattr_t *, char *const [], char *const []);
    int result = ((spawn_fn)spawn)(pid, cli, actions, attr, child, routed);
    munmap(routed, envlen);
    free(child);
    return result;
}

/* Shared retry entry point for native callers intercepted by libhao_identity.
 * Returns the original error if the requested architecture cannot be safely
 * changed. File actions and the caller's environment are preserved. */
int hao_spawn_retry_embedded(int original_error, const void *original_spawn,
                             pid_t *pid, const char *path,
                             const posix_spawn_file_actions_t *actions,
                             const posix_spawnattr_t *attr,
                             char *const argv[], char *const envp[])
{
    if (original_error != EBADARCH || !original_spawn || !path ||
        geteuid() == 0 || issetugid()) return original_error;
    char cached[PATH_MAX], native[PATH_MAX];
    bool use_native = hao_native_xcode_tool_path(path, native);
    bool translated = hao_nullmoth_tool_path(path, cached);
    bool embedded = translated || hao_spawn_embedded(path);
    if (getenv("HAO_TRACE_CHILD_ROUTE"))
        fprintf(stderr, "[hao child] retry path=%s route=%s\n", path,
                translated ? "nullmoth-x86" : embedded ? "embedded-x86" : "arm-cli");
    posix_spawnattr_t host;
    if (attr) {
        if (!hao_spawn_host_attr(original_spawn, attr, &host)) return original_error;
    } else {
        /* No guest attribute object is read or copied here. Construct a
         * native object exclusively through the public host API. */
        if (posix_spawnattr_init(&host)) return original_error;
        cpu_type_t cpu = CPU_TYPE_X86_64;
        size_t count = 0;
        if (posix_spawnattr_setbinpref_np(&host, 1, &cpu, &count) || count != 1) {
            posix_spawnattr_destroy(&host);
            return original_error;
        }
    }
    typedef int (*spawn_fn)(pid_t *, const char *, const posix_spawn_file_actions_t *,
                            const posix_spawnattr_t *, char *const [], char *const []);
    int result = use_native ? spawn_native_xcode_tool(original_spawn, pid, native, actions, &host, argv, envp) : EBADARCH;
    if (!use_native || result != 0)
        result = embedded ? ((spawn_fn)original_spawn)(pid, translated ? cached : path, actions, &host, argv, envp)
                          : spawn_arm_cli(original_spawn, pid, path, actions, &host, argv, envp);
    if (translated && result != 0)
        result = ((spawn_fn)original_spawn)(pid, path, actions, &host, argv, envp);
    int saved = errno;
    if (getenv("HAO_TRACE_CHILD_ROUTE"))
        fprintf(stderr, "[hao child] retry result=%d\n", result);
    posix_spawnattr_destroy(&host);
    errno = saved;
    return result;
}

/* Resolve PATH only after a failed search. Select the first executable
 * candidate, as the original search would. Empty entries denote cwd. */
static bool spawn_search_path(const char *name, char out[PATH_MAX])
{
    if (!name || !*name) return false;
    if (strchr(name, '/')) {
        if (strlen(name) >= PATH_MAX) return false;
        strcpy(out, name);
        return true;
    }
    const char *path = getenv("PATH");
    char fallback[PATH_MAX];
    if (!path) {
        size_t n = confstr(_CS_PATH, fallback, sizeof fallback);
        if (!n || n > sizeof fallback) return false;
        path = fallback;
    }
    for (const char *p = path;;) {
        const char *end = strchr(p, ':');
        size_t n = end ? (size_t)(end - p) : strlen(p);
        int written = n >= PATH_MAX ? -1 : n ? snprintf(out, PATH_MAX, "%.*s/%s", (int)n, p, name)
                        : snprintf(out, PATH_MAX, "./%s", name);
        if (written > 0 && written < PATH_MAX && access(out, X_OK) == 0) return true;
        if (!end) break;
        p = end + 1;
    }
    return false;
}

int hao_spawn_retry_search(int error, const void *original_spawn,
                           pid_t *pid, const char *name,
                           const posix_spawn_file_actions_t *actions,
                           const posix_spawnattr_t *attr,
                           char *const argv[], char *const envp[])
{
    char path[PATH_MAX];
    if (error != EBADARCH || !spawn_search_path(name, path)) return error;
    return hao_spawn_retry_embedded(error, original_spawn, pid, path, actions, attr, argv, envp);
}

/* POSIX_SPAWN_SETEXEC preserves the process ID. Only a verified embedded
 * executable is eligible. Successful replacement does not return. */
int hao_spawn_retry_exec(int error, const void *original_spawn, const char *name,
                         int search, char *const argv[], char *const envp[])
{
    int saved = error;
    char path[PATH_MAX];
    if (error != EBADARCH || geteuid() == 0 || issetugid() ||
        !(search ? spawn_search_path(name, path) :
          (name && strlen(name) < sizeof path && (strcpy(path, name), true)))) {
        errno = saved;
        return -1;
    }
    posix_spawnattr_t attr;
    int r = posix_spawnattr_init(&attr);
    if (r) { errno = saved; return -1; }
    cpu_type_t cpu = CPU_TYPE_X86_64;
    size_t count = 0;
    r = posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETEXEC);
    if (!r) r = posix_spawnattr_setbinpref_np(&attr, 1, &cpu, &count);
    if (!r && count == 1) {
        typedef int (*spawn_fn)(pid_t *, const char *, const posix_spawn_file_actions_t *,
                                const posix_spawnattr_t *, char *const [], char *const []);
        pid_t pid;
        char cached[PATH_MAX], native[PATH_MAX];
        bool translated = hao_nullmoth_tool_path(path, cached);
        bool use_native = hao_native_xcode_tool_path(path, native);
        r = use_native ? spawn_native_xcode_tool(original_spawn, &pid, native, NULL, &attr, argv, envp) : EBADARCH;
        if (!use_native || r != 0)
            r = translated || hao_spawn_embedded(path)
            ? ((spawn_fn)original_spawn)(&pid, translated ? cached : path, NULL, &attr, argv, envp)
            : spawn_arm_cli(original_spawn, &pid, path, NULL, &attr, argv, envp);
        if (translated && r != 0)
            r = ((spawn_fn)original_spawn)(&pid, path, NULL, &attr, argv, envp);
    }
    posix_spawnattr_destroy(&attr);
    errno = r ? r : saved;
    return -1;
}
