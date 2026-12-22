#!/usr/bin/env python3
"""Real Foundation switch-model regression; UIKit is NOT exercised.
Only header import is redirected. Production function bodies stay unchanged.
"""
import argparse,hashlib,json,pathlib,platform,subprocess,tempfile
ROOT=pathlib.Path(__file__).resolve().parents[1]
H=ROOT/'Sources/JBOControls.h'; M=ROOT/'Sources/JBOControls.m'
checks=0
def check(ok,label):
    global checks
    assert ok,label
    checks+=1
parser=argparse.ArgumentParser();parser.add_argument('--source-only',action='store_true');args=parser.parse_args()
h=H.read_text();m=M.read_text();t=(ROOT/'Sources/Tweak.xm').read_text();core=(ROOT/'Sources/JBOCore.m').read_text()
for token in ('Controls.plist','NSApplicationSupportDirectory','NSDataWritingAtomic','NSPropertyListBinaryFormat_v1_0','postNotificationName:JBOControlsDidChangeNotification','default: return NO;'):
    check(token in m,'production model '+token)
check(m.index('writeToFile:_path')<m.index('_masterEnabled = master;'),'disk before memory')
check(m.index('_revision += 1;')<m.index('postNotificationName:'),'revision before notification')
check('State.plist' not in m and 'Applications.plist' not in m,'independent storage')
for token in ('controls.effectivePluginsEnabled &&','controls.effectiveApplicationsEnabled &&','JBOQueueControlsReload','state.controlsRevision','state.card.hidden=YES','self.plugins.hidden ? 0','self.apps.hidden ? 0','self.firstRow','self.lastRow'):
    check(token in t,'root switch guard '+token)
for name in ('heightForHeaderInSection:','viewForHeaderInSection:','heightForFooterInSection:','viewForFooterInSection:'):
    body=t.split(name,1)[1].split('\n}',1)[0]
    check('!JBOHasActiveCategories()' in body,'all-off native delegate '+name)
check('controls:com.jiboteng.prefsorganizer' in core and 'controls.nativeOwner=owner' in core,'control row collected with stable native owner')
check('JBOOrganizerControls' in core and 'JBOSettingsController' in core,'stable self identification')
ui=(ROOT/'Sources/JBOSettingsController.m').read_text()
for token in ('dispatch_async(dispatch_get_main_queue()','toggle.on=[controls enabledForControl:kind]','toggle.enabled=kind==JBOControlMaster || controls.masterEnabled','cell.accessoryView=nil','[toggle setOn:[controls enabledForControl:','2.0.15'):
    check(token in ui,'UI source '+token)
registration=(ROOT/'layout/Library/PreferenceLoader/Preferences/JBOOrganizer.plist').read_text()
check('JBOSettingsController' in registration and 'JBOOrganizerControls' in registration,'permanent control registration')
if args.source_only:
    print(json.dumps({'status':'PASS_SOURCE_ONLY','checks':checks,'scope':'source guardrails, NOT Foundation or UIKit runtime'}));raise SystemExit()
if platform.system()!='Darwin':
    raise SystemExit('macOS Foundation required; use --source-only on Linux')
