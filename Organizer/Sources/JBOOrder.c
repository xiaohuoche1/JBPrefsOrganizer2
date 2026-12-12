#include "JBOOrder.h"
#include <string.h>
size_t JBOOrderIndices(const char * const *keys, size_t count,
                       const char * const *preferred, size_t preferredCount,
                       int favoritesOnly, size_t *out) {
    size_t written=0;
    for (size_t p=0; p<preferredCount; p++) {
        if (!preferred[p]) continue;
        for (size_t i=0; i<count; i++) {
            if (!keys[i] || strcmp(preferred[p],keys[i])) continue;
            int emitted=0;
            for (size_t j=0; j<written; j++) if (out[j]==i) { emitted=1; break; }
            if (!emitted) out[written++]=i;
            break;
        }
    }
    if (!favoritesOnly) for (size_t i=0; i<count; i++) {
        int emitted=0;
        for (size_t j=0; j<written; j++) if (out[j]==i) { emitted=1; break; }
        if (!emitted) out[written++]=i;
    }
    return written;
}
