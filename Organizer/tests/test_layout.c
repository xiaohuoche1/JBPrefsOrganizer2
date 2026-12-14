#include "JBOLayout.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    JBOFit fit={16,16,16,61,44};
    JBOEntryLayout small=JBOFitMake(393,16,16,fit,21,0,0);
    assert(small.width==361 && small.height==44 && small.x+small.iconX==32 && small.x+small.textX==77);
    JBOFit large={20,20,20,64,49};
    for (int n=0;n<2;n++) for (int rtl=0;rtl<2;rtl++) for (int hidden=0;hidden<2;hidden++) {
        JBOFit f=n?large:fit;
        for(int w=320;w<1000;w+=7) for(int inset=0;inset<=16;inset+=4) {
            JBOEntryLayout r=JBOFitMake(w-2*inset,f.left-inset,f.right-inset,f,21,rtl,hidden);
            assert(r.x+inset==f.left && r.width==w-f.left-f.right && r.height==f.row);
            assert((rtl?r.width-r.iconX-29:r.iconX)==f.pad);
            assert((rtl?r.width-r.textX-r.textWidth:r.textX)==(hidden?f.pad:f.title));
            assert(JBOFitMake(w,f.left,f.right,f,91,rtl,hidden).height>=107);
        }
    }
    unsigned cases=0;
    for (int host=390; host<=430; host+=2) {
        double inset=JBORowInset(430,host,0);
        JBOEntryLayout r=JBOEntryLayoutMake(host,inset,inset,21,0,0);
        double edge=(430-host)/2.0+r.x;
        assert(edge==20 && r.width==390 && r.height==49);
        assert(JBOIconSide==29 && edge+r.iconX==40 && r.iconY==10);
        assert(edge+r.textX==84 && r.chevronX+9==370);
    }
    const double widths[]={320,375,390,393,414,430,568,667,736,844,852,932,1024};
    const double heights[]={20,24,29,34,44,58,80,120,200};
    for (unsigned w=0; w<sizeof(widths)/sizeof(widths[0]); w++) {
        for (unsigned h=0; h<sizeof(heights)/sizeof(heights[0]); h++) {
            for (int safe=0; safe<=59; safe+=59) for (int rtl=0;rtl<2;rtl++) for (int hidden=0;hidden<2;hidden++) {
                double th=heights[h];
                double inset=JBORowInset(widths[w],widths[w],safe);
                JBOEntryLayout a=JBOEntryLayoutMake(widths[w],inset,inset,th,rtl,hidden);
                assert(isfinite(a.height) && a.width>0 && a.height>=49);
                assert(a.x>=20 && a.x+a.width<=widths[w]);
                assert(a.textX>=0 && a.textX+a.textWidth<=a.width);
                assert(a.textY>=10 && a.textY+a.titleHeight<=a.height-10);
                assert(a.textY*2+a.titleHeight==a.height);
                if (th<=24) assert(a.height==49);
                assert(a.iconX>=0 && a.iconX+29<=a.width);
                assert(a.iconY>=0 && a.iconY+29<=a.height);
                assert(a.chevronX>=0 && a.chevronX+9<=a.width);
                if (hidden) {
                    assert(a.textX==(rtl ? 37.0 : 20.0));
                    JBOEntryLayout shown=JBOEntryLayoutMake(widths[w],inset,inset,th,rtl,0);
                    assert(a.textWidth==shown.textWidth+44);
                    if (!rtl) assert(a.textX+a.textWidth<=a.chevronX-8);
                    else assert(a.chevronX+9+8<=a.textX);
                } else if (!rtl) {
                    assert(a.iconX+29+15<=a.textX);
                    assert(a.textX+a.textWidth<=a.chevronX-8);
                } else {
                    assert(a.chevronX+9+8<=a.textX);
                    assert(a.textX+a.textWidth+15<=a.iconX);
                }
                JBOEntryLayout b=JBOEntryLayoutMake(widths[w],inset,inset,th,rtl,hidden);
                assert(a.height==b.height && a.textWidth==b.textWidth);
                JBOEntryLayout c=JBOEntryLayoutMake(widths[w],inset,inset,th+1,rtl,hidden);
                assert(c.height>=a.height);
                cases++;
            }
        }
    }
    printf("{\"status\":\"PASS\",\"geometry_cases\":%u,\"scope\":\"actual pure C entry layout, not UIKit runtime\"}\n",cases);
    return 0;
}
