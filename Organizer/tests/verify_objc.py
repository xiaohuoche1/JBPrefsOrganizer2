#!/usr/bin/env python3
"""Static ABI regression check for Organizer's Xcode-built arm64e slice."""
import struct, uuid

def check_objc(data):
    def require(ok, label):
        if not ok:
            raise ValueError(label)
    def unpack(fmt, off):
        return struct.unpack_from('<'+fmt, data, off)
    magic,cpu,sub,kind,n,size=unpack('6I',0)
    require((magic,cpu,sub,kind)==(0xfeedfacf,0x100000c,0x80000002,6),'arm64e dylib')
    pos=32
    sections={}
    ident=None
    chained=False
    for i in range(n):
        cmd,length=unpack('II',pos)
        require(length>=8 and pos+length<=32+size<=len(data),'load commands')
        if cmd==0x1b:
            ident=str(uuid.UUID(bytes=data[pos+8:pos+24]))
        if cmd==0x80000034:
            chained=True
        if cmd==0x19:
            count=unpack('I',pos+64)[0]
            require(72+count*80<=length,'sections')
            for j in range(count):
                s=pos+72+80*j
                name=data[s:s+16].rstrip(b'\0')
                if name not in (b'__objc_data',b'__objc_imageinfo',b'__objc_classlist'):
                    continue
                length_s,offset=unpack('QI',s+40)
                require(name not in sections and offset+length_s<=len(data),'section bounds')
                sections[name]=data[offset:offset+length_s]
        pos+=length
    require(pos==32+size and ident and chained,'UUID and chained fixups')
    version,flags=struct.unpack('<II',sections[b'__objc_imageinfo'])
    raw=sections[b'__objc_data']
    listing=sections[b'__objc_classlist']
    count=len(listing)//8
    require(count and len(listing)==8*count and len(raw)==80*count,'class and metaclass record sizes')
    # The project defines only Objective-C classes, with a 40-byte class_t.
    expected={'isa':(0,0x6ae1),'superclass':(8,0xb5ab),'class_ro':(32,0x61f8)}
    authenticated={}
    for key,(field,discriminator) in expected.items():
        authenticated[key]=sum((struct.unpack_from('<Q',raw,p+field)[0]>>32 & 0x8007ffff)==(0x80050000|discriminator) for p in range(0,len(raw),40))
    report=dict(uuid=ident,flags=hex(flags),classes=count,records=count*2,authenticated=authenticated)
    # arm64e requires ptrauth-signed isa and superclass pointers on every record.
    require(version==0 and authenticated['isa']==count*2 and authenticated['superclass']==count*2,
            'incompatible Objective-C metadata: '+str(report))
    # class_ro signing is toolchain-dependent, not device-dependent: Xcode 26 / SDK 26
    # signs the class_ro pointers and sets imageinfo 0x10, while Xcode 16 / SDK 18 emits
    # a plain rebase pointer and leaves 0x10 clear. Both load correctly on iOS 15-17.
    ro_mode='ptrauth' if authenticated['class_ro']==count*2 else ('rebase' if authenticated['class_ro']==0 else 'mixed')
    signed_flag=bool(flags & 0x10)
    require((ro_mode=='ptrauth' and signed_flag) or (ro_mode=='rebase' and not signed_flag),
            'class_ro signing disagrees with imageinfo flags: '+str(report))
    report['class_ro']=ro_mode
    return report
