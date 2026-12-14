#!/usr/bin/env python3
"""Execute the actual portable C ordering used by JBOStore, plus source guardrails.
Not an iOS runtime test. No device or private framework is loaded by this test.
"""
import ctypes, json, os, pathlib, plistlib, random, re, subprocess, tempfile
ROOT=pathlib.Path(__file__).resolve().parents[1]
checks=0

def check(ok, label):
    global checks
    if not ok: raise AssertionError(label)
    checks+=1

with tempfile.TemporaryDirectory() as td:
    suffix='.dylib' if os.uname().sysname=='Darwin' else '.so'
    libpath=pathlib.Path(td)/('order'+suffix)
    subprocess.run([os.environ.get('CC','cc'),'-std=c11','-Wall','-Wextra','-Werror','-shared','-fPIC','-O2',str(ROOT/'Sources/JBOOrder.c'),'-o',str(libpath)],check=True)
    lib=ctypes.CDLL(str(libpath)); fn=lib.JBOOrderIndices
    arr=ctypes.POINTER(ctypes.c_char_p)
    fn.argtypes=[arr,ctypes.c_size_t,arr,ctypes.c_size_t,ctypes.c_int,ctypes.POINTER(ctypes.c_size_t)]
    fn.restype=ctypes.c_size_t
    def run(keys,pref,only):
        a=(ctypes.c_char_p*len(keys))(*[s.encode() for s in keys]); b=(ctypes.c_char_p*len(pref))(*[s.encode() for s in pref]); out=(ctypes.c_size_t*max(1,len(keys)))()
        n=fn(a,len(keys),b,len(pref),only,out)
        check(n<=len(keys),'capacity')
        result=[keys[out[i]] for i in range(n)]
        expected=list(dict.fromkeys(x for x in pref if x in keys))
        if not only: expected.extend(x for x in keys if x not in expected)
        check(result==expected,'actual C ordering matches expected')
        check(len(result)==len(set(result)),'no duplicate rows')
    for keys,pref in [([],[]),(['a'],[]),(['a'],['a','a','ghost']),(['a','b','c'],['c','a']),(['插件甲','同名:1','同名:2'],['同名:2','不存在','同名:1'])]:
        for only in (0,1): run(keys,pref,only)
    rng=random.Random(20261212)
    for _ in range(1000):
        keys=[f'id-{i}' for i in range(rng.randrange(60))];rng.shuffle(keys)
        pref=[f'id-{rng.randrange(90)}' for i in range(rng.randrange(100))]
        for only in (0,1):run(keys,pref,only)

filter_=plistlib.loads((ROOT/'JBOOrganizer.plist').read_bytes())
check(filter_=={'Filter':{'Bundles':['com.apple.Preferences']}},'settings-only injection')
tweak=(ROOT/'Sources/Tweak.xm').read_text()
getter=tweak.split('- (NSMutableArray *)specifiers {',1)[1].split('\n}',1)[0]
def root_mutations(text):
    # Check the COMPLETE body, not just the prefix before its explanatory comment.
    code=re.sub(r'/\*.*?\*/|//[^\n]*','',text,flags=re.S)
    return [word for word in ('insert','remove','reload','setSpecifiers:','organizeSpecifiers:') if word in code]
check(not root_mutations(getter),'no mutations anywhere in the root getter')
for word in ('insert','remove','reload','setSpecifiers:','organizeSpecifiers:'):
    check(word in root_mutations(getter.replace('return specs;',f'[specs {word}]; return specs;')),
          'negative control: detects root mutation after comments '+word)
check(tweak.count('section!=state.section')==4 and 'JBORecordPlacement(self,specs)' in getter and 'JBOPlacementStep(' in tweak,
      'all four delegates use a precomputed section')
check('if (state.section>=0)' in tweak and 'wrap.nativeFooter=top;' in tweak and 'table.tableHeaderView=wrap;' in tweak,
      'when network comes first, retain any native profile header before the entry')
check('subtitle' not in tweak.lower() and 'subtitle' not in (ROOT/'Sources/JBOLayout.h').read_text().lower() and '收藏、排序，让设置井然有序' not in tweak,
      'no subtitle, invisible label or subtitle spacing')
network_header=tweak.split('- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:',1)[1].split('- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:',1)[0]
check(network_header.count('!state.joined || !state.snapshot')==2 and network_header.count('(&%orig) ? %orig')==2,'cached network group only, guard optional originals')
for needle in ('UITableViewCellAccessoryDisclosureIndicator', 'self.accessoryRow.frame=self.button.bounds', 'self.joinFill.userInteractionEnabled=NO','self.joined ? 0 : 20','UIColor.separatorColor','network ? p.group','if (network) break;'):
    check(needle in tweak,'joined row '+needle)
