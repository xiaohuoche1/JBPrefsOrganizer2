#import "JBOEntryEditor.h"
#import "JBOCore.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <ImageIO/ImageIO.h>
#import <dispatch/dispatch.h>
#import <math.h>

static NSString *const JBOEntryDefaultName = @"插件归类";
static const unsigned long long JBOEntryImportByteLimit = 20ULL * 1024ULL * 1024ULL;
static const NSUInteger JBOEntryPNGByteLimit = 512U * 1024U;
static const size_t JBOEntryIconSide = 256;

typedef NS_ENUM(NSInteger, JBOEntryIconChange) {
    JBOEntryIconChangeUnchanged, JBOEntryIconChangeImported, JBOEntryIconChangeDefault
};

static NSString *JBOEntryEditorTrim(NSString *value) {
    return [value isKindOfClass:NSString.class]
        ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

// This is the shipped Settings-header icon, not an individual plugin's icon.
static UIImage *JBOEntryDefaultIcon(void) {
    return [UIImage imageWithContentsOfFile:JBOJBPath(@"/Library/Application Support/JBOOrganizer/icon@3x.png")]
        ?: [UIImage systemImageNamed:@"square.grid.2x2.fill"];
}

// Must run inside the item-provider callback: its URL expires when that returns.
// Only our own UUID temporary copy survives the callback; never remove the original.
static NSURL *JBOEntryCopyBoundedImageFile(NSURL *source, NSString **message) {
    if (!source.isFileURL) { if (message) *message = @"照片提供方没有返回可读取的文件。"; return nil; }
    BOOL scoped = [source startAccessingSecurityScopedResource];
    NSFileManager *files = NSFileManager.defaultManager;
    NSDictionary *attributes = [files attributesOfItemAtPath:source.path error:NULL];
    unsigned long long size = [attributes[NSFileSize] unsignedLongLongValue];
    NSURL *destination = nil;
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular] || size == 0) {
        if (message) *message = @"所选照片文件不可读或为空。";
    } else if (size > JBOEntryImportByteLimit) {
        if (message) *message = @"原图超过 20 MB，请先缩小图片后再导入。";
    } else {
        NSString *name = [NSString stringWithFormat:@"JBOEntryIcon-%@.image", NSUUID.UUID.UUIDString];
        destination = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
        if (![files copyItemAtURL:source toURL:destination error:NULL]) {
            [files removeItemAtURL:destination error:NULL];
            destination = nil;
            if (message) *message = @"未能复制所选照片，请检查临时目录空间后重试。";
        } else {
            NSDictionary *copied = [files attributesOfItemAtPath:destination.path error:NULL];
            unsigned long long copiedSize = [copied[NSFileSize] unsignedLongLongValue];
            if (![copied[NSFileType] isEqualToString:NSFileTypeRegular] || copiedSize == 0 || copiedSize > JBOEntryImportByteLimit) {
                [files removeItemAtURL:destination error:NULL];
                destination = nil;
                if (message) *message = @"照片大小异常或超过 20 MB，原图标没有更改。";
            }
        }
    }
    if (scoped) [source stopAccessingSecurityScopedResource];
    return destination;
}

