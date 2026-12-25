#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSString *const JBOCatalogDidChangeNotification;
FOUNDATION_EXPORT NSString *const JBOCatalogNeedsRevalidationNotification;
FOUNDATION_EXPORT NSString *const JBOStoreDidChangeNotification;
FOUNDATION_EXPORT NSString *JBOJBPath(NSString *absolutePath);
FOUNDATION_EXPORT BOOL JBOIsControlsSpecifier(PSSpecifier *specifier);

@interface JBOItem : NSObject
@property(nonatomic, copy) NSString *key;
@property(nonatomic, copy) NSString *originalName;
@property(nonatomic, strong) PSSpecifier *specifier;
@property(nonatomic, weak, nullable) PSListController *nativeOwner;
@property(nonatomic, strong, nullable) UIImage *originalIcon;
@end

@interface JBOCatalog : NSObject
+ (instancetype)sharedCatalog;
+ (instancetype)applicationCatalog;
- (NSArray<JBOItem *> *)items;
// Records origin identity without altering the returned native array.
- (NSArray *)captureNativeSpecifiers:(NSArray *)specifiers entry:(NSDictionary *)entry
                         sourcePath:(NSString *)source title:(NSString *)title owner:(PSListController *)owner;
- (void)receiveRootSpecifiers:(NSArray *)specifiers owner:(PSListController *)owner;
// Force identity revalidation even when native array/object identities did not change.
- (void)revalidateRootSpecifiers:(NSArray *)specifiers owner:(PSListController *)owner;
// Data-only refresh: rebuilds the catalog from the native array and never asks a UIKit
// layer to rebuild. Returns YES only when the grouped membership actually changed, the
// single case that still needs a re-render.
- (BOOL)refreshRootSpecifiersData:(NSArray *)specifiers owner:(PSListController *)owner;
// Delegate-safe observation only; classification and reload happen asynchronously.
- (void)observeNativeSpecifier:(PSSpecifier *)specifier owner:(PSListController *)owner;
@property(nonatomic, readonly) NSUInteger revision;
/// NO until the first root specifier pass has been classified.
- (BOOL)hasRootSnapshot;
- (BOOL)isConcealedSpecifier:(PSSpecifier *)specifier;
- (void)refresh;
@end

@interface JBOStore : NSObject
+ (instancetype)sharedStore;
+ (instancetype)applicationStore;
- (UIImage *)defaultEntryIcon;
- (NSString *)defaultEntryName;
- (NSArray<NSString *> *)favoriteKeys;
- (BOOL)isFavorite:(NSString *)key;
- (BOOL)setFavorite:(BOOL)favorite forKey:(NSString *)key;
- (NSArray<JBOItem *> *)orderedItems:(NSArray<JBOItem *> *)items favoritesOnly:(BOOL)favoritesOnly;
- (BOOL)saveOrder:(NSArray<NSString *> *)keys favoritesOnly:(BOOL)favoritesOnly;
- (NSString *)displayNameForItem:(JBOItem *)item;
- (UIImage *)iconForItem:(JBOItem *)item;
- (BOOL)setCustomName:(nullable NSString *)name forKey:(NSString *)key;
- (BOOL)setIconData:(nullable NSData *)data forKey:(NSString *)key;
- (BOOL)saveName:(nullable NSString *)name favorite:(BOOL)favorite iconData:(nullable NSData *)data updateIcon:(BOOL)updateIcon forKey:(NSString *)key;
- (BOOL)resetItem:(NSString *)key;
- (BOOL)resetAll;
// Settings top entrance appearance; independent from each plugin's display overrides.
- (NSString *)entryDisplayName;
- (UIImage *)entryIcon;
- (BOOL)entryIconHidden;
- (BOOL)saveEntryName:(nullable NSString *)name iconData:(nullable NSData *)data updateIcon:(BOOL)updateIcon hidden:(BOOL)hidden;
- (BOOL)resetEntryAppearance;
@end
NS_ASSUME_NONNULL_END
