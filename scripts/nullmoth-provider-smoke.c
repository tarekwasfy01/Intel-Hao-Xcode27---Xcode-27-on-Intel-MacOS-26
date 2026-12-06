#include "nullmoth_exports.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
    if (argc != 4) return 64;
    void *abi = dlopen(argv[1], RTLD_LAZY | RTLD_GLOBAL);
    if (!abi) { fprintf(stderr, "NullMoth ABI bridge failed: %s\n", dlerror()); return 2; }
    void *provider = dlopen(argv[2], RTLD_LAZY | RTLD_GLOBAL);
    if (!provider) { fprintf(stderr, "NullMoth provider failed: %s\n", dlerror()); return 3; }
    FILE *symbols = fopen(argv[3], "r");
    if (!symbols) { perror("source export list"); return 4; }
    char *line = NULL;
    size_t capacity = 0;
    unsigned checked = 0, missing = 0;
    while (getline(&line, &capacity, symbols) >= 0) {
        line[strcspn(line, "\r\n")] = 0;
        if (!*line) continue;
        void *address = NULL;
        checked++;
        if (!hao_nullmoth_export(argv[2], line, &address)) {
            fprintf(stderr, "Missing callable translated export: %s\n", line);
            missing++;
        }
    }
    free(line);
    fclose(symbols);
    if (missing) {
        fprintf(stderr, "Export-trie smoke failed: %u/%u callable exports missing\n", missing, checked);
        return 5;
    }
    printf("Export-trie smoke passed: %u callable source exports resolved\n", checked);
    return 0;
}