// ImageIO downsamples the first frame before drawing a bounded, transparent PNG.
// No UIImage is created from the full-resolution provider file.
static NSData *JBOEntryCreateIconPNG(NSURL *url, UIImage **preview, NSString **message) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url,
        (__bridge CFDictionaryRef)@{(id)kCGImageSourceShouldCache: @NO});
    if (!source || CGImageSourceGetCount(source) == 0) {
        if (source) CFRelease(source);
        if (message) *message = @"无法识别这张图片，请选择 JPEG、HEIF 或 PNG 照片。";
        return nil;
    }
    NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
    double width = [properties[(id)kCGImagePropertyPixelWidth] doubleValue];
    double height = [properties[(id)kCGImagePropertyPixelHeight] doubleValue];
    if (!isfinite(width) || !isfinite(height) || width < 1 || height < 1 || width * height > 100000000.0) {
        CFRelease(source);
        if (message) *message = @"图片尺寸异常或超过 1 亿像素，请缩小后再导入。";
        return nil;
    }
    NSDictionary *options = @{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (id)kCGImageSourceThumbnailMaxPixelSize: @(JBOEntryIconSide),
        (id)kCGImageSourceShouldCacheImmediately: @YES
    };
    CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!thumbnail) { if (message) *message = @"图片缩略图生成失败，原图标没有更改。"; return nil; }
    size_t w = CGImageGetWidth(thumbnail), h = CGImageGetHeight(thumbnail);
    if (w == 0 || h == 0 || w > JBOEntryIconSide || h > JBOEntryIconSide) {
        CGImageRelease(thumbnail);
        if (message) *message = @"图片缩略图尺寸异常，原图标没有更改。";
        return nil;
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = space ? CGBitmapContextCreate(NULL, JBOEntryIconSide, JBOEntryIconSide, 8,
        JBOEntryIconSide * 4, space, kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast) : NULL;
    if (space) CGColorSpaceRelease(space);
    if (!context) {
        CGImageRelease(thumbnail);
        if (message) *message = @"没有足够内存生成图标，请稍后重试。";
        return nil;
    }
    CGFloat ratio = MIN((CGFloat)JBOEntryIconSide / w, (CGFloat)JBOEntryIconSide / h);
    CGRect rect = CGRectMake((JBOEntryIconSide - w * ratio) / 2, (JBOEntryIconSide - h * ratio) / 2, w * ratio, h * ratio);
    CGContextClearRect(context, CGRectMake(0, 0, JBOEntryIconSide, JBOEntryIconSide));
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextDrawImage(context, rect, thumbnail);
    CGImageRelease(thumbnail);
    CGImageRef icon = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    if (!icon) { if (message) *message = @"图标生成失败，请重试。"; return nil; }
    NSMutableData *data = [NSMutableData data];
    NSString *pngType = UTTypePNG.identifier ?: @"public.png";
    CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,
        (__bridge CFStringRef)pngType, 1, NULL);
    BOOL success = NO;
    if (destination) {
        CGImageDestinationAddImage(destination, icon, NULL);
        success = CGImageDestinationFinalize(destination);
        CFRelease(destination);
    }
    if (!success || data.length == 0 || data.length > JBOEntryPNGByteLimit) {
        CGImageRelease(icon);
        if (message) *message = success ? @"生成的 PNG 超过 512 KB，原图标没有更改。" : @"PNG 图标编码失败，原图标没有更改。";
        return nil;
    }
    if (preview) *preview = [UIImage imageWithCGImage:icon scale:1 orientation:UIImageOrientationUp];
    CGImageRelease(icon);
    return [data copy];
}

@interface JBOEntryEditor () <UITextFieldDelegate, PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate>
@property (nonatomic, strong) JBOStore *jboStore;
@property (nonatomic, copy) NSString *jboLoadedName;
@property (nonatomic) BOOL jboLoadedHidden;
@property (nonatomic, strong) UITextField *jboNameField;
@property (nonatomic, strong) UISwitch *jboHiddenSwitch;
@property (nonatomic, strong) UIImageView *jboIconView;
@property (nonatomic, strong) UIImage *jboPreviewIcon;
@property (nonatomic, copy) NSData *jboImportedPNG;
@property (nonatomic) JBOEntryIconChange jboIconChange;
@property (nonatomic, weak) UITableViewCell *jboPreviewCell;
@property (nonatomic, strong) UIActivityIndicatorView *jboSpinner;
@property (nonatomic, strong) UIBarButtonItem *jboSaveButton;
@property (nonatomic, strong) UIBarButtonItem *jboCancelButton;
@property (nonatomic, weak) PHPickerViewController *jboPicker;
@property (nonatomic, strong) NSItemProvider *jboProvider;
@property (nonatomic, strong) NSProgress *jboImportProgress;
@property (nonatomic, copy) NSString *jboPendingError;
@property (nonatomic) BOOL jboPicking;
@property (nonatomic) BOOL jboBusy;
@property (nonatomic) BOOL jboSaving;
@property (nonatomic) BOOL jboDismissing;
@property (nonatomic) NSUInteger jboImportGeneration;
@end

@implementation JBOEntryEditor

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _jboStore = [JBOStore sharedStore];
        NSString *name = JBOEntryEditorTrim([_jboStore entryDisplayName]);
        _jboLoadedName = name.length ? name : JBOEntryDefaultName;
        _jboLoadedHidden = [_jboStore entryIconHidden];
        // entryIcon intentionally returns the image even when its visibility is off.
        _jboPreviewIcon = [_jboStore entryIcon] ?: JBOEntryDefaultIcon();
    }
    return self;
}

