#import <Preferences/PSViewController.h>
#import <objc/message.h>

NS_ASSUME_NONNULL_BEGIN

/// Plain UIKit presentation; never owns Preferences bundle-controller state.
@interface JBOListController : PSViewController
@property(nonatomic) BOOL applications;
@end

#ifdef __cplusplus
extern "C" {
#endif
/// Called when Preferences becomes active: if the page the user was reading has been
/// torn down (Settings pops its own stack on foreground), walk back to it.
void JBOResumeAfterForeground(void);
/// Schedule the walk-back shortly after Settings resets its own stack.
void JBOResumeSchedule(void);
#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
