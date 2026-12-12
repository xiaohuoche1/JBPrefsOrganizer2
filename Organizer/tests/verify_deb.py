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
info={k:run('dpkg-deb','-f',str(pkg),k) for k in ('Package','Version','Architecture','Depends')}
test(info['Architecture']==expected_arch,'scheme package architecture')
test(info['Package']=='com.jiboteng.prefsorganizer','upgrade package id')
test(info['Version']=='2.0.0-test3','exact finalpackage version')
test('firmware (<< 17.3.2)' in info['Depends'],'upper OS bound')
slices=[]
with tempfile.TemporaryDirectory() as td:
    subprocess.run(['dpkg-deb','-x',str(pkg),td],check=True)
    base=pathlib.Path(td)/('var/jb' if scheme=='rootless' else '')
    lib=base/'Library/MobileSubstrate/DynamicLibraries/JBOOrganizer.dylib'
    test(lib.is_file(),'scheme tweak path')
    filter_=plistlib.loads(lib.with_suffix('.plist').read_bytes())
    test(filter_=={'Filter':{'Bundles':['com.apple.Preferences']}},'only Settings injection')
    for size in ('icon.png','icon@2x.png','icon@3x.png'):
        test((base/'Library/Application Support/JBOOrganizer'/size).is_file(),'resource '+size)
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
        for selector in (b'numberOfRowsInSection:', b'tableView:heightForHeaderInSection:', b'tableView:heightForFooterInSection:'):
            # Full data-source selectors such as tableView:numberOfRowsInSection:
            # remain valid. A direct UITableView row-count selector must be absent.
            test(not re.search(rb'(?:^|\x00)'+re.escape(selector)+rb'\x00',thin), 'no root section layout selector '+selector.decode())
        commands=[];deps=[];minos=None;pos=32
        for _ in range(header[4]):
            cmd,cmdsize=struct.unpack_from('<II',thin,pos);test(cmdsize>=8,'valid load command size')
            commands.append(cmd)
            if cmd==0x32:
                platform,minos,sdk,ntools=struct.unpack_from('<IIII',thin,pos+8)
                test(platform==2,'native iOS, not simulator')
            if cmd in (0xc,0x18|0x80000000,0x1f|0x80000000,0xd):
                noff=struct.unpack_from('<I',thin,pos+8)[0]
                name=thin[pos+noff:pos+cmdsize].split(b'\0')[0].decode()
                deps.append(name)
                test(not any(x in name for x in ('/Users/','/tmp/','/home/')),'no runner absolute linkage')
            pos+=cmdsize
        test(minos==0x000f0000,'deployment target iOS 15.0')
        test(0x1d in commands,'embedded code signature present')
        test(any('Preferences.framework' in x for x in deps),'system Preferences framework linkage')
        slices.append({'cpu_subtype':hex(sub),'minos':'15.0','dependencies':deps})
    test({s['cpu_subtype'] for s in slices}=={'0x0','0x80000002'},'real modern arm64e ABI subtype and arm64')
    subprocess.run(['lipo',str(lib),'-verify_arch','arm64','arm64e'],check=True)
    subprocess.run(['codesign','--verify','--strict','--verbose=2',str(lib)],check=True)
    test(True,'Apple codesign static verification')
report={'status':'PASS_STATIC_NOT_RUNTIME','scheme':scheme,'package':pkg.name,'bytes':pkg.stat().st_size,'sha256':hashlib.sha256(pkg.read_bytes()).hexdigest(),'control':info,'slices':slices,'checks':checks,'device_tested':False}
out=pkg.with_suffix('.verification.json');out.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'status':report['status'],'checks':len(checks),'report':str(out)},ensure_ascii=False))
