#ifndef JBO_LAYOUT_H
#define JBO_LAYOUT_H
#include <math.h>

/* Pure geometry only: no table queries, layout callbacks or mutable state.
 * The same functions are executed by tests/test_layout.c on CI. */
typedef struct {
    double x, width, height, textX, textWidth, textY;
    double titleHeight, subtitleY, subtitleHeight, iconX, iconY, chevronX, chevronY;
} JBOEntryLayout;

static inline JBOEntryLayout JBOEntryLayoutMake(double width, double safeLeft, double safeRight,
                                               double titleHeight, double subtitleHeight, int rtl, int iconHidden) {
    JBOEntryLayout r = {0};
    r.x = fmax(20.0, safeLeft + 16.0);
    r.width = fmax(1.0, width - r.x - fmax(20.0, safeRight + 16.0));
    r.textWidth = fmax(1.0, r.width - (iconHidden ? 52.0 : 108.0));
    r.titleHeight = ceil(fmax(1.0, titleHeight));
    r.subtitleHeight = ceil(fmax(1.0, subtitleHeight));
    double bodyHeight = r.titleHeight + 4.0 + r.subtitleHeight;
    r.height = ceil(fmax(80.0, bodyHeight + 32.0));
    r.textY = floor((r.height - bodyHeight) / 2.0);
    r.subtitleY = r.textY + r.titleHeight + 4.0;
    r.textX = rtl ? 36.0 : (iconHidden ? 16.0 : 72.0);
    r.iconX = rtl ? r.width - 56.0 : 16.0;
    r.iconY = floor((r.height - 40.0) / 2.0);
    r.chevronX = rtl ? 19.0 : r.width - 28.0;
    r.chevronY = floor((r.height - 16.0) / 2.0);
    return r;
}
#endif