check('chevron.forward' not in tweak, 'no shrunken symbol')
footer=tweak.split('- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:',1)[1].split('- (void)viewWillAppear:',1)[0]
for word in ('numberOfRowsInSection:', 'numberOfSections', 'rectForSection:', 'reloadData','tableHeaderView', 'specifiers','indexPathFor', 'JBORecordPlacement', 'layoutIfNeeded'):
    check(word not in footer and word not in network_header, 'footer does not reenter layout or query live rows: '+word)
check(footer.count('(&%orig) ? %orig')==2,'both optional delegate methods guard absent originals')
for forbidden in ('numberOfRowsInSection:', 'numberOfSections', 'estimatedHeightForHeaderInSection:', 'estimatedHeightForFooterInSection:', 'JBOConcealsRootSection', 'rectForSection:', 'rectForRowAtIndexPath:', 'layoutIfNeeded'):
    check(forbidden not in tweak,f'no root layout re-entry trigger {forbidden}')
core=(ROOT/'Sources/JBOCore.m').read_text()
check('NSDataWritingAtomic' in core,'atomic state save')
check('JBOOrderIndices(' in core,'tested C core is actually called')
check('captureNativeSpecifiers:' in core and 'return specifiers;' in core,'catalog records original native objects without rebuilding')
check('factory specifiersFromEntry:' not in core,'catalog never invokes side-effectful native factory')
check('if (rel && (!bundle.length || JBOIsPreferenceBundlePath(bundlePath)))' in core,'capture inline plist-only registration with no bundle')
check('if (rel && bundle.length &&' not in core,'native identity capture does not exclude plist-only plugins')
ui=(ROOT/'Sources/JBOListController.m').read_text()
header=(ROOT/'Sources/JBOListController.h').read_text()
check('@interface JBOListController : PSViewController' in header,'organizer has no PSListController destructor path')
for forbidden in ('_specifiers','jboVisibleSpecifiers','JBOCloneLinkSpecifier','refreshForController:', 'super tableView:'):
    check(forbidden not in ui,f'plain UIKit rendering excludes {forbidden}')
check('UITableViewDataSource' in ui and 'UITableViewDelegate' in ui,'plain UIKit data source')
check('[owner indexPathForSpecifier:item.specifier]' in ui,'select original registered row')
check('[owner tableView:nativeTable didSelectRowAtIndexPath:nativePath]' in ui,'route selection to real native owner exactly once')
check('cell.hidden=concealed' in tweak and 'cell.accessibilityElementsHidden=concealed' in tweak,'conceal captured root display only')
check('return native;' in tweak,'PreferenceLoader factory output is never emptied')
check('pl_alternatePlistName' not in core,'remove invalid alternate-plist metadata key')
check('@"com.jiboteng.prefsorganizer.v2"' in core and '@"State.plist"' in core,'preserve v2 persisted state location')
check('objc_setAssociatedObject' in core and 'JBOOriginIdentityKey' in core,'stable identity stored without changing specifier properties')
for source in (ROOT/'Sources').glob('*'):
    if source.suffix not in ('.m','.xm','.c','.h'):continue
    text=source.read_text()
    for forbidden in ('NSURLSession','NSURLConnection','system(','posix_spawn','dlopen(','TCC.db'):
        check(forbidden not in text,f'no networking/exec/manual plugin loading: {source.name} {forbidden}')
with tempfile.TemporaryDirectory() as td:
    executable=pathlib.Path(td)/'test-layout'
    subprocess.run([os.environ.get('CC','cc'),'-std=c11','-Wall','-Wextra','-Werror',
        '-I'+str(ROOT/'Sources'),str(ROOT/'tests/test_layout.c'),'-lm','-o',str(executable)],check=True)
    layout=json.loads(subprocess.check_output([str(executable)],text=True))
    check(layout['status']=='PASS' and layout['geometry_cases']==936,'actual layout across widths, font sizes, safe areas and RTL')
    placement_exe=pathlib.Path(td)/'test-placement'
    subprocess.run([os.environ.get('CC','cc'),'-std=c11','-Wall','-Wextra','-Werror',
        '-I'+str(ROOT/'Sources'),str(ROOT/'tests/test_placement.c'),'-o',str(placement_exe)],check=True)
    placement=json.loads(subprocess.check_output([str(placement_exe)],text=True))
    check(placement['status']=='PASS' and placement['placement_cases']==19,'account and network section placement cases')
