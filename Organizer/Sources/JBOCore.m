#import "JBOCore.h"
#import "JBOOrder.h"
#import <stdlib.h>
#import <math.h>
#import <objc/runtime.h>
#import <CommonCrypto/CommonDigest.h>
#import <ImageIO/ImageIO.h>
#if defined(JBO_ROOTHIDE)
#import <roothide.h>
#endif

NSString *const JBOCatalogDidChangeNotification = @"JBOCatalogDidChangeNotification";
NSString *const JBOCatalogNeedsRevalidationNotification = @"JBOCatalogNeedsRevalidationNotification";
NSString *const JBOStoreDidChangeNotification = @"JBOStoreDidChangeNotification";

NSString *JBOJBPath(NSString *path) {
#if defined(JBO_ROOTHIDE)
    return jbroot(path);
#elif defined(JBO_ROOTLESS)
    return [@"/var/jb" stringByAppendingString:path];
#else
    return path;
#endif
}
static NSString *JBOString(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSString *JBOHash(NSString *text) {
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *s = [NSMutableString string];
    for (NSUInteger i=0; i<sizeof(digest); i++) [s appendFormat:@"%02x", digest[i]];
    return s;
}
@implementation JBOItem
@end

static NSArray<NSString *> *JBOUniqueStrings(id value) {
    if (![value isKindOfClass:NSArray.class]) return @[];
    NSMutableOrderedSet *set = [NSMutableOrderedSet orderedSet];
    for (id key in value) if ([key isKindOfClass:NSString.class] && [key length] > 0 && [key length] <= 512) [set addObject:key];
    return set.array;
}
// Validate encoded dimensions before UIImage decoding, both on restore and save.
static BOOL JBOValidEntryIconData(NSData *data) {
    if (![data isKindOfClass:NSData.class] || !data.length || data.length>524288) return NO;
    CGImageSourceRef src=CGImageSourceCreateWithData((__bridge CFDataRef)data,
        (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache:@NO});
    if (!src) return NO;
    BOOL valid=NO;
    if (CGImageSourceGetCount(src)>0) {
        NSDictionary *props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,0,NULL));
        double w=[props[(id)kCGImagePropertyPixelWidth] doubleValue],h=[props[(id)kCGImagePropertyPixelHeight] doubleValue];
        valid=isfinite(w) && isfinite(h) && w>=1 && h>=1 && w<=256 && h<=256;
        // Enforce the persisted PNG contract and validate bounded pixel data, not just headers.
        CFStringRef type=CGImageSourceGetType(src);
        valid=valid && type && CFEqual(type,CFSTR("public.png")) && CGImageSourceGetStatus(src)==kCGImageStatusComplete;
        if (valid) {
            CGImageRef image=CGImageSourceCreateImageAtIndex(src,0,(__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCacheImmediately:@YES});
            valid=image && CGImageGetWidth(image)==(size_t)w && CGImageGetHeight(image)==(size_t)h && CGImageSourceGetStatusAtIndex(src,0)==kCGImageStatusComplete;
            if (image) CGImageRelease(image);
        }
    }
    CFRelease(src); return valid;
}
@interface JBOStore ()
@property(nonatomic) BOOL applications;
- (instancetype)initWithApplications:(BOOL)apps;
@property(nonatomic, strong) NSMutableDictionary *state;
@property(nonatomic, copy) NSString *statePath;
@property(nonatomic, strong) UIImage *cachedEntryIcon;
@property(nonatomic, strong) NSData *cachedEntryIconData;
@end
@implementation JBOStore
+ (instancetype)sharedStore { static JBOStore *s; static dispatch_once_t once; dispatch_once(&once, ^{ s=[self new]; }); return s; }
+ (instancetype)applicationStore {
    static JBOStore *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s=[[self alloc] initWithApplications:YES]; }); return s;
}
- (instancetype)init { return [self initWithApplications:NO]; }
- (instancetype)initWithApplications:(BOOL)apps {
    if ((self=[super init])) {
        _applications=apps;
        NSString *base = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
        _statePath = [[base stringByAppendingPathComponent:@"com.jiboteng.prefsorganizer.v2"] stringByAppendingPathComponent:(apps ? @"Applications.plist" : @"State.plist")];
        NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:_statePath];
        _state = [@{@"schema":@2, @"favorites":JBOUniqueStrings(saved[@"favorites"]), @"order":JBOUniqueStrings(saved[@"order"])} mutableCopy];
        for (NSString *kind in @[@"names", @"icons"]) {
            NSDictionary *raw = [saved[kind] isKindOfClass:NSDictionary.class] ? saved[kind] : @{};
            NSMutableDictionary *valid = [NSMutableDictionary dictionary];
            for (id key in raw) {
                id v = raw[key];
                if (![key isKindOfClass:NSString.class] || [key length]>512) continue;
                if ([kind isEqual:@"names"] && [v isKindOfClass:NSString.class] && [v length]>0 && [v length]<=80) valid[key]=v;
                if ([kind isEqual:@"icons"] && [v isKindOfClass:NSData.class] && [v length]<=524288) valid[key]=v;
            }
            _state[kind]=valid;
        }
        NSDictionary *rawEntry=[saved[@"entryAppearance"] isKindOfClass:NSDictionary.class] ? saved[@"entryAppearance"] : @{};
        NSMutableDictionary *entry=[NSMutableDictionary dictionary];
        NSString *entryName=[JBOString(rawEntry[@"name"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (entryName.length && entryName.length<=80) entry[@"name"]=entryName;
        if (JBOValidEntryIconData(rawEntry[@"icon"])) entry[@"icon"]=rawEntry[@"icon"];
        if ([rawEntry[@"iconHidden"] isKindOfClass:NSNumber.class]) entry[@"iconHidden"]=@([rawEntry[@"iconHidden"] boolValue]);
        _state[@"entryAppearance"]=entry;
    }
    return self;
}
- (BOOL)commit:(NSMutableDictionary *)next {
    NSAssert(NSThread.isMainThread, @"Store mutations are main-thread only");
    NSString *folder = self.statePath.stringByDeletingLastPathComponent;
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:&error]) return NO;
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:next format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    if (!data || ![data writeToFile:self.statePath options:NSDataWritingAtomic error:&error]) return NO;
    self.state=next;
    [[NSNotificationCenter defaultCenter] postNotificationName:JBOStoreDidChangeNotification object:self];
    return YES;
}
- (NSArray<NSString *> *)favoriteKeys { return [self.state[@"favorites"] copy] ?: @[]; }
- (BOOL)isFavorite:(NSString *)key { return [[self favoriteKeys] containsObject:key]; }
- (BOOL)setFavorite:(BOOL)favorite forKey:(NSString *)key {
    if (!key.length) return NO;
    NSMutableDictionary *next=[self.state mutableCopy];
    NSMutableArray *keys=[[self favoriteKeys] mutableCopy];
    [keys removeObject:key];
    if (favorite) [keys addObject:key];
    next[@"favorites"]=keys;
    return [self commit:next];
}
- (NSArray<JBOItem *> *)orderedItems:(NSArray<JBOItem *> *)items favoritesOnly:(BOOL)only {
    NSArray *order = only ? self.state[@"favorites"] : self.state[@"order"];
    NSArray<JBOItem *> *sorted=[items sortedArrayUsingComparator:^NSComparisonResult(JBOItem *a, JBOItem *b) { NSComparisonResult c=[a.originalName localizedStandardCompare:b.originalName]; return c==NSOrderedSame ? [a.key compare:b.key] : c; }];
    size_t n=sorted.count,m=order.count;
    const char **ids=calloc(MAX(n,1),sizeof(char *)),**preferred=calloc(MAX(m,1),sizeof(char *));
    size_t *indices=calloc(MAX(n,1),sizeof(size_t));
    if (!ids || !preferred || !indices) { free(ids); free(preferred); free(indices); return @[]; }
    for (size_t i=0;i<n;i++) ids[i]=((JBOItem *)[sorted objectAtIndex:i]).key.UTF8String;
    for (size_t i=0;i<m;i++) preferred[i]=[(NSString *)[order objectAtIndex:i] UTF8String];
    size_t count=JBOOrderIndices(ids,n,preferred,m,only,indices);
    NSMutableArray *result=[NSMutableArray arrayWithCapacity:count];
    for (size_t i=0;i<count;i++) [result addObject:[sorted objectAtIndex:indices[i]]];
    free(ids); free(preferred); free(indices); return result;
}
- (BOOL)saveOrder:(NSArray<NSString *> *)keys favoritesOnly:(BOOL)only {
    NSArray *unique=JBOUniqueStrings(keys);
    NSMutableArray *merged=[unique mutableCopy];
    NSArray *previous=self.state[only ? @"favorites" : @"order"];
    // Uninstalled or temporarily undiscovered items keep their saved positions after visible rows.
    for (NSString *key in previous) if (![merged containsObject:key]) [merged addObject:key];
    if (only) for (NSString *key in unique) if (![previous containsObject:key]) return NO;
    NSMutableDictionary *next=[self.state mutableCopy]; next[only ? @"favorites" : @"order"]=merged;
    return [self commit:next];
}
- (NSString *)displayNameForItem:(JBOItem *)item { return self.state[@"names"][item.key] ?: item.originalName; }
- (UIImage *)iconForItem:(JBOItem *)item {
    NSData *data=self.state[@"icons"][item.key];
    UIImage *image=data ? [UIImage imageWithData:data scale:3] : nil;
    return image ?: item.originalIcon ?: [UIImage systemImageNamed:(self.applications ? @"app.fill" : @"puzzlepiece.extension.fill")];
}
- (BOOL)setCustomName:(NSString *)name forKey:(NSString *)key {
    NSString *clean=[name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!key.length || clean.length>80) return NO;
    NSMutableDictionary *next=[self.state mutableCopy], *names=[self.state[@"names"] mutableCopy];
    if (clean.length) names[key]=clean; else [names removeObjectForKey:key];
    next[@"names"]=names; return [self commit:next];
}
- (BOOL)setIconData:(NSData *)data forKey:(NSString *)key {
    if (!key.length || data.length>524288) return NO;
    if (data) {
        CGImageSourceRef src=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);
        if (!src) return NO;
        NSDictionary *props=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,0,NULL)); CFRelease(src);
        NSUInteger w=[props[(id)kCGImagePropertyPixelWidth] unsignedIntegerValue],h=[props[(id)kCGImagePropertyPixelHeight] unsignedIntegerValue];
        if (!w || !h || w>512 || h>512) return NO;
    }
    NSMutableDictionary *next=[self.state mutableCopy],*icons=[self.state[@"icons"] mutableCopy];
    if (data) icons[key]=data; else [icons removeObjectForKey:key]; next[@"icons"]=icons; return [self commit:next];
}
- (BOOL)saveName:(NSString *)name favorite:(BOOL)favorite iconData:(NSData *)data updateIcon:(BOOL)updateIcon forKey:(NSString *)key {
    if (!key.length) return NO;
    NSString *clean=[name ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (clean.length>80 || data.length>524288) return NO;
    if (updateIcon && data.length) { UIImage *image=[UIImage imageWithData:data]; if (!image || image.size.width>256 || image.size.height>256) return NO; }
    NSMutableDictionary *next=[self.state mutableCopy],*names=[next[@"names"] mutableCopy],*icons=[next[@"icons"] mutableCopy];
    if (clean.length) names[key]=clean; else [names removeObjectForKey:key];
    if (updateIcon) { if (data.length) icons[key]=data; else [icons removeObjectForKey:key]; }
    NSMutableArray *favorites=[next[@"favorites"] mutableCopy]; [favorites removeObject:key];
    // Preserve existing position if the item stays favorite.
    if (favorite) { NSUInteger position=[self.state[@"favorites"] indexOfObject:key]; [favorites insertObject:key atIndex:position==NSNotFound ? favorites.count : MIN(position,favorites.count)]; }
    next[@"names"]=names; next[@"icons"]=icons; next[@"favorites"]=favorites;
    return [self commit:next];
}
- (BOOL)resetItem:(NSString *)key {
    NSMutableDictionary *next=[self.state mutableCopy];
    for (NSString *kind in @[@"names",@"icons"]) { NSMutableDictionary *d=[self.state[kind] mutableCopy]; [d removeObjectForKey:key]; next[kind]=d; }
    return [self commit:next];
}
- (NSString *)defaultEntryName { return self.applications ? @"应用归类" : @"插件归类"; }
- (UIImage *)defaultEntryIcon {
    NSString *base=self.applications ? @"Apps" : @"Plugins";
    CGFloat scale=3;
#if defined(__ENVIRONMENT_IPHONE_OS_VERSION_MIN_REQUIRED__) || defined(__IPHONE_OS_VERSION_MIN_REQUIRED)
    scale=UIScreen.mainScreen.scale;
#endif
    NSString *suffix=scale>2.5 ? @"@3x" : (scale>1.5 ? @"@2x" : @"");
    for (NSString *tag in @[suffix,@"@3x",@"@2x",@""]) {
        NSString *file=[NSString stringWithFormat:@"/Library/Application Support/JBOOrganizer/%@%@.png",base,tag];
        UIImage *asset=[UIImage imageWithContentsOfFile:JBOJBPath(file)];
        if (asset) return asset;
    }
    return [UIImage systemImageNamed:@"square.grid.2x2.fill"];
}
- (NSString *)entryDisplayName { return self.state[@"entryAppearance"][@"name"] ?: self.defaultEntryName; }
- (BOOL)entryIconHidden { return [self.state[@"entryAppearance"][@"iconHidden"] boolValue]; }
- (UIImage *)entryIcon {
    NSData *data=self.state[@"entryAppearance"][@"icon"];
    if (self.cachedEntryIcon && ((data==nil && self.cachedEntryIconData==nil) || [data isEqualToData:self.cachedEntryIconData])) return self.cachedEntryIcon;
    UIImage *image=data ? [UIImage imageWithData:data scale:3] : nil;
    if (!image) image=self.defaultEntryIcon;
    self.cachedEntryIconData=data;
    self.cachedEntryIcon=image ?: [UIImage systemImageNamed:@"square.grid.2x2.fill"];
    return self.cachedEntryIcon;
}
- (BOOL)saveEntryName:(NSString *)name iconData:(NSData *)data updateIcon:(BOOL)updateIcon hidden:(BOOL)hidden {
    NSString *clean=[JBOString(name) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (clean.length>80 || (updateIcon && data && !JBOValidEntryIconData(data))) return NO;
    NSMutableDictionary *next=[self.state mutableCopy];
    NSMutableDictionary *entry=[self.state[@"entryAppearance"] mutableCopy] ?: [NSMutableDictionary dictionary];
    if (clean.length && ![clean isEqualToString:self.defaultEntryName]) entry[@"name"]=clean; else [entry removeObjectForKey:@"name"];
    if (updateIcon) { if (data) entry[@"icon"]=data; else [entry removeObjectForKey:@"icon"]; }
    entry[@"iconHidden"]=@(hidden); next[@"entryAppearance"]=entry;
    return [self commit:next];
}
- (BOOL)resetEntryAppearance {
    NSMutableDictionary *next=[self.state mutableCopy]; next[@"entryAppearance"]=@{};
    return [self commit:next];
}
- (BOOL)resetAll { return [self commit:[@{@"schema":@2,@"favorites":@[],@"order":@[],@"names":@{},@"icons":@{},@"entryAppearance":@{}} mutableCopy]]; }
@end

// PreferenceLoader supplies this API; it keeps lazy bundle loading and inline panes native.
@interface PSListController (JBOFactory)
- (NSArray *)specifiersFromEntry:(NSDictionary *)entry sourcePreferenceLoaderBundlePath:(NSString *)source title:(NSString *)title;
@end
@interface PSSpecifier (JBOFilter)
+ (BOOL)environmentPassesPreferenceLoaderFilter:(NSDictionary *)filter;
@end
@protocol JBOInstalledApp <NSObject>
+ (instancetype)applicationProxyForIdentifier:(NSString *)identifier;
- (NSString *)applicationIdentifier;
- (NSString *)applicationType;
- (BOOL)isInstalled;
@end
static NSString *JBOApplicationID(PSSpecifier *spec) {
    Class<JBOInstalledApp> cls=(Class<JBOInstalledApp>)NSClassFromString(@"LSApplicationProxy");
    if (![cls respondsToSelector:@selector(applicationProxyForIdentifier:)]) return nil;
    for (NSString *field in @[@"appBundleID",@"applicationBundleID",@"bundleIdentifier",@"applicationIdentifier",@"bundleID",@"appID",@"identifier",@"id",@"bundle"]) {
        NSString *key=JBOString([field isEqual:@"identifier"] ? spec.identifier : [spec propertyForKey:field]);
        if (![key containsString:@"."] || [key.lowercaseString hasPrefix:@"com.apple."] || [key containsString:@"/"] || key.length>255) continue;
        @try {
            id<JBOInstalledApp> app=[cls applicationProxyForIdentifier:key];
            if ([app respondsToSelector:@selector(applicationIdentifier)] && [app.applicationIdentifier isEqual:key] &&
                [app respondsToSelector:@selector(applicationType)] && [app.applicationType isEqual:@"User"] &&
                (![app respondsToSelector:@selector(isInstalled)] || app.isInstalled)) return key;
        } @catch (NSException *exception) { continue; }
    }
    return nil;
}
@interface JBOCatalog ()
- (void)publishItems:(NSArray<JBOItem *> *)newItems;
- (void)publishItems:(NSArray<JBOItem *> *)newItems notify:(BOOL)notify;
- (NSUInteger)concealedSignature;
// Set while a plain data refresh runs: items are replaced but no revision bump or
// change notification escapes, so no page rebuilds its table or navigation.
@property(nonatomic) BOOL quietPublish;
@property(nonatomic, copy) NSArray *rootSnapshot;
@property(nonatomic, weak) PSListController *rootOwner;
@property(nonatomic, copy) NSArray<JBOItem *> *catalogItems;
@property(nonatomic) BOOL publishScheduled;
@property(nonatomic) BOOL observationScheduled;
@property(nonatomic, strong) NSHashTable<PSSpecifier *> *observedSpecifiers;
@property(nonatomic, copy) NSArray<NSDictionary *> *registrationSnapshot;
@property(nonatomic, readwrite) NSUInteger revision;
@end

static NSString *JBOBundleName(PSSpecifier *s) {
    NSString *path=@"";
    for (NSString *key in @[@"lazy-bundle",@"bundle",@"bundlePath"]) {
        id value=[s propertyForKey:key];
        path=[value isKindOfClass:NSBundle.class] ? [value bundlePath] : JBOString(value);
        if (path.length) break;
    }
    return [path.lastPathComponent stringByDeletingPathExtension];
}
static BOOL JBOIsPreferenceBundlePath(NSString *path) {
    if (!path.length) return NO;
    NSString *normal=path.stringByStandardizingPath.stringByResolvingSymlinksInPath;
    for (NSString *base in @[JBOJBPath(@"/Library/PreferenceBundles"),@"/Library/PreferenceBundles"]) {
        NSString *prefix=[base.stringByResolvingSymlinksInPath stringByAppendingString:@"/"];
        if ([normal hasPrefix:prefix]) return YES;
    }
    return NO;
}
// The native controls entry is collected with plugins when enabled, and is
// restored in place when plugins/master are off. Identity is independent of PL.
BOOL JBOIsControlsSpecifier(PSSpecifier *s) {
    if ([s.identifier isEqual:@"JBOOrganizerControls"]) return YES;
    NSString *detail=s.detailControllerClass ? NSStringFromClass(s.detailControllerClass) : JBOString([s propertyForKey:@"detail"]);
    if ([detail isEqual:@"JBOSettingsController"]) return YES;
    return [JBOString([s propertyForKey:@"pl_alt_plist_name"]).lastPathComponent.stringByDeletingPathExtension isEqual:@"JBOOrganizer"];
}
static void JBODecorateControlsSpecifier(PSSpecifier *s) {
    if (!JBOIsControlsSpecifier(s)) return;
    UIImage *icon=[UIImage imageWithContentsOfFile:JBOJBPath(@"/Library/Application Support/JBOOrganizer/icon@3x.png")];
    if (icon) [s setProperty:icon forKey:@"iconImage"];
}
static BOOL JBOIsTweak(PSSpecifier *s, NSSet *registeredBundles) {
    if (![s isKindOfClass:PSSpecifier.class] || s.cellType!=PSLinkCell) return NO;
    NSString *bundle=JBOBundleName(s);
    if ([bundle isEqual:@"POPreferences"] || [bundle hasPrefix:@"JBPrefsOrganizer"]) return NO;
    if ([registeredBundles containsObject:bundle]) return YES;
    for (NSString *key in @[@"lazy-bundle",@"bundle",@"bundlePath",@"path",@"pl_bundle"]) {
        id v=[s propertyForKey:key]; NSString *p=[v isKindOfClass:NSBundle.class] ? [v bundlePath] : JBOString(v);
        if (JBOIsPreferenceBundlePath(p)) return YES;
    }
    Class cls=s.detailControllerClass;
    if (cls && JBOIsPreferenceBundlePath([NSBundle bundleForClass:cls].bundlePath)) return YES;
    return NO;
}
static UIImage *JBOReadOriginalIcon(PSSpecifier *s) {
    id image=[s propertyForKey:@"iconImage"];
    if ([image isKindOfClass:UIImage.class]) return image;
    image=[s propertyForKey:@"icon"];
    if ([image isKindOfClass:UIImage.class]) return image;
    NSString *name=JBOString(image); if (!name.length) return nil;
    NSMutableArray *bundles=[NSMutableArray array];
    for (NSString *key in @[@"pl_bundle",@"lazy-bundle",@"bundlePath",@"bundle"]) {
        id v=[s propertyForKey:key]; NSBundle *b=nil;
        if ([v isKindOfClass:NSBundle.class]) b=v;
        else if (JBOString(v).length && [v isAbsolutePath]) b=[NSBundle bundleWithPath:v];
        else if (JBOString(v).length && [key isEqual:@"bundle"]) b=[NSBundle bundleWithPath:JBOJBPath([NSString stringWithFormat:@"/Library/PreferenceBundles/%@.bundle",v])];
        if (b) [bundles addObject:b];
    }
    NSMutableArray *paths=[NSMutableArray array];
    if (name.isAbsolutePath) { [paths addObject:name]; [paths addObject:JBOJBPath(name)]; }
    else for (NSBundle *b in bundles) {
        NSString *path=[b pathForResource:name ofType:nil]; if (path) [paths addObject:path];
        if (!name.pathExtension.length) { path=[b pathForResource:name ofType:@"png"]; if (path) [paths addObject:path]; }
    }
    for (NSString *path in paths) {
        NSDictionary *attrs=[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
        if (!attrs || [attrs fileSize]>16*1024*1024) continue;
        CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path],NULL); if (!src) continue;
        NSDictionary *options=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@256,(id)kCGImageSourceCreateThumbnailWithTransform:@YES};
        CGImageRef cg=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)options); CFRelease(src);
        if (cg) { UIImage *out=[UIImage imageWithCGImage:cg scale:UIScreen.mainScreen.scale orientation:UIImageOrientationUp]; CGImageRelease(cg); return out; }
    }
    return nil;
}
// Only for rows already matched to a user application. Settings can defer
// its icon until the native cell is visible; concealed cells may never load it.
@interface UIImage (JBOApplicationArtwork)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier format:(NSInteger)format scale:(CGFloat)scale;
@end
@interface JBOApplicationItem : JBOItem
@property(nonatomic,copy) NSString *appID;
@end
@implementation JBOApplicationItem
- (UIImage *)originalIcon {
    UIImage *cached=[super originalIcon];
    if (cached || !NSThread.isMainThread) return cached;
    UIImage *result=nil;
    if (self.appID.length && [UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
        for (NSNumber *format in @[@0,@2,@10]) {
            @try {
                UIImage *image=[UIImage _applicationIconImageForBundleIdentifier:self.appID format:format.integerValue scale:UIScreen.mainScreen.scale];
                if ([image isKindOfClass:UIImage.class] && image.size.width>0 && image.size.height>0) {
                    result=[image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal]; break;
                }
            } @catch (NSException *exception) { continue; }
        }
    }
    if (!result) result=JBOReadOriginalIcon(self.specifier);
    if (result) [super setOriginalIcon:result];
    return result;
}
@end
static JBOItem *JBOMakeItem(PSSpecifier *s, NSString *identity) {
    if (s.cellType!=PSLinkCell) return nil;
    JBOItem *i=[JBOItem new]; i.key=JBOHash(identity); i.originalName=s.name.length ? s.name : @"未命名插件"; i.specifier=s;
    i.originalIcon=JBOReadOriginalIcon(s);
    return i;
}
static const void *JBOOriginIdentityKey = &JBOOriginIdentityKey;
static NSString *JBORegistrationRelative(NSString *source, NSString *title) {
    if (!source.length || !title.length) return nil;
    NSString *full=[[source stringByAppendingPathComponent:title] stringByAppendingPathExtension:@"plist"].stringByStandardizingPath;
    for (NSString *base in @[JBOJBPath(@"/Library/PreferenceLoader/Preferences"),@"/Library/PreferenceLoader/Preferences"]) {
        NSString *prefix=[base.stringByStandardizingPath stringByAppendingString:@"/"];
        if ([full hasPrefix:prefix]) return [full substringFromIndex:prefix.length];
    }
    return nil;
}
static NSArray<NSDictionary *> *JBORegistrations(void) {
    NSMutableArray *records=[NSMutableArray array]; NSMutableSet *seen=[NSMutableSet set];
    for (NSString *dir in @[JBOJBPath(@"/Library/PreferenceLoader/Preferences"),@"/Library/PreferenceLoader/Preferences"]) {
        NSDirectoryEnumerator *en=[NSFileManager.defaultManager enumeratorAtPath:dir];
        for (NSString *rel in en) {
            if (rel.pathComponents.count>4) { [en skipDescendants]; continue; }
            if (![rel.pathExtension.lowercaseString isEqual:@"plist"] || [seen containsObject:rel]) continue;
            NSDictionary *p=[NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:rel]];
            NSDictionary *entry=[p[@"entry"] isKindOfClass:NSDictionary.class] ? p[@"entry"] : nil;
            if (!entry) continue;
            [seen addObject:rel];
            NSString *raw=JBOString(entry[@"bundle"]);
            [records addObject:@{@"rel":rel,@"bundle":[raw.lastPathComponent stringByDeletingPathExtension],
                @"title":rel.lastPathComponent.stringByDeletingPathExtension,
                @"source":[[dir stringByAppendingPathComponent:rel] stringByDeletingLastPathComponent]}];
        }
    }
    return records;
}
@implementation JBOCatalog
+ (instancetype)applicationCatalog {
    static JBOCatalog *c; static dispatch_once_t once;
    dispatch_once(&once, ^{ c=[self new]; c.catalogItems=@[]; }); return c;
}
+ (instancetype)sharedCatalog {
    static JBOCatalog *c; static dispatch_once_t once;
    dispatch_once(&once, ^{ c=[self new]; c.catalogItems=@[]; }); return c;
}
- (NSArray<JBOItem *> *)items { return self.catalogItems ?: @[]; }
- (NSArray *)captureNativeSpecifiers:(NSArray *)specifiers entry:(NSDictionary *)entry
                         sourcePath:(NSString *)source title:(NSString *)title owner:(PSListController *)owner {
    for (PSSpecifier *s in specifiers) if ([s isKindOfClass:PSSpecifier.class]) JBODecorateControlsSpecifier(s);
    // The real root remains owner and keeps EVERY native object, target and controller.
    NSString *rel=JBORegistrationRelative(source,title);
    NSString *bundle=JBOString(entry[@"bundle"]);
    NSString *bundlePath=JBOString(entry[@"bundlePath"]);
    if (!bundlePath.length && bundle.length) bundlePath=JBOJBPath([NSString stringWithFormat:@"/Library/PreferenceBundles/%@.bundle",bundle]);
    // Identity-tag verified third-party registrations, including inline plist pages
    // with no separate bundle. Stock Settings plists cannot produce a relative key.
    if (rel && (!bundle.length || JBOIsPreferenceBundlePath(bundlePath))) {
        NSUInteger ordinal=0;
        for (id obj in specifiers) {
            if (![obj isKindOfClass:PSSpecifier.class] || [obj cellType]!=PSLinkCell) continue;
            NSString *identity=[NSString stringWithFormat:@"plist:%@:%lu",rel,(unsigned long)ordinal++];
            objc_setAssociatedObject(obj,JBOOriginIdentityKey,identity,OBJC_ASSOCIATION_COPY_NONATOMIC);
        }
    }
    return specifiers;
}
- (void)observeNativeSpecifier:(PSSpecifier *)specifier owner:(PSListController *)owner {
    if (!NSThread.isMainThread || self.rootOwner!=owner || ![specifier isKindOfClass:PSSpecifier.class] || specifier.cellType!=PSLinkCell) return;
    if (!self.observedSpecifiers) self.observedSpecifiers=[NSHashTable weakObjectsHashTable];
    if ([self.observedSpecifiers containsObject:specifier]) return;
    [self.observedSpecifiers addObject:specifier];
    if (self.observationScheduled) return;
    self.observationScheduled=YES;
    __weak typeof(self) weakSelf=self;
    dispatch_async(dispatch_get_main_queue(), ^{
        JBOCatalog *catalog=weakSelf; if (!catalog) return;
        catalog.observationScheduled=NO;
        [NSNotificationCenter.defaultCenter postNotificationName:JBOCatalogNeedsRevalidationNotification object:catalog];
    });
}
- (BOOL)hasRootSnapshot { return self.rootSnapshot!=nil; }
- (void)receiveRootSpecifiers:(NSArray *)specifiers owner:(PSListController *)owner {
    if (!NSThread.isMainThread || ![specifiers isKindOfClass:NSArray.class] || !owner) return;
    if (self.rootOwner==owner && [self.rootSnapshot isEqualToArray:specifiers]) return;
    [self revalidateRootSpecifiers:specifiers owner:owner];
}
- (void)revalidateRootSpecifiers:(NSArray *)nativeSpecifiers owner:(PSListController *)owner {
    if (!NSThread.isMainThread || ![nativeSpecifiers isKindOfClass:NSArray.class] || !owner) return;
    BOOL changed=self.rootOwner!=owner || ![self.rootSnapshot isEqualToArray:nativeSpecifiers];
    if (self.rootOwner!=owner) self.observedSpecifiers=[NSHashTable weakObjectsHashTable];
    self.rootOwner=owner; self.rootSnapshot=[nativeSpecifiers copy];
    if (changed || !self.registrationSnapshot) self.registrationSnapshot=JBORegistrations();
    NSMutableArray *specifiers=[nativeSpecifiers mutableCopy];
    NSMutableArray *late=[NSMutableArray array];
    for (PSSpecifier *observed in self.observedSpecifiers.allObjects) {
        if ([specifiers indexOfObjectIdenticalTo:observed]!=NSNotFound) continue;
        // A secondary asynchronous source may own rows outside root.specifiers.
        // Never retain stale rows: only the real owner's inverse mapping counts.
        @try {
            NSIndexPath *path=[owner indexPathForSpecifier:observed];
            if (path.length==2 && [owner specifierAtIndexPath:path]==observed)
                [late addObject:@{@"path":path,@"specifier":observed}];
        } @catch (NSException *exception) { continue; }
    }
    [late sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b) {
        return [a[@"path"] compare:b[@"path"]];
    }];
    for (NSDictionary *row in late) [specifiers addObject:row[@"specifier"]];
    NSArray *registrations=self.registrationSnapshot; NSMutableSet *registered=[NSMutableSet set];
    for (NSDictionary *r in registrations) if ([r[@"bundle"] length]) [registered addObject:r[@"bundle"]];
    NSMutableArray *newItems=[NSMutableArray array]; NSMutableSet *keys=[NSMutableSet set];
    NSMutableArray *apps=[NSMutableArray array]; NSMutableSet *appKeys=[NSMutableSet set];
    NSMutableDictionary *ordinals=[NSMutableDictionary dictionary];
    for (id obj in specifiers) {
        if (![obj isKindOfClass:PSSpecifier.class]) continue;
        PSSpecifier *s=obj;
        if (JBOIsControlsSpecifier(s)) {
            JBODecorateControlsSpecifier(s);
            JBOItem *controls=JBOMakeItem(s,@"controls:com.jiboteng.prefsorganizer");
            if (controls && ![keys containsObject:controls.key]) {
                controls.nativeOwner=owner; [keys addObject:controls.key]; [newItems addObject:controls];
            }
            continue;
        }
        NSString *identity=objc_getAssociatedObject(s,JBOOriginIdentityKey);
        if (s.cellType!=PSLinkCell) continue;
        if (!identity && !JBOIsTweak(s,registered)) {
            NSString *appID=JBOApplicationID(s);
            if (appID.length && ![appKeys containsObject:appID]) {
                JBOApplicationItem *app=[JBOApplicationItem new];
                app.appID=appID; app.specifier=s;
                app.key=JBOHash([@"app:" stringByAppendingString:appID]);
                app.originalName=s.name.length ? s.name : appID;
                app.nativeOwner=owner; [apps addObject:app]; [appKeys addObject:appID];
            }
            continue;
        }
        NSString *bundle=JBOBundleName(s);
        if ([bundle isEqual:@"POPreferences"] || [bundle hasPrefix:@"JBPrefsOrganizer"]) continue;
        // Fallback when PreferenceLoader ran before our capture hook: read registrations only.
        if (!identity) {
            NSString *alternate=JBOString([s propertyForKey:@"pl_alt_plist_name"]);
            id rawSource=[s propertyForKey:@"pl_bundle"];
            NSString *source=[rawSource isKindOfClass:NSBundle.class] ? [rawSource bundlePath] : JBOString(rawSource);
            NSDictionary *match=nil;
            for (NSDictionary *r in registrations) {
                BOOL sameBundle=bundle.length && [r[@"bundle"] isEqual:bundle];
                BOOL sameInline=![r[@"bundle"] length] && [alternate isEqual:r[@"title"]] &&
                    [source.stringByResolvingSymlinksInPath isEqual:[r[@"source"] stringByResolvingSymlinksInPath]];
                if (sameBundle || sameInline) { match=r; break; }
            }
            if (match) {
                NSString *rel=match[@"rel"]; NSUInteger n=[ordinals[rel] unsignedIntegerValue]; ordinals[rel]=@(n+1);
                identity=[NSString stringWithFormat:@"plist:%@:%lu",rel,(unsigned long)n];
            } else {
                NSString *detail=s.detailControllerClass ? NSStringFromClass(s.detailControllerClass) : JBOString([s propertyForKey:@"detail"]);
                NSString *ident=s.identifier ?: @"";
                identity=[NSString stringWithFormat:@"runtime:%@:%@:%@:%@",bundle,detail,ident,(!detail.length && !ident.length) ? s.name : @""];
            }
        }
        JBOItem *item=JBOMakeItem(s,identity); if (!item || [keys containsObject:item.key]) continue;
        item.nativeOwner=owner; [keys addObject:item.key]; [newItems addObject:item];
    }
    [[JBOCatalog applicationCatalog] publishItems:apps];
    [self publishItems:newItems];
}
- (BOOL)refreshRootSpecifiersData:(NSArray *)specifiers owner:(PSListController *)owner {
    if (!NSThread.isMainThread || ![specifiers isKindOfClass:NSArray.class] || !owner) return NO;
    // Nothing moved since the last scan: stay in the data and do no work at all.
    if (self.rootOwner==owner && self.rootSnapshot && [self.rootSnapshot isEqualToArray:specifiers]) return NO;
    JBOCatalog *applications=[JBOCatalog applicationCatalog];
    NSUInteger before=self.concealedSignature*31u+applications.concealedSignature;
    self.quietPublish=YES; applications.quietPublish=YES;
    @try { [self revalidateRootSpecifiers:specifiers owner:owner]; }
    @finally { self.quietPublish=NO; applications.quietPublish=NO; }
    if (self.concealedSignature*31u+applications.concealedSignature==before) return NO;
    // Membership changed, so the visible grouping changed too: this is the only refresh
    // allowed to wake observers. Nothing here rebuilds a navigation stack.
    self.revision++; applications.revision++;
    NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    [center postNotificationName:JBOCatalogDidChangeNotification object:self];
    [center postNotificationName:JBOCatalogDidChangeNotification object:applications];
    return YES;
}
- (void)publishItems:(NSArray<JBOItem *> *)newItems { [self publishItems:newItems notify:!self.quietPublish]; }
- (NSUInteger)concealedSignature {
    NSUInteger digest=0,rows=0;
    for (JBOItem *item in self.catalogItems) {
        if (!item.key.length || !item.specifier || !item.nativeOwner) continue;
        digest=digest*31u+(NSUInteger)item.key.hash; rows++;
    }
    return digest*31u+rows;
}
- (void)publishItems:(NSArray<JBOItem *> *)newItems notify:(BOOL)notify {
    BOOL changed=newItems.count!=self.catalogItems.count;
    if (!changed) for (NSUInteger n=0;n<newItems.count;n++) {
        JBOItem *a=[newItems objectAtIndex:n],*b=[self.catalogItems objectAtIndex:n];
        if (a.specifier!=b.specifier || a.nativeOwner!=b.nativeOwner || ![a.key isEqual:b.key] || ![a.originalName isEqual:b.originalName]) { changed=YES; break; }
    }
    self.catalogItems=newItems;
    // A quiet refresh stops here: new data, unchanged revision, no observers woken.
    if (!notify) return;
    if (changed) self.revision++;
    if (changed && !self.publishScheduled) {
        self.publishScheduled=YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            self.publishScheduled=NO;
            [NSNotificationCenter.defaultCenter postNotificationName:JBOCatalogDidChangeNotification object:self];
        });
    }
}
- (BOOL)isConcealedSpecifier:(PSSpecifier *)specifier {
    for (JBOItem *item in self.catalogItems) if (item.specifier==specifier && item.nativeOwner) return YES;
    return NO;
}
- (void)refresh {
    // No factory, bundle load, controller construction, or plugin preference mutation here.
    [NSNotificationCenter.defaultCenter postNotificationName:JBOCatalogDidChangeNotification object:self];
}
@end
