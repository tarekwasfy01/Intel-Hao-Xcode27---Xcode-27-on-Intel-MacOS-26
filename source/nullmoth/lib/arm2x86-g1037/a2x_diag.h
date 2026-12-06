
#ifndef A2X_DIAG_H
#define A2X_DIAG_H
#include <stdio.h>
#ifdef __cplusplus
extern "C" {
#endif
FILE *a2x_diag_stream(void);
#ifdef __cplusplus
}
#endif
#undef stderr
#define stderr (a2x_diag_stream())
#endif
