#!/usr/bin/env python3
"""Static DEB/Mach-O verification. Run on the macOS Actions runner after Theos.
Rejects wrong scheme paths, injected processes, fake/absent arm64e, debug versions,
missing resources and invalid Apple codesign verification. Not a device test.
"""
import hashlib,json,pathlib,plistlib,re,struct,subprocess,sys,tempfile
pkg=pathlib.Path(sys.argv[1]).resolve();scheme=sys.argv[2]
expected_arch={'rootless':'iphoneos-arm64','roothide':'iphoneos-arm64e'}[scheme]
checks=[]
def test(ok,label):
    if not ok: raise AssertionError(label)
    checks.append(label)
def run(*args):return subprocess.check_output(args,text=True).strip()
info={k:run('dpkg-deb','-f',str(pkg),k) for k in ('Package','Version','Architecture','Depends','Conflicts')}
test(info['Architecture']==expected_arch,'scheme package architecture')
test(info['Package']=='com.jiboteng.prefsorganizer','upgrade package id')
test(info['Version']=='2.0.18','exact stable finalpackage version')
test('firmware (<< 17.3.2)' in info['Depends'],'upper OS bound')
test('firmware (>= 15.0)' in info['Depends'],'lower OS bound')
test('mobilesubstrate | ellekit' in info['Depends'] and 'preferenceloader' in info['Depends'],'injection and PreferenceLoader dependencies')
test('net.angelxwind.preferenceorganizer2' in info['Conflicts'],'conflicting organizer excluded')
for old in ('2.0.0-test1','2.0.0-test2','2.0.0-test3','2.0.1','2.0.2','2.0.3','2.0.4','2.0.5'):
    subprocess.run(['dpkg','--compare-versions',info['Version'],'gt',old],check=True)
    test(True,'normal Debian upgrade from '+old)