HARNESS=r'''
#import "JBOControls.h"
#import <Foundation/Foundation.h>
@interface JBOControls (Testing)
- (instancetype)initWithPath:(NSString *)path;
@end
static NSUInteger checks=0;
static void C(BOOL ok,NSString *why) { checks++; if (!ok) @throw [NSException exceptionWithName:@"TestFailure" reason:why userInfo:nil]; }
static JBOControls *Open(NSString *path) { return [[JBOControls alloc] initWithPath:path]; }
static void Save(id obj,NSString *path) { NSData *data=[NSPropertyListSerialization dataWithPropertyList:obj format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL]; C([data writeToFile:path atomically:YES],@"fixture saved"); }
int main(int argc,char **argv) { @autoreleasepool {
    NSString *root=[NSString stringWithUTF8String:argv[1]];
    C([root hasPrefix:@"/"],@"absolute temporary root");
    NSString *path=[root stringByAppendingPathComponent:@"Controls.plist"];
    NSString *state=[root stringByAppendingPathComponent:@"State.plist"],*apps=[root stringByAppendingPathComponent:@"Applications.plist"];
    NSData *sentinel=[@"existing favorites ordering and artwork" dataUsingEncoding:NSUTF8StringEncoding];
    C([sentinel writeToFile:state atomically:YES] && [sentinel writeToFile:apps atomically:YES],@"unrelated state fixtures");
    JBOControls *model=Open(path);
    C(model.masterEnabled && model.pluginsEnabled && model.applicationsEnabled,@"default three on");
    C(model.revision==1,@"initial revision");
    __block NSUInteger notifications=0;
    id observer=[NSNotificationCenter.defaultCenter addObserverForName:JBOControlsDidChangeNotification object:model queue:nil usingBlock:^(NSNotification *note){
        notifications++; NSDictionary *disk=[NSDictionary dictionaryWithContentsOfFile:path];
        C([disk[@"masterEnabled"] boolValue]==model.masterEnabled && [disk[@"pluginsEnabled"] boolValue]==model.pluginsEnabled && [disk[@"applicationsEnabled"] boolValue]==model.applicationsEnabled,@"notification sees committed disk and memory");
    }];
    for (int round=0;round<64;round++) for (int mask=0;mask<8;mask++) {
        BOOL expected[3]={!!(mask&4),!!(mask&2),!!(mask&1)};
        for (int kind=0;kind<3;kind++) {
            BOOL changed=[model enabledForControl:kind]!=expected[kind];
            NSUInteger before=model.revision,notes=notifications;
            C([model setEnabled:expected[kind] forControl:kind],@"valid change saves");
            C(model.revision==before+(changed ? 1:0),@"revision only actual changes");
            C(notifications==notes+(changed ? 1:0),@"one notification per actual change");
        }
        C(model.masterEnabled==expected[0] && model.pluginsEnabled==expected[1] && model.applicationsEnabled==expected[2],@"stored combination");
        C(model.effectivePluginsEnabled==(expected[0]&&expected[1]) && model.effectiveApplicationsEnabled==(expected[0]&&expected[2]),@"all eight effective states");
        JBOControls *reopened=Open(path);
        for (int k=0;k<3;k++) C([reopened enabledForControl:k]==expected[k],@"restart persistence");
        NSUInteger before=model.revision,notes=notifications;
        C(![model setEnabled:NO forControl:-1] && ![model setEnabled:YES forControl:3] && ![model enabledForControl:99],@"invalid enum");
        C(model.revision==before && notifications==notes,@"invalid enum no commit");
    }
    C([model setEnabled:NO forControl:JBOControlPlugins] && [model setEnabled:YES forControl:JBOControlApplications],@"mixed subordinate choices");
    for (NSNumber *master in @[@NO,@YES,@NO,@YES]) {
        C([model setEnabled:master.boolValue forControl:JBOControlMaster],@"master toggle");
        C(!model.pluginsEnabled && model.applicationsEnabled,@"master preserves subordinate settings");
    }
    C([[NSData dataWithContentsOfFile:state] isEqual:sentinel] && [[NSData dataWithContentsOfFile:apps] isEqual:sentinel],@"favorites/order/artwork files untouched");
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    for (id invalid in @[@"0",@"false",@[],@{},@2,@(-1),@0.5]) {
        Save(@{@"masterEnabled":invalid,@"pluginsEnabled":invalid,@"applicationsEnabled":invalid},path);
        JBOControls *bad=Open(path); C(bad.masterEnabled && bad.pluginsEnabled && bad.applicationsEnabled,@"invalid values default on");
    }
    Save(@{},path); C(Open(path).masterEnabled,@"missing key");
    Save(@[],path); C(Open(path).applicationsEnabled,@"non-dictionary");
    [@"invalid binary plist" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    C(Open(path).pluginsEnabled,@"corrupt plist");
    NSString *block=[root stringByAppendingPathComponent:@"parent-is-file"];
    C([sentinel writeToFile:block atomically:YES],@"unwritable fixture");
    for (NSString *badPath in @[[block stringByAppendingPathComponent:@"Controls.plist"],root]) {
        JBOControls *failing=Open(badPath); __block NSUInteger badNotes=0;
        id obs=[NSNotificationCenter.defaultCenter addObserverForName:JBOControlsDidChangeNotification object:failing queue:nil usingBlock:^(NSNotification *n){ badNotes++; }];
        C(![failing setEnabled:NO forControl:JBOControlMaster],@"write or directory failure reported");
        C(failing.masterEnabled && failing.pluginsEnabled && failing.applicationsEnabled && failing.revision==1 && badNotes==0,@"failed save unchanged and silent");
        [NSNotificationCenter.defaultCenter removeObserver:obs];
    }
    printf("{\"status\":\"PASS\",\"checks\":%lu,\"cycles\":64,\"scope\":\"real production JBOControls + Foundation filesystem, NOT UIKit\"}\n",(unsigned long)checks);
} return 0; }
'''
with tempfile.TemporaryDirectory(prefix='jbo-controls-') as tmp:
    tmp=pathlib.Path(tmp); (tmp/'JBOControls.h').write_text(h); (tmp/'JBOControls.m').write_text(m); (tmp/'main.m').write_text(HARNESS)
    sdk=subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip()
    exe=tmp/'tests'
    subprocess.run(['xcrun','clang','-isysroot',sdk,'-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-Wno-unused-parameter','-framework','Foundation',str(tmp/'JBOControls.m'),str(tmp/'main.m'),'-o',str(exe)],check=True)
    fixture=tmp/'fixtures';fixture.mkdir()
    result=json.loads(subprocess.check_output([str(exe),str(fixture)],text=True))
    result['source_guardrails']=checks;result['production_sha256']=hashlib.sha256(m.encode()).hexdigest();print(json.dumps(result,indent=2))
