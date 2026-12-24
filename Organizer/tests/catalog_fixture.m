#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
static const NSInteger PSLinkCell=1;
static NSString *const JBOCatalogDidChangeNotification=@"CatalogChanged";
static NSString *const JBOCatalogNeedsRevalidationNotification=@"CatalogRevalidate";
@interface PSSpecifier : NSObject
@property NSInteger cellType;
@property(copy) NSString *identifier;
@property(copy) NSString *name;
@property Class detailControllerClass;
@property(strong) NSMutableDictionary *properties;
- (id)propertyForKey:(NSString *)key;
- (void)setProperty:(id)value forKey:(NSString *)key;
@end
@implementation PSSpecifier
- (instancetype)init { if ((self=[super init])) { self.cellType=PSLinkCell; self.properties=[NSMutableDictionary dictionary]; self.name=@"row"; } return self; }
- (id)propertyForKey:(NSString *)key { return self.properties[key]; }
- (void)setProperty:(id)value forKey:(NSString *)key { self.properties[key]=value; }
@end
@interface PSListController : NSObject
@property(strong) NSMutableDictionary<NSIndexPath *,PSSpecifier *> *rows;
- (NSIndexPath *)indexPathForSpecifier:(PSSpecifier *)specifier;
- (PSSpecifier *)specifierAtIndexPath:(NSIndexPath *)path;
@end
@implementation PSListController
- (instancetype)init { if ((self=[super init])) self.rows=[NSMutableDictionary dictionary]; return self; }
- (NSIndexPath *)indexPathForSpecifier:(PSSpecifier *)specifier { for (NSIndexPath *p in self.rows) if (self.rows[p]==specifier) return p; return nil; }
- (PSSpecifier *)specifierAtIndexPath:(NSIndexPath *)path { return self.rows[path]; }
@end
@interface JBOItem : NSObject
@property(copy) NSString *key;
@property(copy) NSString *originalName;
@property(strong) PSSpecifier *specifier;
@property(weak) PSListController *nativeOwner;
@property(strong) id originalIcon;
@end
@implementation JBOItem @end
@interface JBOApplicationItem : JBOItem
@property(copy) NSString *appID;
@end
@implementation JBOApplicationItem @end
static BOOL Ready=NO;
@interface LSApplicationProxy : NSObject
@property(copy) NSString *applicationIdentifier;
@property(copy) NSString *applicationType;
@property BOOL isInstalled;
+ (instancetype)applicationProxyForIdentifier:(NSString *)identifier;
@end
@implementation LSApplicationProxy
+ (instancetype)applicationProxyForIdentifier:(NSString *)identifier {
 if (!Ready || ![identifier hasPrefix:@"test."]) return nil;
 LSApplicationProxy *proxy=[self new]; proxy.applicationIdentifier=identifier;
 proxy.applicationType=[identifier isEqual:@"test.system"] ? @"System" : @"User";
 proxy.isInstalled=![identifier isEqual:@"test.uninstalled"]; return proxy;
}
@end
static NSString *JBOString(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static NSString *JBOHash(NSString *value) { return value; } // No identity algorithm replaced, only cryptographic digest stubbed.
static NSString *JBOJBPath(NSString *path) { return path; }
static BOOL JBOIsPreferenceBundlePath(NSString *path) { return [path hasPrefix:@"/Library/PreferenceBundles/"]; }
static NSArray *JBORegistrations(void) { return @[]; } // No disk registration fixture needed.
static NSString *JBORegistrationRelative(NSString *source, NSString *title) { return nil; }
static NSString *JBOBundleName(PSSpecifier *s) { return JBOString([s propertyForKey:@"bundle"]); }
static BOOL JBOIsTweak(PSSpecifier *s,NSSet *registered) { return [[s propertyForKey:@"fixtureTweak"] boolValue]; }
static id JBOReadOriginalIcon(PSSpecifier *s) { return nil; }
static void JBODecorateControlsSpecifier(PSSpecifier *s) { }
static JBOItem *JBOMakeItem(PSSpecifier *s, NSString *identity) {
 if (s.cellType!=PSLinkCell) return nil;
 JBOItem *item=[JBOItem new];item.key=JBOHash(identity);item.specifier=s;item.originalName=s.name;return item;
}
static const void *JBOOriginIdentityKey=&JBOOriginIdentityKey;
/* PRODUCTION_APP */
/* PRODUCTION_CONTROLS */
@interface JBOCatalog : NSObject
@property(copy) NSArray *rootSnapshot;
@property(weak) PSListController *rootOwner;
@property(copy) NSArray<JBOItem *> *catalogItems;
@property BOOL publishScheduled;
@property BOOL observationScheduled;
@property(strong) NSHashTable<PSSpecifier *> *observedSpecifiers;
@property(copy) NSArray<NSDictionary *> *registrationSnapshot;
@property NSUInteger revision;
@property BOOL quietPublish;
+ (instancetype)sharedCatalog;
+ (instancetype)applicationCatalog;
- (NSArray<JBOItem *> *)items;
- (void)publishItems:(NSArray<JBOItem *> *)items;
- (void)publishItems:(NSArray<JBOItem *> *)items notify:(BOOL)notify;
- (BOOL)refreshRootSpecifiersData:(NSArray *)specifiers owner:(PSListController *)owner;
- (void)receiveRootSpecifiers:(NSArray *)specifiers owner:(PSListController *)owner;
- (void)revalidateRootSpecifiers:(NSArray *)specifiers owner:(PSListController *)owner;
- (void)observeNativeSpecifier:(PSSpecifier *)specifier owner:(PSListController *)owner;
- (BOOL)isConcealedSpecifier:(PSSpecifier *)specifier;
@end
/* PRODUCTION_CATALOG */
static NSUInteger Checks=0;
static void C(BOOL ok,NSString *label) { Checks++; if (!ok) { fprintf(stderr,"FAIL %s\n",label.UTF8String); exit(1); } }
static PSSpecifier *Row(NSString *identifier) { PSSpecifier *s=[PSSpecifier new];s.identifier=identifier;s.name=identifier;return s; }
static NSIndexPath *Path(NSUInteger row) { NSUInteger indexes[]={1,row};return [NSIndexPath indexPathWithIndexes:indexes length:2]; }
int main(void) { @autoreleasepool {
 JBOCatalog *catalog=JBOCatalog.sharedCatalog,*apps=JBOCatalog.applicationCatalog;
 PSListController *owner=[PSListController new];
 PSSpecifier *controls=Row(@"JBOOrganizerControls"),*app=Row(@"test.one"),*stock=Row(@"com.apple.settings");
 NSArray *snapshot=@[controls,app,stock];
 owner.rows[Path(0)]=controls;owner.rows[Path(1)]=app;owner.rows[Path(2)]=stock;
 [catalog receiveRootSpecifiers:snapshot owner:owner];
 C(catalog.items.count==1 && catalog.items[0].specifier==controls,@"self controls collected");
 C([catalog isConcealedSpecifier:controls],@"self classified for conditional plugin concealment");
 C(apps.items.count==0,@"LS not ready remains native");
 Ready=YES;
 [catalog receiveRootSpecifiers:snapshot owner:owner];
 C(apps.items.count==0,@"fast path explicitly unchanged");
 [catalog revalidateRootSpecifiers:snapshot owner:owner];
 C(apps.items.count==1 && apps.items[0].specifier==app,@"forced same array LS later ready");
 NSUInteger pluginRevision=catalog.revision,appRevision=apps.revision;
 for (int i=0;i<128;i++) {
  [catalog revalidateRootSpecifiers:snapshot owner:owner];
  C(catalog.revision==pluginRevision && apps.revision==appRevision,@"unchanged revision stable");
 }
 PSSpecifier *lateA=Row(@"test.a"),*lateB=Row(@"test.b"),*stale=Row(@"test.stale");
 owner.rows[Path(3)]=lateA;owner.rows[Path(4)]=lateB;
 [catalog observeNativeSpecifier:lateB owner:owner];
 [catalog observeNativeSpecifier:stale owner:owner];
 [catalog observeNativeSpecifier:lateA owner:owner];
 [catalog observeNativeSpecifier:lateA owner:owner];
 for (int i=0;i<128;i++) {
  [catalog revalidateRootSpecifiers:snapshot owner:owner];
  C(apps.items.count==3,@"only live mapped secondary rows included");
  C(apps.items[0].specifier==app && apps.items[1].specifier==lateA && apps.items[2].specifier==lateB,@"secondary path sorted stable");
  NSUInteger revision=apps.revision;
  [catalog revalidateRootSpecifiers:snapshot owner:owner];
  C(apps.revision==revision,@"secondary order no reload loop");
 }
 [owner.rows removeObjectForKey:Path(3)];
 [catalog revalidateRootSpecifiers:snapshot owner:owner];
 C(apps.items.count==2 && ![apps isConcealedSpecifier:lateA],@"removed late row not concealed");
 PSSpecifier *replacement=Row(@"test.replacement");owner.rows[Path(4)]=replacement;
 [catalog revalidateRootSpecifiers:snapshot owner:owner];
 C(apps.items.count==1 && ![apps isConcealedSpecifier:lateB],@"path reused excludes stale object");
 PSSpecifier *metadata=Row(@"unknown");NSArray *mutating=@[controls,metadata];
 [catalog revalidateRootSpecifiers:mutating owner:owner];C(apps.items.count==0,@"metadata unknown remains native");
 [metadata setProperty:@"test.metadata" forKey:@"appBundleID"];
 [catalog revalidateRootSpecifiers:mutating owner:owner];
 C(apps.items.count==1 && apps.items[0].specifier==metadata,@"same specifier properties later ready");
 PSSpecifier *system=Row(@"test.system"),*uninstalled=Row(@"test.uninstalled"),*duplicate=Row(@"test.metadata");
 [catalog revalidateRootSpecifiers:@[controls,metadata,duplicate,system,uninstalled,stock] owner:owner];
 C(apps.items.count==1,@"duplicate bundle stock system uninstalled excluded");
 PSListController *newOwner=[PSListController new];
 [catalog receiveRootSpecifiers:snapshot owner:newOwner];
 C(catalog.items.count==1 && catalog.items[0].nativeOwner==newOwner,@"new native owner retained weakly");
 C(apps.items.count==1 && apps.items[0].specifier==app && apps.items[0].nativeOwner==newOwner,@"new owner clears observed old rows");
 NSUInteger last=apps.revision;
 [catalog observeNativeSpecifier:lateA owner:owner];
 [catalog revalidateRootSpecifiers:snapshot owner:newOwner];
 C(apps.revision==last,@"wrong owner observations ignored");
 PSSpecifier *alternative=Row(@"other");[alternative setProperty:@"JBOOrganizer" forKey:@"pl_alt_plist_name"];
 [catalog revalidateRootSpecifiers:@[alternative] owner:newOwner];
 C(catalog.items.count==1 && [catalog.items[0].key isEqual:@"controls:com.jiboteng.prefsorganizer"],@"PreferenceLoader overwritten identity still controls");
 alternative.cellType=0;[catalog revalidateRootSpecifiers:@[alternative] owner:newOwner];
 C(catalog.items.count==0,@"nonlink control never collected");
 printf("{\"status\":\"PASS\",\"checks\":%lu,\"stable_revalidations\":384}\n",(unsigned long)Checks);
 } return 0;
}
