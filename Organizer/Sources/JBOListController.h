#import <Preferences/PSViewController.h>

NS_ASSUME_NONNULL_BEGIN

/// Plain UIKit presentation; never owns Preferences bundle-controller state.
@interface JBOListController : PSViewController
@property(nonatomic) BOOL applications;
@end

NS_ASSUME_NONNULL_END
