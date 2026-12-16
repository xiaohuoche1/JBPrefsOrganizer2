#include "JBOAnchor.h"
#include <stdio.h>
#include <assert.h>

/* Header position is the network group itself, not the preceding account.
 * Exercise the same rank/tie rules as the UI including empty sections. */
static long pick(const char *const *items) {
    JBOPlacement p=JBOPlacementStart(); int score=0; long winner=-1;
    for (;*items;items++) {
        int group=**items=='#'; const char *key=*items+group;
        JBOPlacementStep(&p,group,JBORoleForToken(key));
        int rank=JBOAnchorRank(key);
        if (group && rank>JBOFlightGroup) rank=JBOFlightGroup;
        if (rank>score) { score=rank; winner=p.group; }
        if (score==JBOFlight) break;
    }
    return winner;
}
#define CHECK(x) do { assert(x); ++n; } while (0)
#define GROUP(idx,...) do { const char *a[]={__VA_ARGS__,NULL}; CHECK(pick(a)==(idx)); } while(0)
int main(void) {
    int n=0;
    GROUP(0,"#","AIRPLANE_MODE","WIFI","Bluetooth");
    GROUP(1,"#","Pods","#","AIRPLANE_MODE","WIFI","Bluetooth");
    GROUP(2,"#","AppleAccount","#","Pods","#","AirplaneMode");
    GROUP(3,"#","AppleAccount","#","Bluetooth","#","FollowUp","#","Airplane");
    GROUP(2,"#","Bluetooth","#","Wi-Fi","#","PSUIAirplaneModeController");
    GROUP(2,"#","Bluetooth","#","Pods","#","WLAN");
    GROUP(2,"#","AppleAccount","#","WIFI","#AirplaneModeGroup","other");
    GROUP(3,"#","#","#","Bluetooth","#","AIRPLANE_MODE");
    GROUP(-1,"#","AirPods Pro","#","Unknown","#","BluetoothAccessory");
    CHECK(JBOAnchorRank("bluetooth")==JBOWeakLink);
    CHECK(JBOAnchorRank("AIRPLANE_MODE")==JBOFlight);
    CHECK(JBOAnchorRank("AirPods")==0 && JBOAnchorRank(NULL)==0);
    CHECK(JBOLiveSection(0,0,JBOFlight,1,JBOFlight)==1);
    CHECK(JBOLiveSection(1,2,JBOFlight,0,JBOWeakLink)==2);
    CHECK(JBOLiveSection(1,-1,0,-1,0)==1);
    CHECK(JBOLiveSection(2,1,JBOWireless,0,JBOFlight)==0);
    CHECK(JBOLiveSection(1,-1,0,0,JBOFlight)==0);
    CHECK(!JBOIsFlush(1,1,547.0/3.0,3));
    CHECK(!JBOIsFlush(1,1,-98,3));
    CHECK(!JBOIsFlush(0,1,0,3));
    CHECK(!JBOIsFlush(1,0,0,3));
    CHECK(!JBOIsFlush(1,1,NAN,3));
    CHECK(JBOIsFlush(1,1,1.0/3,3));
    CHECK(JBOIsFlush(1,1,-0.5,2));
    CHECK(!JBOIsFlush(1,1,0.5,3));
    CHECK(!JBORepairNeeded(0,0,1,0));
    CHECK(!JBORepairNeeded(0,1,1,1));
    CHECK(JBORepairNeeded(0,1,1,0));
    CHECK(!JBORepairNeeded(0,1,0,0));
    CHECK(JBORepairNeeded(1,1,1,1));
    CHECK(JBOStableSection(1,0,JBOFlight,-1,0,1)==1);
    CHECK(JBOStableSection(1,0,JBOFlight,-1,0,-1)==0);
    CHECK(JBOStableSection(1,0,JBOFlight,0,JBOFlight,1)==0);
    CHECK(JBOStableSection(1,0,JBOFlight,0,JBOWeakLink,1)==1);
    for (int i=0;i<100;i++) {
        CHECK(JBOStableSection(1,0,JBOFlight,-1,0,1)==1);
        CHECK(!JBORepairNeeded(0,0,1,0));
    }
    // Discover a new target while dragging, defer its mount, then lose the
    // strong anchor. Weak rows and stale native paths must not erase the target.
    for (long destination=0;destination<8;destination++) {
        long mounted=(destination+1)%8, verified=-1;
        verified=JBOConfirmSection(verified,destination,JBOFlight,JBOFlight);
        long pending=JBOStableSection(mounted,mounted,JBOFlight,destination,JBOFlight,verified);
        CHECK(verified==destination && pending==destination && mounted!=destination);
        for (int rank=0;rank<JBOFlight;rank++) {
            long visible=rank ? mounted : -1;
            verified=JBOConfirmSection(verified,visible,rank,JBOFlight);
            for (long stale=0;stale<8;stale++) {
                pending=JBOStableSection(mounted,stale,JBOFlight,visible,rank,verified);
                CHECK(verified==destination && pending==destination);
            }
        }
        // Idle pass commits the remembered destination, even if it is offscreen.
        mounted=pending;
        CHECK(mounted==destination);
        long next=(destination+1)%8;
        verified=JBOConfirmSection(verified,next,JBOFlight,JBOFlight);
        CHECK(JBOStableSection(mounted,destination,JBOFlight,next,JBOFlight,verified)==next);
        // A new specifier revision explicitly invalidates the old confirmation.
        verified=-1;
        CHECK(JBOStableSection(mounted,next,JBOFlight,-1,0,verified)==next);
        CHECK(JBOConfirmSection(-1,-1,0,JBOFlight)==-1);
        CHECK(JBOConfirmSection(-1,next,JBOWeakLink,JBOFlight)==-1);
    }
    long section=0;
    for (int k=0;k<100;k++) {
        long target=(k+1)%2;
        long next=JBOLiveSection(section,section,JBOFlight,target,JBOFlight);
        CHECK(next==target && JBORepairNeeded(next!=section,1,1,0));
        section=next;
        for (int i=0;i<10;i++) {
            CHECK(!JBORepairNeeded(0,1,1,1));
            CHECK(!JBORepairNeeded(0,1,0,0));
        }
    }
    printf("{\"status\":\"PASS\",\"anchor_checks\":%d,\"cycles\":50,\"scope\":\"portable C, not UIKit\"}\n",n);
    return 0;
}
