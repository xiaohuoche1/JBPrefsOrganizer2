#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSTableCell.h>

NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSString *const JBOCatalogDidChangeNotification;
FOUNDATION_EXPORT NSString *const JBOStoreDidChangeNotification;
FOUNDATION_EXPORT PSSpecifier * _Nullable JBOCloneLinkSpecifier(PSSpecifier *source);
FOUNDATION_EXPORT NSString *JBOJBPath(NSString *absolutePath);

@interface JBOItem : NSObject
@property(nonatomic, copy) NSString *key;
@property(nonatomic, copy) NSString *originalName;
@property(nonatomic, strong) PSSpecifier *specifier;
@property(nonatomic, strong, nullable) UIImage *originalIcon;
@end

@interface JBOCatalog : NSObject
+ (instancetype)sharedCatalog;
- (NSArray<JBOItem *> *)items;
- (void)receiveRootSpecifiers:(NSArray *)specifiers;
- (void)refreshForController:(PSListController *)controller;
- (void)refresh;
@end

@interface JBOStore : NSObject
+ (instancetype)sharedStore;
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
@end
NS_ASSUME_NONNULL_END
