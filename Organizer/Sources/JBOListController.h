#import <Preferences/PSViewController.h>

NS_ASSUME_NONNULL_BEGIN

/// Plain UIKit presentation; never owns Preferences bundle-controller state.
@interface JBOListController : PSViewController
@property(nonatomic) BOOL applications;
/// One long-lived page per category. Building the glass header and the first batch of
/// rows costs real time, so it is done while Settings is idle instead of inside the
/// tap that starts the push transition.
+ (instancetype)sharedPageForApplications:(BOOL)applications;
+ (void)jboScheduleWarmUpForSize:(CGSize)size;
- (void)jboWarmWithSize:(CGSize)size;
- (void)jboResetForPresentation;
@end

NS_ASSUME_NONNULL_END
