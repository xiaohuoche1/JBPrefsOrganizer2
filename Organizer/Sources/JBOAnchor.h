#ifndef JBO_ANCHOR_H
#define JBO_ANCHOR_H
#include "JBOPlacement.h"
#include <math.h>

/* An accessory can add empty groups or even another Bluetooth link. Never
 * select that link ahead of an airplane-mode row in a later section. */
enum { JBOWeakLink=1, JBOWireless=2, JBOFlightGroup=3, JBOFlight=4 };
static inline int JBOAnchorRank(const char *s) {
    char k[96]; unsigned n=0;
    if (!s) return 0;
    while (*s) {
        unsigned char c=(unsigned char)*s++;
        if (c=='_' || c=='-' || c=='.' || c==' ') continue;
        if (c>=128 || n+1>=sizeof(k)) return 0;
        k[n++]=(char)((c>='A' && c<='Z') ? c+32 : c);
    }
    k[n]=0;
    if (!strcmp(k,"airplanemode") || !strcmp(k,"airplane") || !strcmp(k,"psuiairplanemodecontroller") ||
        !strcmp(k,"psairplanemodecontroller") || !strcmp(k,"psuiairplanemodecell")) return JBOFlight;
    if (!strcmp(k,"airplanemodegroup")) return JBOFlightGroup;
    if (!strcmp(k,"wifi") || !strcmp(k,"wlan")) return JBOWireless;
    return !strcmp(k,"bluetooth") ? JBOWeakLink : 0;
}

/* Prefer an actually displayed, identified row over a flat group count.
 * An offscreen/invalid table mapping is not a reason to change a live header. */
static inline long JBOLiveSection(long cached, long mapped, int mappedRank,
                                  long visible, int visibleRank) {
    if (visible>=0 && visibleRank>0 && (mapped<0 || visibleRank>=mappedRank)) return visible;
    if (mapped>=0 && mappedRank>0) return mapped;
    return cached;
}
// A native mapping can remain stale after an accessory section is inserted.
// Keep a path already verified on screen until the specifier revision changes.
static inline long JBOConfirmSection(long confirmed,long visible,int visibleRank,int mappedRank) {
    if (visible>=0 && visibleRank>0 && visibleRank>=mappedRank) return visible;
    return confirmed;
}
static inline long JBOStableSection(long cached,long mapped,int mappedRank,long visible,int visibleRank,long confirmedSection) {
    if (confirmedSection>=0 && (visible<0 || visibleRank<mappedRank)) return confirmedSection;
    return JBOLiveSection(cached,mapped,mappedRank,visible,visibleRank);
}
static inline int JBOIsFlush(int attached, int firstRow, double gap, double scale) {
    return attached && firstRow && isfinite(gap) && fabs(gap)<=1.0/(scale>1 ? scale : 1)+0.001;
}
/* One repair per mismatch episode. Scrolling offscreen is not a mismatch. */
static inline int JBORepairNeeded(int changed,int visible,int bad,int attempted) {
    return changed || (visible && bad && !attempted);
}
#endif