for needle in ('JBOEntryLayoutMake','desiredHeightForWidth:table.bounds.size.width',
               'self.titleLabel.numberOfLines=0','self.titleLabel.adjustsFontForContentSizeCategory=YES',
               'UIControlEventTouchCancel','UIAccessibilityTraitButton'):
    check(needle in tweak,'entry appearance/accessibility guard '+needle)
for needle in ('jboLayingOutHeader','UIColor.systemGroupedBackgroundColor',
               'content.imageProperties.reservedLayoutSize','%lu 个插件 · %lu 个常用'):
    check(needle in ui,'list appearance guard '+needle)
# Entrance appearance is independent and all form changes are staged until Save.
entry=(ROOT/'Sources/JBOEntryEditor.m').read_text()
check('Sources/JBOEntryEditor.m' in (ROOT/'Makefile').read_text(),'entry editor is built')
for needle in ('entryDisplayName','entryIconHidden','saveEntryName:','resetEntryAppearance'):
    check(needle in core,'entry store API '+needle)
check('@"entryAppearance"' in core and 'JBOValidEntryIconData' in core,'independent bounded entry state')
check('w<=256 && h<=256' in core and 'data.length>524288' in core,'validate encoded icon dimensions and bytes')
check('self.button.accessibilityLabel=name' in tweak,'custom entrance accessible name')
check('self.iconView.hidden=store.entryIconHidden' in tweak,'entrance icon visibility uses persisted flag')
check('[card refreshAppearance]' in tweak and 'JBOInstallEntryFooter((PSListController *)self,YES)' in tweak,'returning to Settings refreshes appearance')
check('入口名称与图标…' in ui and '[weakSelf jboPresentEntryEditor]' in ui,'menu opens entry editor')
check('self.title = store.entryDisplayName' in ui,'management title follows renamed entrance')
check(entry.count('saveEntryName:')==1,'editor has only one atomic store save call')
for forbidden in ('resetEntryAppearance]', 'resetAll]', 'setCustomName:', 'setIconData:'):
    check(forbidden not in entry,'entry reset/cancel never mutates store early '+forbidden)
for needle in ('JBOEntryPNGByteLimit', 'JBOEntryCopyBoundedImageFile', 'generation != host.jboImportGeneration',
               'self.jboImportProgress cancel', 'host.jboHiddenSwitch.on = NO',
               'Cancel never changes name', 'self.jboHiddenSwitch.isOn', '暂存恢复'):
    check(needle in entry,'photo/cancel staging guard '+needle)
check('self.jboCancelButton.enabled = !self.jboPicking && !self.jboSaving && !self.jboDismissing' in entry,'cloud import leaves Cancel usable')
check('self.jboBusy = NO; [self jboInvalidateImport]' in entry,'cancel cloud import invalidates asynchronous completion')
check('CGImageSourceGetStatusAtIndex(src,0)==kCGImageStatusComplete' in core,'reject metadata-only corrupt encoded pixels')
for needle in ('self.apps.frame=CGRectMake(0,y+first', 'self.divider.hidden=self.applications && !self.joined', 'controller.applications=YES', 'applicationCatalog] isConcealedSpecifier:spec', 'self.plugins desiredHeightForWidth:width]+[self.apps desiredHeightForWidth:width]'):
    check(needle in tweak,'two joined rows '+needle)
for needle in ('initWithStore:host.jboStore', 'initWithItem:item store:host.jboStore', 'JBOStoreDidChangeNotification object:self.jboStore', 'JBOCatalogDidChangeNotification object:self.jboCatalog'):
    check(needle in ui,'editor and notification isolation '+needle)
for needle in ('JBOApplicationID(s)', 'app.applicationType isEqual:@"User"', 'app.applicationIdentifier isEqual:key', 'Applications.plist', 'applicationCatalog] publishItems:apps'):
    check(needle in core,'application guards '+needle)
control=(ROOT/'control').read_text()
check('Version: 2.0.5\n' in control,'stable version newer than all test builds')
check('firmware (>= 15.0)' in control and 'firmware (<< 17.3.2)' in control,'package firmware bounds')
print(json.dumps({'status':'PASS','checks':checks,'ordering_fuzz_cases':2000,'geometry_cases':layout['geometry_cases'],'placement_cases':placement['placement_cases'],'scope':'native portable C + source guardrails, NOT iOS runtime'},ensure_ascii=False,indent=2))
