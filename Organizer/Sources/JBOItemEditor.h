#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class JBOItem;

/// Present inside a UINavigationController. Changes are staged until Save;
/// confirmed whole-item reset is the sole immediate-write operation.
@class JBOStore;
@interface JBOItemEditor : UITableViewController
- (instancetype)initWithItem:(JBOItem *)item store:(JBOStore *)store NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithStyle:(UITableViewStyle)style NS_UNAVAILABLE;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
- (instancetype)init NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
