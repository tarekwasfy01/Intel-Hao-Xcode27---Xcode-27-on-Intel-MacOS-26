#include "nullmoth_exports.h"

#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <stdint.h>
#include <string.h>

static uint64_t nm_uleb(const uint8_t **p, const uint8_t *end, bool *ok)
{
    uint64_t value = 0;
    unsigned shift = 0;
    while (*p < end && shift < 64) {
        uint8_t byte = *(*p)++;
        if (shift == 63 && (byte & 0x7e)) { *ok = false; return 0; }
        value |= (uint64_t)(byte & 0x7f) << shift;
        if (!(byte & 0x80)) return value;
        shift += 7;
    }
    *ok = false;
    return 0;
}

static bool nm_export_offset(const uint8_t *start, size_t size, const char *name,
                             uint64_t *offset)
{
    const uint8_t *end = start + size, *node = start;
    const char *part = name;
    for (size_t depth = 0; depth <= strlen(name); depth++) {
        bool ok = true;
        const uint8_t *p = node;
        uint64_t terminal = nm_uleb(&p, end, &ok);
        if (!ok || terminal > (uint64_t)(end - p)) return false;
        const uint8_t *children = p + terminal;
        if (!*part) {
            if (!terminal) return false;
            const uint8_t *q = p;
            uint64_t flags = nm_uleb(&q, children, &ok);
            if (!ok || flags & (EXPORT_SYMBOL_FLAGS_REEXPORT | EXPORT_SYMBOL_FLAGS_STUB_AND_RESOLVER) ||
                (flags & EXPORT_SYMBOL_FLAGS_KIND_MASK) != EXPORT_SYMBOL_FLAGS_KIND_REGULAR)
                return false;
            *offset = nm_uleb(&q, children, &ok);
            return ok && q == children;
        }
        const uint8_t *q = children;
        if (q >= end) return false;
        unsigned count = *q++;
        const uint8_t *next = NULL;
        for (unsigned i = 0; i < count; i++) {
            const char *edge = (const char *)q;
            size_t edge_len = strnlen(edge, (size_t)(end - q));
            if (!edge_len || edge_len == (size_t)(end - q)) return false;
            q += edge_len + 1;
            uint64_t child = nm_uleb(&q, end, &ok);
            if (!ok || child >= size) return false;
            if (!strncmp(part, edge, edge_len)) {
                part += edge_len;
                next = start + child;
                break;
            }
        }
        if (!next) return false;
        node = next;
    }
    return false;
}

static bool nm_loaded_export(const struct mach_header_64 *header, intptr_t slide,
                             const char *symbol, void **address)
{
    if (!header || header->magic != MH_MAGIC_64 || header->cputype != CPU_TYPE_X86_64 ||
        header->sizeofcmds > (1u << 24)) return false;
    const uint8_t *p = (const uint8_t *)(header + 1), *end = p + header->sizeofcmds;
    const struct segment_command_64 *linkedit = NULL;
    uint32_t dataoff = 0, datasize = 0;
    for (uint32_t i = 0; i < header->ncmds && p + sizeof(struct load_command) <= end; i++) {
        const struct load_command *lc = (const void *)p;
        if (lc->cmdsize < sizeof *lc || lc->cmdsize > (uint64_t)(end - p)) return false;
        if (lc->cmd == LC_SEGMENT_64 && lc->cmdsize >= sizeof(struct segment_command_64)) {
            const struct segment_command_64 *seg = (const void *)lc;
            if (!strncmp(seg->segname, "__LINKEDIT", sizeof seg->segname)) linkedit = seg;
        } else if (lc->cmd == LC_DYLD_EXPORTS_TRIE && lc->cmdsize >= sizeof(struct linkedit_data_command)) {
            const struct linkedit_data_command *ld = (const void *)lc;
            dataoff = ld->dataoff; datasize = ld->datasize;
        } else if ((lc->cmd == LC_DYLD_INFO || lc->cmd == LC_DYLD_INFO_ONLY) && lc->cmdsize >= sizeof(struct dyld_info_command)) {
            const struct dyld_info_command *di = (const void *)lc;
            dataoff = di->export_off; datasize = di->export_size;
        }
        p += lc->cmdsize;
    }
    if (!linkedit || !datasize || dataoff < linkedit->fileoff ||
        (uint64_t)dataoff + datasize > linkedit->fileoff + linkedit->filesize) return false;
    const uint8_t *trie = (const uint8_t *)(uintptr_t)(linkedit->vmaddr + (uint64_t)slide +
                                                       (dataoff - linkedit->fileoff));
    uint64_t offset;
    if (!nm_export_offset(trie, datasize, symbol, &offset) || offset > UINTPTR_MAX - (uintptr_t)slide)
        return false;
    uintptr_t target = (uintptr_t)slide + (uintptr_t)offset;
    p = (const uint8_t *)(header + 1);
    bool executable = false;
    for (uint32_t i = 0; i < header->ncmds && p + sizeof(struct load_command) <= end; i++) {
        const struct load_command *lc = (const void *)p;
        if (lc->cmdsize < sizeof *lc || lc->cmdsize > (uint64_t)(end - p)) return false;
        if (lc->cmd == LC_SEGMENT_64 && lc->cmdsize >= sizeof(struct segment_command_64)) {
            const struct segment_command_64 *seg = (const void *)lc;
            uint64_t lo = seg->vmaddr + (uint64_t)slide;
            if ((seg->initprot & VM_PROT_EXECUTE) && target >= lo && target - lo < seg->vmsize) {
                executable = true;
                break;
            }
        }
        p += lc->cmdsize;
    }
    if (!executable) return false; /* data exports are guest addresses, not host pointers */
    *address = (void *)target;
    return true;
}

bool hao_nullmoth_export(const char *image_path, const char *symbol, void **address)
{
    if (!image_path || !symbol || !*symbol || !address) return false;
    char name[4096];
    size_t n = strnlen(symbol, sizeof name);
    if (n >= sizeof name - 1) return false;
    if (symbol[0] == '_') memcpy(name, symbol, n + 1);
    else { name[0] = '_'; memcpy(name + 1, symbol, n + 1); }
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *loaded = _dyld_get_image_name(i);
        if (!loaded || strcmp(loaded, image_path)) continue;
        return nm_loaded_export((const struct mach_header_64 *)_dyld_get_image_header(i),
                                _dyld_get_image_vmaddr_slide(i), name, address);
    }
    return false;
}
