#!/usr/bin/env python3
"""Apply hash-checked, locally reviewed 2.0.6 source payload; never user data."""
from pathlib import Path
from io import BytesIO
import base64,hashlib,json,subprocess,zlib
from PIL import Image
root=Path.cwd(); payload=root/'.ci/organizer206'
text=''.join((payload/f'part{i:02}.b64').read_text().strip() for i in range(4))
raw=zlib.decompress(base64.b64decode(text,validate=True))
assert hashlib.sha256(raw).hexdigest()=='58dbcc81468205e2b0510dc5ec1f3f32bbcebef2ca746d6320764e10cc1a37f2','source transfer integrity'
changes=json.loads(raw)
subprocess.run(['git','apply','--check','-'],input=changes['patch'],text=True,check=True)
subprocess.run(['git','apply','-'],input=changes['patch'],text=True,check=True)
for name,content in changes['new'].items():
    path=root/name
    assert '..' not in Path(name).parts and name.startswith(('Organizer/','.github/workflows/'))
    path.parent.mkdir(parents=True,exist_ok=True);path.write_text(content)
# PreferenceLoader overwrites inline detail classes. Explicitly route only our
# own native root row, independent from every category switch.
p=root/'Organizer/Sources/JBOCore.h';s=p.read_text();a='FOUNDATION_EXPORT NSString *JBOJBPath(NSString *absolutePath);';assert s.count(a)==1
p.write_text(s.replace(a,a+'\nFOUNDATION_EXPORT BOOL JBOIsControlsSpecifier(PSSpecifier *specifier);'))
p=root/'Organizer/Sources/JBOCore.m';s=p.read_text();a='static BOOL JBOIsControlsSpecifier(PSSpecifier *s) {';assert s.count(a)==1
p.write_text(s.replace(a,'BOOL JBOIsControlsSpecifier(PSSpecifier *s) {'))
p=root/'Organizer/Sources/Tweak.xm';s=p.read_text();a='- (void)viewDidLayoutSubviews { %orig; JBOInstallEntryFooter((PSListController *)self,NO); }'
b=a+'''
// PreferenceLoader's inline mode overwrites the declared detail class. Route
// only our permanent native row explicitly; leave all other native taps alone.
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    PSListController *root=(PSListController *)self;
    PSSpecifier *specifier=[root specifierAtIndexPath:path];
    if (JBOIsControlsSpecifier(specifier)) {
        [table deselectRowAtIndexPath:path animated:YES];
        JBOSettingsController *controller=[JBOSettingsController new];
        controller.parentController=root; controller.rootController=root.rootController;
        [root showController:controller]; return;
    }
    %orig;
}'''
assert s.count(a)==1;p.write_text(s.replace(a,b))
icon=base64.b64decode(''.join((payload/f'icon{i:02}.b64').read_text().strip() for i in range(2)),validate=True)
assert hashlib.sha256(icon).hexdigest()=='b178ecf8d4f0fdd95ce7ff708e1624252568f6204c2efba683e371ac886af621','supplied artwork integrity'
im=Image.open(BytesIO(icon)).convert('RGB');assert im.size==(256,256)
assets=root/'Organizer/layout/Library/Application Support/JBOOrganizer'
for name,size in [('icon.png',29),('icon@2x.png',58),('icon@3x.png',87),('PackageIcon.png',256),('PackageIcon@2x.png',116),('PackageIcon@3x.png',174)]:
    im.resize((size,size),Image.Resampling.LANCZOS).save(assets/name,optimize=True)
# Preserve the existing native applications-grid design; no payment artwork is
# published. The local final packaging step restores the existing SponsorQR.
app=Image.new('RGB',(261,261),(86,80,229))
from PIL import ImageDraw
canvas=ImageDraw.Draw(app)
for x,y in [(54,54),(145,54),(54,145),(145,145)]:canvas.rounded_rectangle((x,y,x+62,y+62),radius=14,fill='white')
for name,size in [('Apps.png',29),('Apps@2x.png',58),('Apps@3x.png',87)]:app.resize((size,size),Image.Resampling.LANCZOS).save(assets/name,optimize=True)
subprocess.run(['git','diff','--check'],check=True)
print('PASS: hash-checked reviewed source, permanent control route and supplied artwork applied')