slices=[]
with tempfile.TemporaryDirectory() as td:
    subprocess.run(['dpkg-deb','-x',str(pkg),td],check=True)
    base=pathlib.Path(td)/('var/jb' if scheme=='rootless' else '')
    lib=base/'Library/MobileSubstrate/DynamicLibraries/JBOOrganizer.dylib'
    test(lib.is_file(),'scheme tweak path')
    filter_=plistlib.loads(lib.with_suffix('.plist').read_bytes())
    test(filter_=={'Filter':{'Bundles':['com.apple.Preferences']}},'only Settings injection')
    for size,expected in (('icon.png',29),('icon@2x.png',58),('icon@3x.png',87)):
        image=base/'Library/Application Support/JBOOrganizer'/size
        test(image.is_file(),'resource '+size)
        png=image.read_bytes()
        test(png[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack_from('>II',png,16)==(expected,expected),'PNG dimensions '+size)
    control_entry=base/'Library/PreferenceLoader/Preferences/JBOOrganizer.plist'
    test(control_entry.is_file(),'permanent control entry registered')
    entry=plistlib.loads(control_entry.read_bytes())['entry']
    test(entry.get('detail')=='JBOSettingsController' and entry.get('id')=='JBOOrganizerControls' and not entry.get('bundle'),'inline native control entry always available')
    test('https://' in run('dpkg-deb','-f',str(pkg),'Icon'),'remote package icon')
    for name,side in [('Apps.png',29),('Apps@2x.png',58),('Apps@3x.png',87),('Plugins.png',29),('Plugins@2x.png',58),('Plugins@3x.png',87),('PackageIcon.png',256),('PackageIcon@2x.png',116),('PackageIcon@3x.png',174)]:
        image=base/'Library/Application Support/JBOOrganizer'/name
        test(image.is_file(),'new asset '+name)
        test(struct.unpack_from('>II',image.read_bytes(),16)==(side,side),'new asset dimensions '+name)
    test(not list(pathlib.Path(td).rglob('*.entitlements')),'no entitlements file in payload')
    data=lib.read_bytes()
    test(data[:4]==b'\xca\xfe\xba\xbe','universal FAT Mach-O')
    n=struct.unpack_from('>I',data,4)[0]
    test(n==2,'exactly two genuine build slices')
    for i in range(n):
        cpu,sub,offset,size,align=struct.unpack_from('>IIIII',data,8+i*20)
        thin=data[offset:offset+size]
        header=struct.unpack_from('<8I',thin)
        test(header[0]==0xfeedfacf,'64-bit Mach-O magic')
        test(cpu==header[1] and sub==header[2],'FAT and thin cpu subtype agree')
        test(cpu==0x100000c,'ARM64 CPU type')
        # UITableViewDelegate protocol metadata legitimately retains header/footer
        # selector names even when no hook exists. The forbidden direct row-count
        # query is distinct from tableView:numberOfRowsInSection: data sources.
        selector=b'numberOfRowsInSection:'
        test(not re.search(rb'(?:^|\x00)'+re.escape(selector)+rb'\x00',thin), 'no direct root row-count layout query')
        commands=[];deps=[];rpaths=[];minos=None;pos=32
        for _ in range(header[4]):
            cmd,cmdsize=struct.unpack_from('<II',thin,pos);test(cmdsize>=8,'valid load command size')
            commands.append(cmd)
            if cmd==0x32:
                platform,minos,sdk,ntools=struct.unpack_from('<IIII',thin,pos+8)
                test(platform==2,'native iOS, not simulator')
            if cmd==0x8000001c:
                noff=struct.unpack_from('<I',thin,pos+8)[0]
                path=thin[pos+noff:pos+cmdsize].split(b'\0')[0].decode()
                rpaths.append(path)
                test(not any(x in path for x in ('/Users/','/tmp/','/home/')),'no runner absolute rpath')
            if cmd in (0xc,0x18|0x80000000,0x1f|0x80000000,0xd):
                noff=struct.unpack_from('<I',thin,pos+8)[0]
                name=thin[pos+noff:pos+cmdsize].split(b'\0')[0].decode()
                deps.append(name)
                test(not any(x in name for x in ('/Users/','/tmp/','/home/')),'no runner absolute linkage')
            pos+=cmdsize
        test(minos==0x000f0000,'deployment target iOS 15.0')
        test(0x1d in commands,'embedded code signature present')
        test(any('Preferences.framework' in x for x in deps),'system Preferences framework linkage')
        if scheme=='rootless':
            test(any(x=='@rpath/CydiaSubstrate.framework/CydiaSubstrate' for x in deps),'rootless framework-form substrate linkage')
            test('/var/jb/Library/Frameworks' in rpaths and '/var/jb/usr/lib' in rpaths,'rootless framework and library search paths')
            test(not any('.jbroot/' in x or 'libroothide' in x for x in deps),'rootless has no roothide linkage')
        else:
            test(any(x=='@loader_path/.jbroot/usr/lib/libsubstrate.dylib' for x in deps),'roothide substrate relocation')
            test(any(x=='@loader_path/.jbroot/usr/lib/libroothide.dylib' for x in deps),'roothide runtime dependency')
            test(not any(x.startswith('/var/jb/') for x in deps),'roothide has no rootless absolute linkage')
        meta=None
        if sub==0x80000002:
            from verify_objc import check_objc
            meta=check_objc(thin)
            test(True,'arm64e metadata: isa and superclass signed, class_ro '+meta['class_ro'])
        slices.append({'cpu_subtype':hex(sub),'minos':'15.0','dependencies':deps,'rpaths':rpaths,'objc':meta})
    test({s['cpu_subtype'] for s in slices}=={'0x0','0x80000002'},'real modern arm64e ABI subtype and arm64')
    subprocess.run(['lipo',str(lib),'-verify_arch','arm64','arm64e'],check=True)
    subprocess.run(['codesign','--verify','--strict','--verbose=2',str(lib)],check=True)
    test(True,'Apple codesign static verification')
report={'status':'PASS_STATIC_NOT_RUNTIME','scheme':scheme,'package':pkg.name,'bytes':pkg.stat().st_size,'sha256':hashlib.sha256(pkg.read_bytes()).hexdigest(),'control':info,'slices':slices,'checks':checks,'device_tested':False}
out=pkg.with_suffix('.verification.json');out.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'status':report['status'],'checks':len(checks),'report':str(out)},ensure_ascii=False))
