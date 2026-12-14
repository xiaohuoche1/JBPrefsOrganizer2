#ifndef JBO_LAYOUT_H
#define JBO_LAYOUT_H
#include <math.h>

/* Pure geometry only: no table queries, layout callbacks or mutable state.
 * The same functions are executed by tests/test_layout.c on CI. */
typedef struct {
    double x, width, height, textX, textWidth, textY;
    double titleHeight, iconX, iconY, chevronX, chevronY;
} JBOEntryLayout;

// A grouped footer may already be inset. Subtract only the missing inset.
static inline double JBORowInset(double tableWidth, double hostWidth, double safe) {
    double consumed=fmax(0.0,(tableWidth-hostWidth)/2.0);
    return fmax(0.0,fmax(20.0,safe+16.0)-consumed);
}
enum { JBOIconSide=29 };
static inline JBOEntryLayout JBOEntryLayoutMake(double width, double insetLeft, double insetRight,
                                               double titleHeight, int rtl, int iconHidden) {
    JBOEntryLayout r = {0};
    r.x = insetLeft;
    r.width = fmax(1.0, width - r.x - insetRight);
    r.textWidth = fmax(1.0, r.width - (iconHidden ? 57.0 : 101.0));
    r.titleHeight = ceil(fmax(1.0, titleHeight));
    r.height = fmax(49.0, r.titleHeight + 20.0);
    r.textY = (r.height - r.titleHeight) / 2.0;
    r.textX = rtl ? 37.0 : (iconHidden ? 20.0 : 64.0);
    r.iconX = rtl ? r.width - 49.0 : 20.0;
    r.iconY = (r.height - JBOIconSide) / 2.0;
    r.chevronX = rtl ? 20.0 : r.width - 29.0;
    r.chevronY = floor((r.height - 16.0) / 2.0);
    return r;
}

// Table-space edges and logical content offsets, taken from a laid-out native row.
typedef struct { double left,right,pad,title,row; } JBOFit;
static inline JBOEntryLayout JBOFitMake(double w,double left,double right,JBOFit m,double th,int rtl,int hidden) {
    JBOEntryLayout r=JBOEntryLayoutMake(w,left,right,th,rtl,hidden);
    double start=hidden ? m.pad : m.title, end=m.pad+20;
    r.iconX=rtl ? r.width-m.pad-JBOIconSide : m.pad;
    r.textX=rtl ? end : start;
    r.textWidth=fmax(1,r.width-start-end);
    r.height=fmax(m.row,r.titleHeight+16);
    r.textY=(r.height-r.titleHeight)/2;
    r.iconY=(r.height-JBOIconSide)/2;
    r.chevronX=rtl ? m.pad : r.width-m.pad-9;
    r.chevronY=floor((r.height-16)/2);
    return r;
}
#endif
