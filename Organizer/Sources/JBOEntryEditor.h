#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Present inside a modal UINavigationController. All edits and confirmed resets
/// are staged; only Save writes the Settings top entry's appearance to JBOStore.
@class JBOStore;
@interface JBOEntryEditor : UITableViewController
- (instancetype)initWithStore:(JBOStore *)store NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithStyle:(UITableViewStyle)style NS_UNAVAILABLE;
- (instancetype)initWithNibName:(nullable NSString *)nibNameOrNil bundle:(nullable NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
