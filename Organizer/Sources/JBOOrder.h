#ifndef JBO_ORDER_H
#define JBO_ORDER_H
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
/* Inputs may contain duplicate/unknown preferred IDs. No ID is emitted twice.
 * Keys must be unique, non-NULL UTF-8; output has capacity at least count. */
size_t JBOOrderIndices(const char * const *keys, size_t count,
                       const char * const *preferred, size_t preferredCount,
                       int favoritesOnly, size_t *out);
#ifdef __cplusplus
}
#endif
#endif
