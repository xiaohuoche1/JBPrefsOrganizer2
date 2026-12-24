#!/usr/bin/env python3
"""Run extracted production JBOCatalog on macOS Foundation, with platform stubs.
UIKit/layout/real LaunchServices are NOT exercised. --source-only for Linux.
"""
import argparse,hashlib,json,pathlib,platform,re,subprocess,tempfile
R=pathlib.Path(__file__).resolve().parents[1]; S=R/'Sources'
p=argparse.ArgumentParser();p.add_argument('--source-only',action='store_true');a=p.parse_args()
core=(S/'JBOCore.m').read_text();t=(S/'Tweak.xm').read_text();ui=(S/'JBOCatalogUI.h').read_text()
checks=0
def C(ok,label):
 global checks
 assert ok,label
 checks+=1
for token in ('revalidateRootSpecifiers:', 'observedSpecifiers', 'path.length==2 && [owner specifierAtIndexPath:path]==observed', '[late sortUsingComparator:', 'if (changed) self.revision++', 'controls:com.jiboteng.prefsorganizer'):
 C(token in core,'catalog '+token)
for token in ('JBOCatalogReloadNeeded','t.hasUncommittedUpdates || t.isTracking || t.isDragging || t.isDecelerating','JBOQueueControlsReload(host,t,state); return;', '[t reloadData]', '[JBOGetCatalogMonitor((PSListController *)self) start]'):
 C(token in t,'root '+token)
for token in ('UIApplicationDidBecomeActiveNotification','[catalog refreshRootSpecifiersData:specifiers owner:root]', 'generation!=monitor.generation','!JBOCatalogRootVisible', 'table.hasUncommittedUpdates'):
 C(token in ui,'monitor '+token)
for token in ('reloadData','beginUpdates','revalidateRootSpecifiers:'):
 body=t.split('- (PSSpecifier *)specifierAtIndexPath:',1)[1].split('\n}',1)[0]
 C(token not in body,'observation delegate has no '+token)
if a.source_only:
 print(json.dumps({'status':'PASS_SOURCE_ONLY','checks':checks,'scope':'source guardrails only; Foundation/UIKit NOT run'}));raise SystemExit()
if platform.system()!='Darwin': raise SystemExit('macOS Foundation required; use --source-only on Linux')
start=core.index('@implementation JBOCatalog\n');end=core.index('\n@end',start)+5
production=core[start:end]
app=core[core.index('@protocol JBOInstalledApp'):core.index('@interface JBOCatalog ()')]
control=re.search(r'BOOL JBOIsControlsSpecifier\(.*?\n}',core,re.S).group()
fixture=(R/'tests/catalog_fixture.m').read_text()
harness=fixture.replace('/* PRODUCTION_APP */',app).replace('/* PRODUCTION_CONTROLS */',control).replace('/* PRODUCTION_CATALOG */',production)
# macOS Foundation loads a real LSApplicationProxy. Namespace the fixture AND
# the production class-name lookup together; no algorithm/body is changed.
harness=harness.replace('LSApplicationProxy','JBOFixtureApplicationProxy')
C('/* PRODUCTION_' not in harness,'all production slots filled')
with tempfile.TemporaryDirectory(prefix='jbo-catalog-') as td:
 f=pathlib.Path(td)/'catalog.m';f.write_text(harness);binary=pathlib.Path(td)/'catalog'
 subprocess.run(['xcrun','clang','-fobjc-arc','-fblocks','-Werror','-Wno-unused-function','-Wno-unused-variable','-framework','Foundation',str(f),'-o',str(binary)],check=True)
 result=json.loads(subprocess.check_output([str(binary)],text=True))
 result.update(source_checks=checks,production_sha256=hashlib.sha256(production.encode()).hexdigest(),scope='real extracted production JBOCatalog + JBOApplicationID + self identity on macOS Foundation; UIKit/real LS NOT run')
 print(json.dumps(result,indent=2))
