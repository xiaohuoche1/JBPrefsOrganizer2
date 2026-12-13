#include "JBOLayout.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    unsigned cases=0;
    const double widths[]={320,375,390,393,414,430,568,667,736,844,852,932,1024};
    const double heights[]={20,24,29,34,44,58,80,120,200};
    for (unsigned w=0; w<sizeof(widths)/sizeof(widths[0]); w++) {
        for (unsigned h=0; h<sizeof(heights)/sizeof(heights[0]); h++) {
            for (int safe=0; safe<=59; safe+=59) for (int rtl=0;rtl<2;rtl++) for (int hidden=0;hidden<2;hidden++) {
                double th=heights[h];
                JBOEntryLayout a=JBOEntryLayoutMake(widths[w],safe,safe,th,rtl,hidden);
                assert(isfinite(a.height) && a.width>0 && a.height>=(hidden ? 48 : 56));
                assert(a.x>=20 && a.x+a.width<=widths[w]);
                assert(a.textX>=0 && a.textX+a.textWidth<=a.width);
                assert(a.textY>=10 && a.textY+a.titleHeight<=a.height-10);
                assert(a.textY*2+a.titleHeight==a.height);
                if (th<=24) assert(a.height==(hidden ? 48 : 56));
                assert(a.iconX>=0 && a.iconX+40<=a.width);
                assert(a.iconY>=0 && a.iconY+40<=a.height);
                assert(a.chevronX>=0 && a.chevronX+9<=a.width);
                if (hidden) {
                    assert(a.textX==(rtl ? 36.0 : 16.0));
                    JBOEntryLayout shown=JBOEntryLayoutMake(widths[w],safe,safe,th,rtl,0);
                    assert(a.textWidth==shown.textWidth+56);
                    if (!rtl) assert(a.textX+a.textWidth<=a.chevronX-8);
                    else assert(a.chevronX+9+8<=a.textX);
                } else if (!rtl) {
                    assert(a.iconX+40+16<=a.textX);
                    assert(a.textX+a.textWidth<=a.chevronX-8);
                } else {
                    assert(a.chevronX+9+8<=a.textX);
                    assert(a.textX+a.textWidth+16<=a.iconX);
                }
                JBOEntryLayout b=JBOEntryLayoutMake(widths[w],safe,safe,th,rtl,hidden);
                assert(a.height==b.height && a.textWidth==b.textWidth);
                JBOEntryLayout c=JBOEntryLayoutMake(widths[w],safe,safe,th+1,rtl,hidden);
                assert(c.height>=a.height);
                cases++;
            }
        }
    }
    printf("{\"status\":\"PASS\",\"geometry_cases\":%u,\"scope\":\"actual pure C entry layout, not UIKit runtime\"}\n",cases);
    return 0;
}
