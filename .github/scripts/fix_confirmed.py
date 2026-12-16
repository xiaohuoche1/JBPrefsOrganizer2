"""One-shot source migration from the reviewed 2.0.5 AirPods snapshot.
Run from Organizer/. Keeps revision-confirmed targets separate from mounted state.
"""
from pathlib import Path
import hashlib
planned = {}
def edit(name, pairs):
    p = Path(name)
    s = p.read_text()
    for old, new in pairs:
        assert s.count(old) == 1, (name, old)
        s = s.replace(old, new, 1)
    planned[p] = s
edit('Sources/Tweak.xm', [
    ('@property(nonatomic) BOOL confirmed;', '@property(nonatomic) NSInteger confirmedSection;'),
    ('state=[JBOPlacementState new];', 'state=[JBOPlacementState new]; state.confirmedSection=-1;'),
    ('state.retries=0; state.confirmed=NO;', 'state.retries=0; state.confirmedSection=-1;'),
])
edit('Sources/JBOAnchor.h', [
    ('''static inline long JBOStableSection(long cached,long mapped,int mappedRank,long visible,int visibleRank,int confirmed) {
    if (confirmed && visible<0) return cached;
    return JBOLiveSection(cached,mapped,mappedRank,visible,visibleRank);
}''', '''static inline long JBOConfirmSection(long confirmed,long visible,int visibleRank,int mappedRank) {
    if (visible>=0 && visibleRank>0 && visibleRank>=mappedRank) return visible;
    return confirmed;
}
static inline long JBOStableSection(long cached,long mapped,int mappedRank,long visible,int visibleRank,long confirmedSection) {
    if (confirmedSection>=0 && (visible<0 || visibleRank<mappedRank)) return confirmedSection;
    return JBOLiveSection(cached,mapped,mappedRank,visible,visibleRank);
}'''),
])
edit('Sources/JBOAnchorUI.h', [
    ('''    if (visibleRank<mappedRank && visible!=mapped) visible=-1;
    NSInteger target=JBOStableSection(state.section,mapped,mappedRank,visible,visibleRank,state.confirmed);
    if (visible>=0 && visibleRank>=mappedRank) state.confirmed=YES;''', '''    if (visibleRank<mappedRank) visible=-1;
    // Remember the verified destination, not a flag protecting the old mount.
    // Dragging may defer the commit below; the target survives going offscreen.
    state.confirmedSection=JBOConfirmSection(state.confirmedSection,visible,visibleRank,mappedRank);
    NSInteger target=JBOStableSection(state.section,mapped,mappedRank,visible,visibleRank,state.confirmedSection);'''),
])
extra = '''    // Discover a new target while dragging, defer its mount, then lose the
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
'''
edit('tests/test_anchor.c', [
    ('JBOStableSection(1,0,JBOFlight,-1,0,0)==0', 'JBOStableSection(1,0,JBOFlight,-1,0,-1)==0'),
    ('JBOStableSection(1,0,JBOFlight,0,JBOWeakLink,1)==0', 'JBOStableSection(1,0,JBOFlight,0,JBOWeakLink,1)==1'),
    ('    long section=0;', extra+'    long section=0;'),
])
for p,s in planned.items():
    p.write_text(s)
    print(str(p), hashlib.sha256(p.read_bytes()).hexdigest())
assert '@property(nonatomic) BOOL confirmed;' not in planned[Path('Sources/Tweak.xm')]
assert 'state.confirmed=' not in planned[Path('Sources/JBOAnchorUI.h')]
print('PASS: independent confirmed section and deferred-commit regression applied')
