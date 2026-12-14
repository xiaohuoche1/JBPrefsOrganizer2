#include "JBOPlacement.h"
#include <assert.h>
#include <stdio.h>

/* '#' starts a native group. No UIKit class or device account is needed. */
static int position(const char **tokens) {
    JBOPlacement p=JBOPlacementStart();
    int network=0;
    for (;*tokens;tokens++) {
        const int group=(**tokens=='#');
        JBORole role=JBORoleForToken(*tokens+group);
        if (JBOPlacementStep(&p,group,role)) { network=role==JBONetwork; break; }
    }
    return JBOPlacementSection(p,network);
}
#define CHECK(idx, ...) do { const char *test[]={__VA_ARGS__,0}; assert(position(test)==(idx)); ++cases; } while(0)
int main(void) {
    // The joined variant continues beyond account and alerts, even for network-first.
    for (int prefix=0;prefix<6;++prefix) {
        JBOPlacement scan=JBOPlacementStart();
        for (int j=0;j<prefix;++j) {
            JBOPlacementStep(&scan,1,JBOUnknown);
            JBOPlacementStep(&scan,0,j==0 ? JBOAccount : JBOUnknown);
        }
        JBOPlacementStep(&scan,1,JBOUnknown);
        assert(JBOPlacementStep(&scan,0,JBORoleForToken("AIRPLANE_MODE")) && scan.group==prefix);
    }
    int cases=0;
    CHECK(0,"#","APPLE_ACCOUNT","#","AIRPLANE_MODE");
    CHECK(1,"#","pre","#","PSUIAppleAccountCell","#","alert","#","WIFI");
    CHECK(1,"#","pre","#APPLE_ID","unknown","#","WLAN");
    CHECK(1,"#","pre","#","AppleIDSettings","#","FollowUp","#","Wi-Fi");
    CHECK(2,"#","pre","#","#","unknown","#","AirplaneMode");
    CHECK(1,"#","pre","#","PSUIAppleIDSettingsCell","#","other");
    CHECK(1,"#","AppleIDFollowUp","#","AppleAccountSettings","#","Airplane");
    CHECK(0,"#","top","#","#","WIFI");
    CHECK(1,"#","#","top","#","other");
    CHECK(0,"unknown","#","other");
    CHECK(1,"#APPLE_ACCOUNT","#","unknown"); /* skip an empty placeholder */
    CHECK(-1,"#APPLE_ACCOUNT","#","Wi-Fi");
    CHECK(-1,"#","AIRPLANE_MODE","WIFI");
    CHECK(-1,"#","#","Wi-Fi");
    CHECK(-1,"#AirplaneModeGroup","Wi-Fi");
    CHECK(0,"#","unknown","#","Bluetooth");
    CHECK(0,"#","未知","#","Wi-Fi");
    CHECK(0,"AppleAccount","#","other");
    CHECK(1,"#","pre","#","com.apple.AppleAccount","#","post");
    assert(JBORoleForToken(NULL)==JBOUnknown && JBORoleForToken("")==JBOUnknown);
    assert(JBORoleForToken("APPLE_ACCOUNT_SUGGESTIONS")==JBOUnknown);
    printf("{\"status\":\"PASS\",\"placement_cases\":%d}\n",cases);
}
