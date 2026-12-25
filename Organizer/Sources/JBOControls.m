#import "JBOControls.h"
#import <dispatch/dispatch.h>

NSString *const JBOControlsDidChangeNotification = @"JBOControlsDidChangeNotification";

static NSString *const JBOControlsMasterKey = @"masterEnabled";
static NSString *const JBOControlsPluginsKey = @"pluginsEnabled";
static NSString *const JBOControlsApplicationsKey = @"applicationsEnabled";

static NSString *JBOControlsDefaultPath(void)
{
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                           NSUserDomainMask,
                                                           YES).firstObject;
    return [[support stringByAppendingPathComponent:@"com.jiboteng.prefsorganizer.v2"]
            stringByAppendingPathComponent:@"Controls.plist"];
}

static BOOL JBOControlsReadBoolean(id value)
{
    // Do not coerce strings, fractional values, or arbitrary nonzero numbers.
    if (![value isKindOfClass:[NSNumber class]]) {
        return YES;
    }
    NSNumber *number = (NSNumber *)value;
    if (![number isEqualToNumber:@0] && ![number isEqualToNumber:@1]) {
        return YES;
    }
    return number.boolValue;
}

static NSDictionary *JBODiagRead(void)
{
    NSData *data = [NSData dataWithContentsOfFile:JBODiagPath()];
    id plist = data ? [NSPropertyListSerialization propertyListWithData:data
                                                               options:NSPropertyListImmutable
                                                                format:NULL
                                                                 error:NULL] : nil;
    return [plist isKindOfClass:[NSDictionary class]] ? plist : @{};
}

static void JBODiagWrite(NSDictionary *values)
{
    NSString *path = JBODiagPath();
    [NSFileManager.defaultManager createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                           withIntermediateDirectories:YES attributes:nil error:NULL];
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:(values ?: @{})
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0
                                                               error:NULL];
    if (data) [data writeToFile:path atomically:YES];
}

extern NSString *JBODiagPath(void)
{
    return [[JBOControlsDefaultPath() stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"Diag.plist"];
}

extern NSDictionary *JBODiagValues(void)
{
    return JBODiagRead();
}

extern void JBODiagBumpBoot(void)
{
    NSMutableDictionary *values = [JBODiagRead() mutableCopy] ?: [NSMutableDictionary dictionary];
    values[@"boots"] = @([values[@"boots"] integerValue] + 1);
    values[@"lastBoot"] = [NSDate date];
    JBODiagWrite(values);
}

extern void JBODiagNoteActive(NSInteger depth)
{
    NSMutableDictionary *values = [JBODiagRead() mutableCopy] ?: [NSMutableDictionary dictionary];
    values[@"actives"] = @([values[@"actives"] integerValue] + 1);
    values[@"lastActive"] = [NSDate date];
    values[@"lastDepth"] = @(depth);
    JBODiagWrite(values);
}

extern NSString *JBOLogPath(void)
{
    return [[JBOControlsDefaultPath() stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"Diag.log"];
}

extern NSString *JBOLogText(void)
{
    NSString *text = [NSString stringWithContentsOfFile:JBOLogPath() encoding:NSUTF8StringEncoding error:NULL];
    return text.length ? text : @"（没有日志）";
}

extern void JBOLogLine(NSString *format, ...)
{
    if (format.length == 0) return;
    va_list args;
    va_start(args, format);
    NSString *body = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    static NSDateFormatter *stamp;
    if (!stamp) {
        stamp = [NSDateFormatter new];
        stamp.dateFormat = @"MM-dd HH:mm:ss";
    }
    NSMutableArray<NSString *> *lines = [[JBOLogText() componentsSeparatedByString:@"\n"] mutableCopy] ?: [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:@"%@ %@", [stamp stringFromDate:[NSDate date]], body]];
    // Keep the tail only: enough for one reproduction, bounded on disk.
    if (lines.count > 300) [lines removeObjectsInRange:NSMakeRange(0, lines.count - 300)];
    NSString *path = JBOLogPath();
    [NSFileManager.defaultManager createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                           withIntermediateDirectories:YES attributes:nil error:NULL];
    [[lines componentsJoinedByString:@"\n"] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

@interface JBOControls ()

// Intentionally private; tests may redeclare this selector in a testing category.
// path is the complete plist filename, including its temporary parent directory.
- (instancetype)initWithPath:(NSString *)path;

@end

@implementation JBOControls {
    NSString *_path;
    BOOL _masterEnabled;
    BOOL _pluginsEnabled;
    BOOL _applicationsEnabled;
    NSUInteger _revision;
}

+ (instancetype)sharedControls
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    static JBOControls *controls;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        controls = [[JBOControls alloc] init];
    });
    return controls;
}

