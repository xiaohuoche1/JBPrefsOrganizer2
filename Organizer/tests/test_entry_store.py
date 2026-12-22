#!/usr/bin/env python3
"""Real JBOStore regression harness (macOS SDK; Python standard library only).

  ./tests/test_entry_store.py                 # compile/run Foundation + ImageIO
  ./tests/test_entry_store.py --source-only   # portable extraction guardrails ONLY

Only the production statePath assignment is redirected; the unused JBOHash
helper is omitted. All other extracted store/helper bodies are byte-for-byte
production code. UIImage below is a representation-only stub, NOT UIKit or a
rendering test. Generated sources, fixtures and binaries live in one temporary
directory. No device, network, user preferences or /Library asset is accessed.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ROOT / "Sources"
PATH_PATCH = '_statePath = apps ? [JBOTestStatePath().stringByDeletingLastPathComponent stringByAppendingPathComponent:@"Applications.plist"] : JBOTestStatePath();' 


def extract(core, header):
    """Fail closed if production boundaries/path/API cease to match this harness."""
    def need(ok, message):
        if not ok:
            raise ValueError(message)
    starts = list(re.finditer(r"^static NSString \*JBOString\(", core, re.M))
    ends = list(re.finditer(r"^// PreferenceLoader\b", core, re.M))
    need(len(starts) == len(ends) == 1, "unique JBOString/PreferenceLoader boundaries")
    need(starts[0].start() < ends[0].start(), "ordered extraction boundaries")
    original = core[starts[0].start():ends[0].start()].rstrip()
    need(original.endswith("@end"), "extraction ends at JBOStore @end")
    need(len(re.findall(r"^@implementation JBOStore\b", original, re.M)) == 1,
         "exactly one real JBOStore implementation")
    need("@implementation JBOCatalog" not in original, "no catalog/UIKit implementation")
    interfaces = re.findall(r"^@interface JBOStore : NSObject\b.*?^@end", header, re.M | re.S)
    need(len(interfaces) == 1, "unique real public JBOStore interface")
    for selector in ("entryDisplayName", "entryIcon", "entryIconHidden", "saveEntryName:",
                     "resetEntryAppearance", "resetAll", "orderedItems:"):
        need(selector in original and selector in interfaces[0], "missing API: " + selector)
    # This helper is outside JBOStore and only used by the excluded catalog.
    stripped, hashes = re.subn(r"^static NSString \*JBOHash\([^\n]*\)\s*\{.*?^\}\n",
                              "", original, flags=re.M | re.S)
    need(hashes <= 1 and "JBOHash(" not in stripped, "unused hash removable without a replacement")
    assignments = list(re.finditer(r"\b_statePath\s*=\s*[^;\n]+;", stripped))
    need(len(assignments) == 1, "one statePath assignment, in real init")
    assignment = assignments[0].group()
    need('@"com.jiboteng.prefsorganizer.v2"' in assignment and '(apps ? @"Applications.plist" : @"State.plist")' in assignment,
         "redirect only the known v2 State.plist assignment")
    patched = stripped[:assignments[0].start()] + PATH_PATCH + stripped[assignments[0].end():]
    need(patched.replace(PATH_PATCH, assignment, 1) == stripped,
         "no production changes except the path assignment and unused hash removal")
    need("JBOOrderIndices(" in patched, "real store still calls real C ordering")
    return interfaces[0], patched, original, hashes


PRELUDE = r'''
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dispatch/dispatch.h>
#import <math.h>
#import <stdlib.h>
#import <stdio.h>
#import "JBOOrder.h"

static NSUInteger checks;
static NSMutableArray *completed;
static NSString *activeCase, *testRoot;
static void Check(BOOL ok, NSString *label) {
    checks++;
    if (!ok) @throw [NSException exceptionWithName:@"RegressionFailure" reason:label userInfo:nil];
}
static NSString *JBOTestStatePath(void) {
    const char *raw=getenv("JBO_ENTRY_TEST_STATE_PATH");
    NSString *path=raw ? [NSString stringWithUTF8String:raw] : nil;
    NSString *normal=path.stringByStandardizingPath;
    Check(testRoot.length && path.isAbsolutePath && [normal isEqual:path] &&
          [path hasPrefix:[testRoot stringByAppendingString:@"/"]], @"statePath stays inside the test directory");
    return path;
}

// UIKit is NOT linked. These methods model identity/data/dimensions only.
// Encoded image decoding is real ImageIO; no pixel rendering is asserted.
@interface UIImage : NSObject
@property(nonatomic) CGSize size;
@property(nonatomic, copy) NSData *encodedData;
@property(nonatomic, copy) NSString *representation;
+ (instancetype)imageWithData:(NSData *)data;
+ (instancetype)imageWithData:(NSData *)data scale:(CGFloat)scale;
+ (instancetype)imageWithContentsOfFile:(NSString *)path;
+ (instancetype)systemImageNamed:(NSString *)name;
@end
static BOOL assetUnavailable;
@implementation UIImage
+ (instancetype)imageWithData:(NSData *)data { return [self imageWithData:data scale:1]; }
+ (instancetype)imageWithData:(NSData *)data scale:(CGFloat)scale {
    if (![data isKindOfClass:NSData.class]) return nil;
    CGImageSourceRef src=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);
    if (!src) return nil;
    CGImageRef cg=CGImageSourceCreateImageAtIndex(src,0,NULL);
    CFRelease(src);
    if (!cg) return nil;
    UIImage *image=[self new]; image.encodedData=data; image.representation=@"encoded-data";
    image.size=CGSizeMake(CGImageGetWidth(cg)/scale,CGImageGetHeight(cg)/scale);
    CGImageRelease(cg); return image;
}
+ (instancetype)imageWithContentsOfFile:(NSString *)path {
    // Intentionally never reads the device/macOS /Library file named by the store.
    if (assetUnavailable) return nil;
    UIImage *image=[self new]; image.representation=[@"asset:" stringByAppendingString:path]; return image;
}
+ (instancetype)systemImageNamed:(NSString *)name {
    UIImage *image=[self new]; image.representation=[@"symbol:" stringByAppendingString:name]; return image;
}
@end
@interface JBOItem : NSObject
@property(nonatomic, copy) NSString *key;
@property(nonatomic, copy) NSString *originalName;
@property(nonatomic, strong) UIImage *originalIcon;
- (UIImage *)jboCachedOriginalIcon;
@end
// The actual @implementation JBOItem is in the extracted production span.
NSString *const JBOStoreDidChangeNotification=@"JBOStoreDidChangeNotification";
NSString *JBOJBPath(NSString *path) { return path; }
'''

TESTS = r'''
static NSData *png256, *pngSmall, *pngWide, *pngTall, *tooBig;
static NSDictionary *PluginFixture(void) {
    return @{@"schema":@2, @"favorites":@[@"beta",@"missing",@"alpha"],
        @"order":@[@"beta",@"alpha",@"missing"],
        @"names":@{@"alpha":@"旧名甲",@"beta":@"旧名乙"},
        @"icons":@{@"alpha":pngSmall,@"beta":png256}};
}
static NSData *PlistData(id value) {
    NSError *error=nil;
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    Check(data!=nil, [@"serialize real binary plist: " stringByAppendingString:error.description ?: @""]);
    return data;
}
static id Frozen(id value) {
    return [NSPropertyListSerialization propertyListWithData:PlistData(value) options:NSPropertyListImmutable format:NULL error:NULL];
}
static NSDictionary *Disk(JBOStore *s) {
    NSData *data=[NSData dataWithContentsOfFile:s.statePath];
    Check(data.length>=8 && !memcmp(data.bytes,"bplist00",8), @"real atomic commit writes a binary plist");
    id value=[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    Check([value isKindOfClass:NSDictionary.class], @"committed plist deserializes with Foundation"); return value;
}
static void Seed(NSString *path, NSDictionary *value) {
    Check([NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:NULL], @"create fixture directory");
    Check([PlistData(value) writeToFile:path options:NSDataWritingAtomic error:NULL], @"write fixture");
}
static void Activate(NSString *path) {
    Check(setenv("JBO_ENTRY_TEST_STATE_PATH",path.UTF8String,1)==0, @"set isolated state path");
    Check([JBOTestStatePath() isEqual:path], @"test path is normalized and confined");
}
static JBOStore *Store(NSString *label, NSDictionary *seed) {
    NSString *path=[[testRoot stringByAppendingPathComponent:label] stringByAppendingPathComponent:@"State.plist"];
    Activate(path); if (seed) Seed(path,seed); return [JBOStore new];
}
static JBOStore *Reload(JBOStore *s) { Activate(s.statePath); return [JBOStore new]; }
static NSArray *Items(void) {
    NSMutableArray *items=[NSMutableArray array];
    for (NSString *key in @[@"gamma",@"beta",@"alpha"]) {
        JBOItem *i=[JBOItem new]; i.key=key; i.originalName=key.capitalizedString;
        i.originalIcon=[UIImage systemImageNamed:[@"original-" stringByAppendingString:key]]; [items addObject:i];
    }
    return items;
}
static NSDictionary *PluginFields(NSDictionary *state) {
    return [state dictionaryWithValuesForKeys:@[@"schema",@"favorites",@"order",@"names",@"icons"]];
}
static void PluginsUnchanged(JBOStore *s) {
    Check([PluginFields(s.state) isEqual:PluginFixture()], @"in-memory v2 plugin fields preserved exactly");
    Check([PluginFields(Disk(s)) isEqual:PluginFixture()], @"persisted v2 plugin fields preserved exactly");
    Check([[s favoriteKeys] isEqual:PluginFixture()[@"favorites"]], @"favorite order and missing favorites preserved");
    Check([s isFavorite:@"alpha"] && ![s isFavorite:@"gamma"], @"favorite public API unchanged");
    NSArray *items=Items();
    Check([[[s orderedItems:items favoritesOnly:NO] valueForKey:@"key"] isEqual:@[@"beta",@"alpha",@"gamma"]], @"actual JBOOrder.c full ordering");
    Check([[[s orderedItems:items favoritesOnly:YES] valueForKey:@"key"] isEqual:@[@"beta",@"alpha"]], @"actual JBOOrder.c favorites ordering");
    for (JBOItem *i in items) {
        Check([[s displayNameForItem:i] isEqual:PluginFixture()[@"names"][i.key] ?: i.originalName], @"plugin name API unchanged");
        NSData *data=PluginFixture()[@"icons"][i.key];
        Check(data ? [[s iconForItem:i].encodedData isEqual:data] : [s iconForItem:i]==i.originalIcon, @"plugin icon representation unchanged");
    }
}
static void RoundTrip(JBOStore *s) {
    Check([Disk(s) isEqual:s.state], @"all committed fields match live state");
    JBOStore *again=Reload(s);
    Check([again.state isEqual:s.state], @"all fields survive a fresh real init/plist load");
    Check([[again entryDisplayName] isEqual:[s entryDisplayName]] && [again entryIconHidden]==[s entryIconHidden], @"entry name and hidden survive reload");
    Check([[again entryIcon].representation isEqual:[s entryIcon].representation], @"entry icon kind survives reload");
    NSData *data=[s entryIcon].encodedData;
    Check(data ? [[again entryIcon].encodedData isEqual:data] : [again entryIcon].encodedData==nil, @"encoded icon bytes survive reload");
}
static void Save(JBOStore *s, NSString *name, NSData *data, BOOL update, BOOL hidden) {
    Check([s saveEntryName:name iconData:data updateIcon:update hidden:hidden], @"entry save succeeds");
    PluginsUnchanged(s); RoundTrip(s);
}
static void Reset(JBOStore *s) {
    Check([s resetEntryAppearance], @"entry-only reset succeeds");
    Check([s.state[@"entryAppearance"] isEqual:@{}], @"reset removes all entry overrides");
    PluginsUnchanged(s); RoundTrip(s);
}
static NSData *PNG(size_t width, size_t height, CGFloat red) {
    CGColorSpaceRef cs=CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx=CGBitmapContextCreate(NULL,width,height,8,width*4,cs,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs); Check(ctx!=NULL, @"create real CoreGraphics PNG fixture");
    CGContextSetRGBFillColor(ctx,red,0.25,0.5,1); CGContextFillRect(ctx,CGRectMake(0,0,width,height));
    CGImageRef cg=CGBitmapContextCreateImage(ctx); CGContextRelease(ctx);
    NSMutableData *data=[NSMutableData data];
    CGImageDestinationRef dst=CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,CFSTR("public.png"),1,NULL);
    Check(dst && cg, @"create ImageIO PNG encoder"); CGImageDestinationAddImage(dst,cg,NULL);
    Check(CGImageDestinationFinalize(dst), @"encode real PNG"); CFRelease(dst); CGImageRelease(cg); return data;
}
static NSString *Repeated(NSUInteger n) { return [@"" stringByPaddingToLength:n withString:@"名" startingAtIndex:0]; }
static void Scenario(NSString *label, void (^body)(void)) { activeCase=label; body(); [completed addObject:label]; }
'''

CASES = r'''
static void Rejected(JBOStore *s, NSString *name, NSData *data) {
    NSDictionary *before=Frozen(s.state); NSData *disk=[NSData dataWithContentsOfFile:s.statePath];
    UIImage *cached=[s entryIcon]; __block NSUInteger notes=0;
    id observer=[NSNotificationCenter.defaultCenter addObserverForName:JBOStoreDidChangeNotification object:s queue:nil usingBlock:^(NSNotification *note) { (void)note; notes++; }];
    BOOL saved=[s saveEntryName:name iconData:data updateIcon:YES hidden:![s entryIconHidden]];
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    Check(!saved, @"invalid name/icon rejected"); Check(notes==0, @"rejection emits no change notification");
    Check([s.state isEqual:before], @"rejection does not partially change any entry/plugin field");
    Check([[NSData dataWithContentsOfFile:s.statePath] isEqual:disk], @"rejection leaves committed bytes untouched");
    Check([s entryIcon]==cached, @"rejection leaves cached icon usable"); PluginsUnchanged(s);
}
static void Cases(void) {
    Scenario(@"applications-isolated", ^{
        JBOStore *plugins=Store(@"dual",PluginFixture());
        NSData *before=[NSData dataWithContentsOfFile:plugins.statePath];
        JBOStore *apps=[[JBOStore alloc] initWithApplications:YES];
        Check([apps.entryDisplayName isEqual:@"应用归类"] && ![apps.statePath isEqual:plugins.statePath], @"distinct app defaults and path");
        Check([[apps defaultEntryIcon].representation hasSuffix:@"/Apps@3x.png"], @"application entry artwork");
        Check([[plugins defaultEntryIcon].representation hasSuffix:@"/Plugins@3x.png"], @"plugin entry artwork");
        Check(![[[plugins defaultEntryIcon] representation] isEqualToString:[[apps defaultEntryIcon] representation]], @"plugin and app entries use distinct artwork");
        Check([apps setFavorite:YES forKey:@"gamma"] && [apps setCustomName:@"应用甲" forKey:@"gamma"], @"write app fields");
        Check([apps saveEntryName:@"应用集" iconData:pngSmall updateIcon:YES hidden:YES], @"app appearance");
        JBOStore *again=[[JBOStore alloc] initWithApplications:YES];
        Check([again.entryDisplayName isEqual:@"应用集"] && again.entryIconHidden && [again isFavorite:@"gamma"] && [again.state isEqual:apps.state], @"app reload");
        Check([again resetAll] && [again.entryDisplayName isEqual:@"应用归类"] && ![again isFavorite:@"gamma"], @"reset apps only");
        Check([[NSData dataWithContentsOfFile:plugins.statePath] isEqual:before], @"plugin file untouched");
    });
    Scenario(@"defaults", ^{
        JBOStore *s=Store(@"defaults",nil);
        Check([[s entryDisplayName] isEqual:@"插件归类"], @"default entry title");
        Check(![s entryIconHidden], @"entry icon visible by default");
        Check([s.state[@"entryAppearance"] isEqual:@{}], @"missing entry state normalizes to an empty dictionary");
        Check([[s entryIcon].representation hasPrefix:@"asset:"], @"default packaged-asset branch (stub, no asset read)");
        Check([s entryIcon]==[s entryIcon], @"default image representation is cached");
        Check(![NSFileManager.defaultManager fileExistsAtPath:s.statePath], @"read/init alone does not write a preferences file");
        Check([PluginFields(s.state) isEqual:@{@"schema":@2,@"favorites":@[],@"order":@[],@"names":@{},@"icons":@{}}], @"fresh plugin defaults unchanged");
        assetUnavailable=YES; JBOStore *fallback=Store(@"fallback",nil);
        Check([[fallback entryIcon].representation isEqual:@"symbol:square.grid.2x2.fill"], @"missing-asset fallback branch (stub symbol)"); assetUnavailable=NO;
    });
    Scenario(@"rename-trim-boundaries-and-resets", ^{
        JBOStore *s=Store(@"rename",PluginFixture());
        Save(s,@" \t 自定义入口 \n",nil,NO,NO);
        Check([[s entryDisplayName] isEqual:@"自定义入口"], @"rename trims both whitespace and newlines");
        Save(s,Repeated(80),nil,NO,YES);
        Check([[s entryDisplayName] isEqual:Repeated(80)], @"80 UTF-16 code units accepted without truncation");
        Rejected(s,Repeated(81),pngSmall);
        Save(s,nil,nil,NO,YES); Check([[s entryDisplayName] isEqual:@"插件归类"], @"nil name resets title");
        Check(s.state[@"entryAppearance"][@"name"]==nil, @"nil reset stores no custom title");
        Save(s,@"again",nil,NO,NO); Save(s,@" \t\r\n ",nil,NO,NO);
        Check([[s entryDisplayName] isEqual:@"插件归类"] && s.state[@"entryAppearance"][@"name"]==nil, @"blank name resets title");
        Save(s,@"again",nil,NO,NO); Save(s,@"插件归类",nil,NO,NO);
        Check(s.state[@"entryAppearance"][@"name"]==nil, @"default title is not persisted as a custom override"); Reset(s);
    });
    Scenario(@"icon-save-hidden-toggle-replacement-default", ^{
        JBOStore *s=Store(@"icons",PluginFixture());
        UIImage *defaultIcon=[s entryIcon]; Save(s,@"入口",png256,YES,NO);
        UIImage *custom=[s entryIcon]; Check(custom!=defaultIcon && [custom.encodedData isEqual:png256], @"256px custom icon replaces default cache");
        Save(s,@"入口",nil,NO,YES);
        Check([s entryIconHidden] && [s.state[@"entryAppearance"][@"icon"] isEqual:png256], @"hiding does not discard custom bytes");
        Check([s entryIcon]==custom, @"hidden toggle preserves custom cached image representation");
        Save(s,@"入口",nil,NO,NO); Check(![s entryIconHidden] && [s entryIcon]==custom, @"showing again preserves custom icon");
        Save(s,@"入口",[NSData data],NO,YES);
        Check([s.state[@"entryAppearance"][@"icon"] isEqual:png256], @"updateIcon=NO ignores the supplied replacement bytes");
        Save(s,@"替换",pngSmall,YES,YES);
        Check([s entryIcon]!=custom && [[s entryIcon].encodedData isEqual:pngSmall], @"different icon bytes invalidate cached representation");
        Save(s,@"替换",nil,YES,YES);
        Check(s.state[@"entryAppearance"][@"icon"]==nil && [s entryIconHidden], @"explicit default removes only icon override, retaining hidden/name");
        Check([[s entryIcon].representation hasPrefix:@"asset:"], @"explicit default returns packaged-asset branch");
        Save(s,@"reset me",png256,YES,YES); Reset(s);
        Check([[s entryDisplayName] isEqual:@"插件归类"] && ![s entryIconHidden] && [[s entryIcon].representation hasPrefix:@"asset:"], @"entry reset restores all defaults and invalidates custom cache");
    });
    Scenario(@"invalid-icon-save-atomic-rejections", ^{
        JBOStore *s=Store(@"invalid",PluginFixture()); Save(s,@"keep",pngSmall,YES,NO);
        Rejected(s,@"must not leak",[NSData data]);
        Rejected(s,@"must not leak",tooBig);
        Rejected(s,@"must not leak",[@"not an image" dataUsingEncoding:NSUTF8StringEncoding]);
        Rejected(s,@"must not leak",pngWide); Rejected(s,@"must not leak",pngTall);
        // IHDR retains genuine 32px dimensions, but the pixel stream and IEND are absent.
        NSData *truncated=[pngSmall subdataWithRange:NSMakeRange(0,MIN((NSUInteger)40,pngSmall.length))];
        CGImageSourceRef header=CGImageSourceCreateWithData((__bridge CFDataRef)truncated,NULL);
        Check(header!=NULL,@"corrupt fixture retains parseable PNG header");
        // PNG binary IHDR still records 32px. ImageIO may withhold metadata on an incomplete stream.
        const unsigned char *bytes=truncated.bytes;
        Check(truncated.length>=24 && bytes[16]==0 && bytes[17]==0 && bytes[18]==0 && bytes[19]==32,
            @"corrupt fixture retains original IHDR dimensions");
        if (header) CFRelease(header);
        Rejected(s,@"must not leak",truncated);
        NSMutableDictionary *seed=[PluginFixture() mutableCopy];seed[@"entryAppearance"]=@{@"icon":truncated};
        JBOStore *restored=Store(@"truncated-on-load",seed);
        Check(restored.state[@"entryAppearance"][@"icon"]==nil,@"pixel-corrupt icon discarded on load");
        Check([restored.entryIcon.representation hasPrefix:@"asset:"],@"pixel-corrupt saved data falls back to default");
        Check([s.state[@"entryAppearance"][@"icon"] isEqual:pngSmall] && [[s entryDisplayName] isEqual:@"keep"] && ![s entryIconHidden], @"every invalid input leaves all entry fields unchanged"); Reset(s);
    });
    Scenario(@"malformed-entry-load-sanitization", ^{
        NSArray *rows=@[
            @[@"not-dictionary",@"wrong",@{}], @[@"array-entry",@[@"wrong"],@{}], @[@"number-entry",@7,@{}],
            @[@"empty",@{},@{}], @[@"unknown",@{@"unknown":@"discard"},@{}],
            @[@"number-name",@{@"name":@42,@"icon":pngSmall,@"iconHidden":@YES},@{@"icon":pngSmall,@"iconHidden":@YES}],
            @[@"data-name",@{@"name":pngSmall},@{}], @[@"array-name",@{@"name":@[@"x"]},@{}],
            @[@"blank-name",@{@"name":@" \t\n "},@{}], @[@"long-name",@{@"name":Repeated(81)},@{}],
            @[@"trim-name",@{@"name":@" \n kept \t"},@{@"name":@"kept"}],
            @[@"trim-80",@{@"name":[NSString stringWithFormat:@" \n%@ \t",Repeated(80)]},@{@"name":Repeated(80)}],
            @[@"empty-icon",@{@"icon":[NSData data]},@{}], @[@"large-icon",@{@"icon":tooBig},@{}],
            @[@"wide-icon",@{@"icon":pngWide},@{}], @[@"tall-icon",@{@"icon":pngTall},@{}],
            @[@"bad-icon",@{@"icon":[@"not an image" dataUsingEncoding:NSUTF8StringEncoding]},@{}],
            @[@"number-icon",@{@"icon":@1},@{}], @[@"string-icon",@{@"icon":@"bad"},@{}],
            @[@"string-hidden",@{@"name":@"kept",@"icon":pngSmall,@"iconHidden":@"YES"},@{@"name":@"kept",@"icon":pngSmall}],
            @[@"array-hidden",@{@"iconHidden":@[@YES]},@{}], @[@"data-hidden",@{@"iconHidden":pngSmall},@{}],
            @[@"dict-hidden",@{@"iconHidden":@{@"x":@YES}},@{}],
            @[@"number-hidden",@{@"iconHidden":@2},@{@"iconHidden":@YES}],
            @[@"false-hidden",@{@"iconHidden":@NO},@{@"iconHidden":@NO}],
            @[@"valid-boundary",@{@"name":Repeated(80),@"icon":png256,@"iconHidden":@YES},@{@"name":Repeated(80),@"icon":png256,@"iconHidden":@YES}],
            @[@"mixed-invalid",@{@"name":@1,@"icon":pngWide,@"iconHidden":@"true"},@{}]
        ];
        for (NSArray *row in rows) {
            NSMutableDictionary *seed=[PluginFixture() mutableCopy]; seed[@"entryAppearance"]=row[1];
            JBOStore *s=Store([@"malformed-" stringByAppendingString:row[0]],seed);
            NSData *rawDisk=[NSData dataWithContentsOfFile:s.statePath];
            Check([s.state[@"entryAppearance"] isEqual:row[2]], [@"sanitized entry: " stringByAppendingString:row[0]]);
            Check([[s entryDisplayName] isEqual:row[2][@"name"] ?: @"插件归类"], @"sanitized title API");
            Check([s entryIconHidden]==[row[2][@"iconHidden"] boolValue], @"sanitized hidden API");
            NSData *expected=row[2][@"icon"];
            Check(expected ? [[s entryIcon].encodedData isEqual:expected] : [[s entryIcon].representation hasPrefix:@"asset:"], @"sanitized icon API (stub representation)");
            Check([[NSData dataWithContentsOfFile:s.statePath] isEqual:rawDisk], @"sanitizing load alone never rewrites disk");
            PluginsUnchanged(s);
            Save(s,[s entryDisplayName],nil,NO,[s entryIconHidden]); // Persist sanitized fields through the real API.
            Check(s.state[@"entryAppearance"][@"unknown"]==nil, @"unknown entry fields never survive commit"); Reset(s);
        }
    });
    Scenario(@"real-commit-failure-is-atomic", ^{
        JBOStore *s=Store(@"failure",PluginFixture()); Save(s,@"keep",png256,YES,YES);
        NSString *goodPath=s.statePath;
        NSData *goodBytes=[NSData dataWithContentsOfFile:goodPath]; NSDictionary *before=Frozen(s.state);
        UIImage *cached=[s entryIcon];
        NSString *blocker=[testRoot stringByAppendingPathComponent:@"not-a-directory"];
        NSData *sentinel=[@"do not replace" dataUsingEncoding:NSUTF8StringEncoding];
        Check([sentinel writeToFile:blocker options:NSDataWritingAtomic error:NULL], @"create mkdir-failure fixture");
        NSString *destination=[testRoot stringByAppendingPathComponent:@"nonempty-destination"];
        Check([NSFileManager.defaultManager createDirectoryAtPath:destination withIntermediateDirectories:YES attributes:nil error:NULL], @"create write-failure fixture");
        NSString *child=[destination stringByAppendingPathComponent:@"sentinel"];
        Check([sentinel writeToFile:child options:NSDataWritingAtomic error:NULL], @"make destination nonempty");
        for (NSString *badPath in @[[blocker stringByAppendingPathComponent:@"State.plist"],destination]) {
            // No commit method, filesystem API or write operation is mocked.
            Activate(badPath); s.statePath=JBOTestStatePath(); __block NSUInteger notes=0;
            id observer=[NSNotificationCenter.defaultCenter addObserverForName:JBOStoreDidChangeNotification object:s queue:nil usingBlock:^(NSNotification *note) { (void)note; notes++; }];
            Check(![s saveEntryName:@"must not leak" iconData:pngSmall updateIcon:YES hidden:NO], @"actual failed commit rejects entry edit");
            Check([s.state isEqual:before], @"failed entry edit does not mutate nested live dictionaries");
            Check(![s resetEntryAppearance] && [s.state isEqual:before], @"failed entry reset leaves state intact");
            Check(![s resetAll] && [s.state isEqual:before], @"failed resetAll leaves entry AND plugin state intact");
            [NSNotificationCenter.defaultCenter removeObserver:observer];
            Check(notes==0, @"failed real commits emit no success notifications");
            Check([s entryIcon]==cached && [[s entryDisplayName] isEqual:@"keep"] && [s entryIconHidden], @"failed commit leaves public fields/cache unchanged");
            Check([[NSData dataWithContentsOfFile:goodPath] isEqual:goodBytes], @"previous successful commit remains byte-for-byte intact");
            Check([[NSData dataWithContentsOfFile:blocker] isEqual:sentinel] && [[NSData dataWithContentsOfFile:child] isEqual:sentinel], @"failed commits leave blocker/destination sentinel unchanged");
        }
        Activate(goodPath); s.statePath=JBOTestStatePath(); PluginsUnchanged(s); RoundTrip(s);
        __block NSUInteger notes=0; __block BOOL notificationAfterCommit=YES;
        id observer=[NSNotificationCenter.defaultCenter addObserverForName:JBOStoreDidChangeNotification object:s queue:nil usingBlock:^(NSNotification *note) {
            (void)note; notes++; notificationAfterCommit=notificationAfterCommit && [Disk(s) isEqual:s.state];
        }];
        BOOL saved=[s saveEntryName:@"recovered" iconData:nil updateIcon:NO hidden:NO];
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        Check(saved && notes==1 && notificationAfterCommit, @"recovered commit notifies exactly once after real disk/state update"); PluginsUnchanged(s); RoundTrip(s);
    });
    Scenario(@"resetAll-clears-entry-and-plugin-state", ^{
        JBOStore *s=Store(@"reset-all",PluginFixture()); Save(s,@"custom",png256,YES,YES); [s entryIcon];
        Check([s resetAll], @"resetAll commit succeeds");
        NSDictionary *empty=@{@"schema":@2,@"favorites":@[],@"order":@[],@"names":@{},@"icons":@{},@"entryAppearance":@{}};
        Check([s.state isEqual:empty] && [Disk(s) isEqual:empty], @"resetAll clears both namespaces and keeps v2 schema");
        Check([[s entryDisplayName] isEqual:@"插件归类"] && ![s entryIconHidden] && [[s entryIcon].representation hasPrefix:@"asset:"], @"resetAll resets entry defaults/cache");
        Check(s.favoriteKeys.count==0 && ![s isFavorite:@"alpha"], @"resetAll clears plugin favorites");
        NSArray *items=Items();
        Check([[[s orderedItems:items favoritesOnly:NO] valueForKey:@"key"] isEqual:@[@"alpha",@"beta",@"gamma"]], @"resetAll removes saved ordering (real C path)");
        Check([s orderedItems:items favoritesOnly:YES].count==0, @"resetAll leaves no favorite rows");
        for (JBOItem *i in items) Check([[s displayNameForItem:i] isEqual:i.originalName] && [s iconForItem:i]==i.originalIcon, @"resetAll restores original plugin name/icon representations");
        RoundTrip(s);
    });
}
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        completed=[NSMutableArray array]; NSString *status=@"PASS", *failure=@"";
        @try {
            Check(argc==2, @"exactly one temporary test-root argument");
            testRoot=[NSString stringWithUTF8String:argv[1]].stringByStandardizingPath.stringByResolvingSymlinksInPath;
            Check(testRoot.isAbsolutePath && [NSFileManager.defaultManager fileExistsAtPath:testRoot], @"existing absolute temporary directory");
            Check(NSThread.isMainThread, @"all store mutations run on the main thread");
            png256=PNG(256,256,0.25); pngSmall=PNG(32,32,0.75);
            pngWide=PNG(257,1,0.25); pngTall=PNG(1,257,0.25);
            tooBig=[NSMutableData dataWithLength:524289];
            Check(png256.length>0 && png256.length<=524288, @"valid 256px fixture below encoded-size limit");
            Cases();
        } @catch (NSException *exception) { status=@"FAIL"; failure=exception.reason ?: exception.name; }
        NSDictionary *report=@{@"status":status,@"checks":@(checks),@"scenarios":completed,@"scenario_count":@(completed.count),
            @"failed_scenario":[status isEqual:@"PASS"] ? @"" : (activeCase ?: @"setup"),@"failure":failure,
            @"scope":@"actual extracted JBOStore + JBOOrder.c; real Foundation binary plist/atomic filesystem commits and ImageIO validation; UIImage representation stub, NOT UIKit/rendering/iOS runtime"};
        NSData *json=[NSJSONSerialization dataWithJSONObject:report options:0 error:NULL];
        fwrite(json.bytes,1,json.length,stdout); fputc('\n',stdout); return [status isEqual:@"PASS"] ? 0 : 1;
    }
}
'''


def guardrails(core, header):
    """Validate extraction, patch scope and negative controls, without mocking results."""
    counts = 0

    def check(ok, label):
        nonlocal counts
        if not ok:
            raise AssertionError(label)
        counts += 1

    interface, body, original, hash_count = extract(core, header)
    check(body.count(PATH_PATCH) == 1, "exactly one path override")
    check(not re.search(r"UIKit|Preferences/|CommonCrypto|CC_SHA256", body),
          "extracted span has no private/iOS SDK or CommonCrypto dependency")
    check((SOURCES / "JBOOrder.c").is_file() and (SOURCES / "JBOOrder.h").is_file(), "actual ordering sources exist")
    check('NSDataWritingAtomic' in body and 'NSPropertyListSerialization' in body,
          "real atomic plist commit remains in extracted source")
    check('CGImageSourceCreateWithData' in body and 'kCGImagePropertyPixelWidth' in body,
          "real ImageIO dimension validation remains in extracted source")
    check('entryAppearance' in body, "independent top-level entry namespace exists")
    # Verify exact full public method suffix: no patched store implementations.
    suffix = original[original.index("@implementation JBOStore"):]
    patched_suffix = body[body.index("@implementation JBOStore"):]
    check(suffix.split("- (BOOL)commit:", 1)[1] == patched_suffix.split("- (BOOL)commit:", 1)[1],
          "every method from real commit through resetAll is byte-for-byte unchanged")
    for label, bad_core, bad_header in (
        ("missing start", core.replace("static NSString *JBOString(", "static NSString *NotJBOString("), header),
        ("missing end", core.replace("// PreferenceLoader", "// NotPreferenceLoader"), header),
        ("ambiguous start", core + "\nstatic NSString *JBOString(id value);\n", header),
        ("unknown path", core.replace('@"com.jiboteng.prefsorganizer.v2"', '@"unexpected"'), header),
        ("missing interface", core, header.replace("@interface JBOStore : NSObject", "@interface NotStore : NSObject")),
    ):
        try:
            extract(bad_core, bad_header)
        except ValueError:
            check(True, "negative control rejected: " + label)
        else:
            check(False, "negative control accepted: " + label)
    return interface, body, {
        "checks": counts,
        "extracted_sha256": hashlib.sha256(original.encode()).hexdigest(),
        "extracted_lines": len(original.splitlines()),
        "unused_hash_helpers_removed": hash_count,
        "modified_store_assignments": 1,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--source-only", action="store_true", help="portable extraction/negative-control checks; does not execute Objective-C")
    args = parser.parse_args()
    core = (SOURCES / "JBOCore.m").read_text(encoding="utf-8")
    header = (SOURCES / "JBOCore.h").read_text(encoding="utf-8")
    interface, body, source = guardrails(core, header)
    harness = PRELUDE + "\n" + interface + "\n" + body + "\n" + TESTS + CASES
    # Source-only still generates the complete harness and verifies it is nonempty.
    with tempfile.TemporaryDirectory(prefix="jbo-entry-store-") as tmp:
        work = Path(tmp).resolve()
        generated = work / "entry_store.m"
        generated.write_text(harness, encoding="utf-8")
        source["generated_harness_bytes"] = generated.stat().st_size
        if args.source_only:
            print(json.dumps({"status": "PASS", "mode": "source-only", "source_guardrails": source,
                "runtime_status": "NOT_RUN", "runtime_checks": 0,
                "scope": "portable extraction/path isolation/negative controls ONLY; Foundation, plist, ImageIO and Objective-C runtime regressions require macOS"}, ensure_ascii=False, indent=2))
            return 0
        if sys.platform != "darwin" or not shutil.which("xcrun"):
            raise RuntimeError("macOS with Xcode Command Line Tools is required; use --source-only for extraction guardrails (NOT a runtime pass)")
        # Select the real macOS SDK even if a CI shell has an iOS SDKROOT set.
        env = os.environ.copy()
        env.pop("SDKROOT", None)
        env["TMPDIR"] = str(work)
        env["CLANG_MODULE_CACHE_PATH"] = str(work / "modules")
        env["HOME"] = str(work / "home")
        Path(env["HOME"]).mkdir()
        sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], env=env, text=True).strip()
        executable = work / "entry_store"
        command = ["xcrun", "--sdk", "macosx", "clang", "-isysroot", sdk,
            "-fobjc-arc", "-fblocks", "-std=gnu11", "-Wall", "-Wextra",
            "-Werror=implicit-function-declaration", "-Wno-deprecated-declarations",
            "-I", str(SOURCES), str(generated), str(SOURCES / "JBOOrder.c"),
            "-framework", "Foundation", "-framework", "ImageIO", "-framework", "CoreGraphics",
            "-o", str(executable)]
        subprocess.run(command, env=env, cwd=work, check=True, timeout=120)
        run = subprocess.run([str(executable), str(work)], env=env, cwd=work,
            text=True, capture_output=True, timeout=120)
        if run.stderr:
            print(run.stderr, file=sys.stderr, end="")
        try:
            runtime = json.loads(run.stdout)
        except json.JSONDecodeError as error:
            raise RuntimeError("harness returned no valid JSON: " + run.stdout) from error
        result = {"status": "PASS" if run.returncode == 0 and runtime.get("status") == "PASS" else "FAIL",
            "mode": "macos-runtime", "source_guardrails": source, "runtime": runtime}
        if result["status"] == "PASS" and (runtime.get("scenario_count") != 8 or runtime.get("checks", 0) < 200):
            result["status"] = "FAIL"
            result["failure"] = "incomplete harness: expected eight scenarios and at least 200 real assertions"
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0 if result["status"] == "PASS" else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, AssertionError, RuntimeError, subprocess.SubprocessError) as error:
        print(json.dumps({"status": "FAIL", "error": str(error)}, ensure_ascii=False), file=sys.stderr)
        sys.exit(1)