- (void)dealloc { [_jboImportProgress cancel]; }

- (NSString *)jboEffectiveDraftName {
    NSString *name = JBOEntryEditorTrim(self.jboNameField.text);
    return name.length ? name : JBOEntryDefaultName;
}

- (BOOL)jboHasChanges {
    return ![[self jboEffectiveDraftName] isEqualToString:self.jboLoadedName] ||
        self.jboIconChange != JBOEntryIconChangeUnchanged || self.jboHiddenSwitch.isOn != self.jboLoadedHidden;
}

- (BOOL)jboLocked { return self.jboPicking || self.jboBusy || self.jboSaving || self.jboDismissing; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"入口名称与图标";
    self.jboCancelButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
        target:self action:@selector(jboCancel)];
    self.jboSaveButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSave
        target:self action:@selector(jboSave)];
    self.navigationItem.leftBarButtonItem = self.jboCancelButton;
    self.navigationItem.rightBarButtonItem = self.jboSaveButton;
    self.jboNameField = [[UITextField alloc] init];
    self.jboNameField.delegate = self;
    self.jboNameField.text = self.jboLoadedName;
    self.jboNameField.placeholder = JBOEntryDefaultName;
    self.jboNameField.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.jboNameField.adjustsFontForContentSizeCategory = YES;
    self.jboNameField.accessibilityLabel = @"设置顶部入口名称";
    self.jboNameField.accessibilityHint = @"留空恢复插件归类；保存后生效";
    self.jboNameField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.jboNameField.returnKeyType = UIReturnKeyDone;
    self.jboNameField.autocorrectionType = UITextAutocorrectionTypeNo;
    [self.jboNameField addTarget:self action:@selector(jboDraftChanged) forControlEvents:UIControlEventEditingChanged];
    self.jboHiddenSwitch = [[UISwitch alloc] init];
    self.jboHiddenSwitch.on = self.jboLoadedHidden;
    self.jboHiddenSwitch.accessibilityLabel = @"隐藏入口图标";
    self.jboHiddenSwitch.accessibilityHint = @"仅隐藏图标，不隐藏入口文字与按钮";
    [self.jboHiddenSwitch addTarget:self action:@selector(jboDraftChanged) forControlEvents:UIControlEventValueChanged];
    self.jboIconView = [[UIImageView alloc] initWithImage:self.jboPreviewIcon];
    self.jboIconView.frame = CGRectMake(0, 0, 44, 44);
    self.jboIconView.contentMode = UIViewContentModeScaleAspectFit;
    self.jboIconView.tintColor = UIColor.systemIndigoColor;
    self.jboIconView.layer.cornerRadius = 9;
    self.jboIconView.clipsToBounds = YES;
    self.jboIconView.isAccessibilityElement = YES;
    self.jboIconView.accessibilityLabel = @"入口图标预览";
    self.jboSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.jboSpinner.hidesWhenStopped = YES;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self jboDraftChanged];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.navigationController.presentationController.delegate = self;
    self.presentationController.delegate = self;
    [self jboPresentPendingError];
}

- (void)jboInvalidateImport {
    self.jboImportGeneration++;
    [self.jboImportProgress cancel];
    self.jboImportProgress = nil;
    self.jboProvider = nil;
    self.jboPicker = nil;
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed || self.isMovingFromParentViewController) {
        self.jboDismissing = YES;
        [self jboInvalidateImport];
    }
}

- (void)jboUpdatePreview {
    UITableViewCell *cell = self.jboPreviewCell;
    if (!cell) return;
    cell.textLabel.text = [self jboEffectiveDraftName];
    if (self.jboHiddenSwitch.isOn) {
        cell.detailTextLabel.text = @"图标已隐藏；入口文字和按钮仍保留";
        cell.accessoryView = nil;
    } else {
        cell.detailTextLabel.text = [self jboHasChanges] ? @"入口外观预览（待保存）" : @"当前入口外观";
        self.jboIconView.image = self.jboPreviewIcon;
        cell.accessoryView = self.jboIconView;
    }
    [cell setNeedsLayout];
}

