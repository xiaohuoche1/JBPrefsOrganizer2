#import <Preferences/PSViewController.h>
#import <objc/message.h>

NS_ASSUME_NONNULL_BEGIN

/// Plain UIKit presentation; never owns Preferences bundle-controller state.
@interface JBOListController : PSViewController
@property(nonatomic) BOOL applications;
@end

/// Called when Preferences becomes active: if the page the user was reading has been
/// torn down (Settings pops its own stack on foreground), walk back to it.
#ifdef __cplusplus
extern "C"
#endif
void JBOResumeAfterForeground(void);
/// Schedule the walk-back shortly after Settings resets its own stack.
void JBOResumeSchedule(void);

NS_ASSUME_NONNULL_END
