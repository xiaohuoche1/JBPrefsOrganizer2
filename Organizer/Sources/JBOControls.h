#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, JBOControlKind) {
    JBOControlMaster = 0,
    JBOControlPlugins = 1,
    JBOControlApplications = 2
};

extern NSString *const JBOControlsDidChangeNotification;

/// Diagnostics next to Controls.plist: how often the Settings process started and
/// what the navigation stack looked like when it came back to the foreground.
#ifdef __cplusplus
extern "C" {
#endif
extern NSString *JBODiagPath(void);
extern NSDictionary *JBODiagValues(void);
extern void JBODiagBumpBoot(void);
extern void JBODiagNoteActive(NSInteger depth);
extern NSString *JBOLogPath(void);
extern NSString *JBOLogText(void);
extern void JBOLogLine(NSString *format, ...) NS_FORMAT_FUNCTION(1,2);
#ifdef __cplusplus
}
#endif

/// Main-thread-only, independently persisted switches. Revision starts at 1.
@interface JBOControls : NSObject

+ (instancetype)sharedControls;

@property (nonatomic, readonly) BOOL masterEnabled;
@property (nonatomic, readonly) BOOL pluginsEnabled;
@property (nonatomic, readonly) BOOL applicationsEnabled;
@property (nonatomic, readonly) BOOL effectivePluginsEnabled;
@property (nonatomic, readonly) BOOL effectiveApplicationsEnabled;
@property (nonatomic, readonly) NSUInteger revision;

/// Returns the stored switch, not its master-gated effective value.
/// An invalid control returns NO.
- (BOOL)enabledForControl:(JBOControlKind)control;

/// Commits to disk before changing memory and posting a synchronous notification.
/// An unchanged value returns YES without writing or notifying.
- (BOOL)setEnabled:(BOOL)enabled forControl:(JBOControlKind)control;

@end

NS_ASSUME_NONNULL_END
