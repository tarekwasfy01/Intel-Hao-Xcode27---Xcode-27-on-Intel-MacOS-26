#ifndef HAO_NULLMOTH_EXPORTS_H
#define HAO_NULLMOTH_EXPORTS_H

#include <stdbool.h>

/* Resolve a callable x86_64 wrapper from a loaded NullMoth image's Mach-O
 * export trie. Native dlsym has not exposed xlat2's generated exports on the
 * target macOS build, even though the trie contains them. */
bool hao_nullmoth_export(const char *image_path, const char *symbol, void **address);

#endif