- (void)jboConfigureActionCell:(UITableViewCell *)cell atIndexPath:(NSIndexPath *)path {
    BOOL locked = [self jboLocked];
    if (path.section == 1) {
        cell.textLabel.text = self.jboBusy ? @"正在处理图片…" : (self.jboPicking ? @"正在选择照片…" : @"从照片选择图标…");
        cell.accessoryView = self.jboBusy ? self.jboSpinner : nil;
    } else {
        cell.textLabel.text = @[@"恢复默认名称…", @"恢复默认图标…", @"恢复此入口全部外观…"][(NSUInteger)path.row];
    }
    cell.textLabel.textColor = locked ? UIColor.tertiaryLabelColor :
        (path.section == 2 && path.row == 2 ? UIColor.systemRedColor : self.view.tintColor);
    cell.selectionStyle = locked ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
    cell.userInteractionEnabled = !locked;
    cell.accessibilityTraits = UIAccessibilityTraitButton | (locked ? UIAccessibilityTraitNotEnabled : 0);
}

- (void)jboDraftChanged {
    BOOL locked = [self jboLocked];
    self.jboSaveButton.enabled = !locked;
    self.jboCancelButton.enabled = !self.jboPicking && !self.jboSaving && !self.jboDismissing;
    self.jboNameField.enabled = !locked;
    self.jboHiddenSwitch.enabled = !locked;
    self.modalInPresentation = locked || [self jboHasChanges];
    self.navigationController.modalInPresentation = self.modalInPresentation;
    if (self.jboBusy) [self.jboSpinner startAnimating]; else [self.jboSpinner stopAnimating];
    [self jboUpdatePreview];
    // Do not reload the name cell while typing (including marked-text composition).
    for (NSIndexPath *path in self.tableView.indexPathsForVisibleRows) {
        if ((path.section == 1 && path.row == 2) || path.section == 2)
            [self jboConfigureActionCell:[self.tableView cellForRowAtIndexPath:path] atIndexPath:path];
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 1 : 3;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"入口名称" : (section == 1 ? @"入口预览与图标" : @"恢复默认（仅暂存）");
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"只修改系统「设置」首页顶部的「插件归类」入口，不修改包管理器中的 Name，也不修改其他插件名称。名称会去除首尾空白，最多 80 个 UTF-16 单元；留空恢复「插件归类」。";
    if (section == 1) return @"「隐藏入口图标」只隐藏图标，保留入口文字与可点击按钮，并回收图标占用的间距；不会隐藏整个入口，也不会删除已选图标。隐藏时仍可从照片选图，成功导入会自动显示图标。\n系统照片选择器仅选取单张图片，无需读取整个相册。原图最多 20 MB、1 亿像素；按方向缩略为 256 × 256 PNG（最多 512 KB）。取消选图不改变草稿。";
    return @"恢复操作均先确认、后暂存；只有点右上角「保存」才会一次性提交名称、图标及隐藏状态。「恢复默认图标」保留当前隐藏开关；「恢复此入口全部外观」恢复默认名称、默认图标并显示图标。取消或放弃编辑不改已保存设置，不影响收藏、排序、其他插件或包管理器信息。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    BOOL preview = path.section == 1 && path.row == 0;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:preview ? UITableViewCellStyleSubtitle : UITableViewCellStyleDefault
        reuseIdentifier:nil];
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.numberOfLines = 0;
    if (path.section == 0) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        self.jboNameField.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.contentView addSubview:self.jboNameField];
        [NSLayoutConstraint activateConstraints:@[
            [self.jboNameField.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],
            [self.jboNameField.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor],
            [self.jboNameField.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:14],
            [self.jboNameField.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-14],
            [self.jboNameField.heightAnchor constraintGreaterThanOrEqualToConstant:24]
        ]];
    } else if (preview) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
        cell.detailTextLabel.numberOfLines = 0;
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        [cell.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:72].active = YES;
        self.jboPreviewCell = cell;
        [self jboUpdatePreview];
    } else if (path.section == 1 && path.row == 1) {
        cell.textLabel.text = @"隐藏入口图标";
        cell.accessoryView = self.jboHiddenSwitch;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        [self jboConfigureActionCell:cell atIndexPath:path];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if ([self jboLocked]) return;
    if (path.section == 1 && path.row == 2) { [self jboChooseIcon]; return; }
    if (path.section == 2) [self jboConfirmReset:(NSUInteger)path.row];
}

- (BOOL)textFieldShouldReturn:(UITextField *)field { [field resignFirstResponder]; return YES; }

- (void)jboReportError:(NSString *)message {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        JBOEntryEditor *host = weakSelf;
        if (!host || host.jboDismissing) return;
        host.jboPendingError = message;
        [host jboPresentPendingError];
    });
}

