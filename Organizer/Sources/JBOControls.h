#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, JBOControlKind) {
    JBOControlMaster = 0,
    JBOControlPlugins = 1,
    JBOControlApplications = 2
};

extern NSString *const JBOControlsDidChangeNotification;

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