- (instancetype)init
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    return [self initWithPath:JBOControlsDefaultPath()];
}

- (instancetype)initWithPath:(NSString *)path
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    NSParameterAssert(path.length > 0);
    self = [super init];
    if (self) {
        _path = [path copy];
        _revision = 1;

        NSData *data = [NSData dataWithContentsOfFile:_path];
        id plist = data ? [NSPropertyListSerialization propertyListWithData:data
                                                                   options:NSPropertyListImmutable
                                                                    format:NULL
                                                                     error:NULL] : nil;
        NSDictionary *values = [plist isKindOfClass:[NSDictionary class]] ? plist : nil;
        _masterEnabled = JBOControlsReadBoolean(values[JBOControlsMasterKey]);
        _pluginsEnabled = JBOControlsReadBoolean(values[JBOControlsPluginsKey]);
        _applicationsEnabled = JBOControlsReadBoolean(values[JBOControlsApplicationsKey]);
    }
    return self;
}

- (BOOL)masterEnabled
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    return _masterEnabled;
}

- (BOOL)pluginsEnabled
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    return _pluginsEnabled;
}

- (BOOL)applicationsEnabled
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    return _applicationsEnabled;
}

- (BOOL)effectivePluginsEnabled
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    return _masterEnabled && _pluginsEnabled;
}

- (BOOL)effectiveApplicationsEnabled
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    return _masterEnabled && _applicationsEnabled;
}

- (NSUInteger)revision
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    return _revision;
}

- (BOOL)enabledForControl:(JBOControlKind)control
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    switch (control) {
        case JBOControlMaster:       return _masterEnabled;
        case JBOControlPlugins:      return _pluginsEnabled;
        case JBOControlApplications: return _applicationsEnabled;
        default:                     return NO;
    }
}

- (BOOL)setEnabled:(BOOL)enabled forControl:(JBOControlKind)control
{
    NSAssert([NSThread isMainThread], @"JBOControls must be used on the main thread");
    enabled = enabled ? YES : NO;
    BOOL master = _masterEnabled;
    BOOL plugins = _pluginsEnabled;
    BOOL applications = _applicationsEnabled;

    switch (control) {
        case JBOControlMaster:       master = enabled;       break;
        case JBOControlPlugins:      plugins = enabled;      break;
        case JBOControlApplications: applications = enabled; break;
        default: return NO;
    }
    if (master == _masterEnabled && plugins == _pluginsEnabled &&
        applications == _applicationsEnabled) {
        return YES;
    }

    NSDictionary *values = @{
        JBOControlsMasterKey: @(master),
        JBOControlsPluginsKey: @(plugins),
        JBOControlsApplicationsKey: @(applications)
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:values
                                                            format:NSPropertyListBinaryFormat_v1_0
                                                           options:0
                                                             error:NULL];
    if (data == nil) {
        return NO;
    }
    NSString *directory = [_path stringByDeletingLastPathComponent];
    if (![[NSFileManager defaultManager] createDirectoryAtPath:directory
                                withIntermediateDirectories:YES
                                                 attributes:nil
                                                      error:NULL]) {
        return NO;
    }
    if (![data writeToFile:_path options:NSDataWritingAtomic error:NULL]) {
        return NO;
    }

    // Commit memory only after the complete snapshot has been replaced on disk.
    // The master switch never overwrites either independent subordinate switch.
    _masterEnabled = master;
    _pluginsEnabled = plugins;
    _applicationsEnabled = applications;
    _revision += 1;
    [[NSNotificationCenter defaultCenter] postNotificationName:JBOControlsDidChangeNotification
                                                      object:self];
    return YES;
}

@end