- (void)jboPresentPendingError {
    if (!self.jboPendingError.length || self.jboDismissing || !self.viewIfLoaded.window ||
        self.jboPicking || self.presentedViewController || self.navigationController.presentedViewController) return;
    NSString *message = self.jboPendingError;
    self.jboPendingError = nil;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"操作未完成" message:message
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)jboDismissEditor {
    self.jboDismissing = YES;
    [self jboInvalidateImport];
    [self jboDraftChanged];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)jboCancel {
    if (self.jboPicking || self.jboSaving || self.jboDismissing || self.presentedViewController) return;
    // A cloud/provider load may never complete: Cancel must always remain usable.
    if (self.jboBusy) { self.jboBusy = NO; [self jboInvalidateImport]; [self jboDraftChanged]; }
    [self.view endEditing:YES];
    if (![self jboHasChanges]) { [self jboDismissEditor]; return; }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"放弃未保存的修改？"
        message:@"此入口已保存的名称、图标及隐藏状态保持不变，包括尚未保存的恢复操作。"
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"继续编辑" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"放弃修改" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [weakSelf jboDismissEditor];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (BOOL)presentationControllerShouldDismiss:(UIPresentationController *)controller {
    if (controller.presentedViewController == self.jboPicker) return YES;
    return ![self jboLocked] && ![self jboHasChanges];
}

- (void)presentationControllerDidAttemptToDismiss:(UIPresentationController *)controller {
    if (controller.presentedViewController != self.jboPicker) [self jboCancel];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)controller {
    if (controller.presentedViewController == self.jboPicker) {
        // A swipe-dismissed system picker is the same no-side-effect cancellation
        // as its Cancel button, even if PHPicker does not deliver an empty result.
        self.jboPicking = NO;
        self.jboBusy = NO;
        [self jboInvalidateImport];
        [self jboDraftChanged];
        [self jboPresentPendingError];
        return;
    }
    self.jboDismissing = YES;
    [self jboInvalidateImport];
}

- (void)jboSave {
    if ([self jboLocked] || self.presentedViewController) return;
    [self.view endEditing:YES];
    NSString *name = JBOEntryEditorTrim(self.jboNameField.text);
    // NSString.length is the same UTF-16 limit as the existing item editor/store.
    if (name.length > 80) { [self jboReportError:@"入口名称最多 80 个 UTF-16 单元，请缩短后保存。"]; return; }
    if (self.jboImportedPNG.length > JBOEntryPNGByteLimit ||
        (self.jboIconChange == JBOEntryIconChangeImported && !self.jboImportedPNG.length)) {
        [self jboReportError:@"暂存图标无效或超过 512 KB，请重新选择照片后保存。"];
        return;
    }
    if ([name isEqualToString:JBOEntryDefaultName]) name = @"";
    self.jboSaving = YES;
    [self jboDraftChanged];
    // This is the only store mutation in this controller. No reset commits early.
    BOOL ok = [self.jboStore saveEntryName:name iconData:self.jboImportedPNG
        updateIcon:self.jboIconChange != JBOEntryIconChangeUnchanged hidden:self.jboHiddenSwitch.isOn];
    if (ok) { [self jboDismissEditor]; return; }
    self.jboSaving = NO;
    [self jboDraftChanged];
    [self jboReportError:@"修改未能保存，已保存的入口名称、图标和隐藏状态均保持不变。草稿仍保留，请检查存储空间或目录权限后重试。"];
}

- (void)jboConfirmReset:(NSUInteger)kind {
    if (kind > 2 || [self jboLocked] || self.presentedViewController) return;
    [self.view endEditing:YES];
    NSArray<NSString *> *titles = @[@"恢复默认名称？", @"恢复默认图标？", @"恢复此入口全部外观？"];
    NSArray<NSString *> *messages = @[
        @"将入口名称暂存为「插件归类」，图标与隐藏状态不变。只有点「保存」才会写入。",
        @"将此入口的图标暂存为默认图标，名称与隐藏开关不变。只有点「保存」才会写入。",
        @"将此入口暂存为默认名称「插件归类」、默认图标并显示图标，不影响其他插件、收藏或排序。只有点「保存」才会写入。"
    ];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:titles[kind] message:messages[kind]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"暂存恢复" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        JBOEntryEditor *host = weakSelf;
        if (!host || [host jboLocked]) return;
        host.jboImportGeneration++;
        if (kind == 0 || kind == 2) host.jboNameField.text = @"";
        if (kind == 1 || kind == 2) {
            host.jboImportedPNG = nil;
            host.jboIconChange = JBOEntryIconChangeDefault;
            host.jboPreviewIcon = JBOEntryDefaultIcon();
            host.jboIconView.image = host.jboPreviewIcon;
        }
        if (kind == 2) host.jboHiddenSwitch.on = NO;
        [host jboDraftChanged];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)jboChooseIcon {
    if ([self jboLocked] || self.presentedViewController || !self.viewIfLoaded.window) return;
    [self.view endEditing:YES];
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = PHPickerFilter.imagesFilter;
    configuration.selectionLimit = 1;
    configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self;
    self.jboImportGeneration++;
    self.jboPicking = YES;
    self.jboPicker = picker;
    [self jboDraftChanged];
    [self presentViewController:picker animated:YES completion:nil];
    picker.presentationController.delegate = self;
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    if (picker != self.jboPicker || self.jboDismissing) {
        [picker dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    NSItemProvider *provider = results.firstObject.itemProvider;
    NSString *type = UTTypeImage.identifier ?: @"public.image";
    BOOL supported = provider && [provider hasItemConformingToTypeIdentifier:type];
    NSUInteger generation = self.jboImportGeneration;
    self.jboBusy = provider != nil;
    [self jboDraftChanged];
    __weak typeof(self) weakSelf = self;
    // Wait until dismissal finishes before reporting errors or enabling Save again.
    [picker dismissViewControllerAnimated:YES completion:^{
        JBOEntryEditor *host = weakSelf;
        if (!host || host.jboDismissing || generation != host.jboImportGeneration) return;
        host.jboPicking = NO;
        host.jboPicker = nil;
        if (!provider) {
            host.jboBusy = NO;
            [host jboDraftChanged];
            return; // Cancel never changes name, staged image, or hidden state.
        }
        if (!supported) {
            host.jboBusy = NO;
            [host jboDraftChanged];
            [host jboReportError:@"所选内容不是可读取的图片，暂存图标和隐藏状态没有更改。"];
            return;
        }
        [host jboBeginImport:provider type:type generation:generation];
    }];
}

- (void)jboBeginImport:(NSItemProvider *)provider type:(NSString *)type generation:(NSUInteger)generation {
    self.jboProvider = provider;
    self.jboBusy = YES;
    [self jboDraftChanged];
    __weak typeof(self) weakSelf = self;
    self.jboImportProgress = [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *error) {
        @autoreleasepool {
            NSString *copyError = nil;
            NSURL *copyURL = nil;
            if (error || !url) copyError = @"读取所选照片失败，暂存图标和隐藏状态没有更改。";
            else copyURL = JBOEntryCopyBoundedImageFile(url, &copyError);
            // The owned copy is made ABOVE, while the provider URL is still valid.
            // Decode/encode off-main; cleanup does not depend on the editor surviving.
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                @autoreleasepool {
                    NSString *message = copyError;
                    UIImage *preview = nil;
                    NSData *png = nil;
                    if (copyURL) {
                        @try { png = JBOEntryCreateIconPNG(copyURL, &preview, &message); }
                        @finally { [NSFileManager.defaultManager removeItemAtURL:copyURL error:NULL]; }
                    }
                    dispatch_async(dispatch_get_main_queue(), ^{
                        JBOEntryEditor *host = weakSelf;
                        if (!host || host.jboDismissing || generation != host.jboImportGeneration) return;
                        host.jboBusy = NO;
                        host.jboImportProgress = nil;
                        host.jboProvider = nil;
                        BOOL valid = png.length > 0 && png.length <= JBOEntryPNGByteLimit && preview != nil;
                        if (valid) {
                            host.jboImportedPNG = png;
                            host.jboPreviewIcon = preview;
                            host.jboIconView.image = preview;
                            host.jboIconChange = JBOEntryIconChangeImported;
                            // Explicit import makes the new icon usable; later hide/show
                            // toggles only visibility and never drop this staged PNG.
                            host.jboHiddenSwitch.on = NO;
                        }
                        [host jboDraftChanged];
                        if (!valid) [host jboReportError:message ?: @"图片导入失败，暂存图标和隐藏状态没有更改。"];
                    });
                }
            });
        }
    }];
}
@end
