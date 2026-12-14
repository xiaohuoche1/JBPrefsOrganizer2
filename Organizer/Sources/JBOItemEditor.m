#import "JBOItemEditor.h"
#import "JBOCore.h"
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <ImageIO/ImageIO.h>
#import <math.h>

static const unsigned long long JBOImportByteLimit = 20ULL * 1024ULL * 1024ULL;
static const size_t JBOIconSide = 256;

typedef NS_ENUM(NSInteger, JBOIconChange) {
    JBOIconChangeUnchanged, JBOIconChangeImported, JBOIconChangeDefault
};

static NSString *JBOEditorTrim(NSString *value) {
    return [value isKindOfClass:NSString.class]
        ? [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

static void JBOEditorReportError(UIViewController *host, NSString *message) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!host || !host.viewIfLoaded.window) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"操作未完成" message:message
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        if ([host.presentedViewController isKindOfClass:UIAlertController.class]) {
            [host dismissViewControllerAnimated:YES completion:^{ [host presentViewController:alert animated:YES completion:nil]; }];
        } else {
            [host presentViewController:alert animated:YES completion:nil];
        }
    });
}

/// Called inside the item-provider callback, while its temporary URL is still valid.
/// Copy, never retain the provider URL for later use. Both pre/post-copy sizes are checked.
static NSURL *JBOCopyBoundedImageFile(NSURL *source, NSString **message) {
    if (!source.isFileURL) { if (message) *message = @"照片提供方没有返回可读取的文件。"; return nil; }
    BOOL scoped = [source startAccessingSecurityScopedResource];
    NSFileManager *files = NSFileManager.defaultManager;
    NSDictionary *attributes = [files attributesOfItemAtPath:source.path error:NULL];
    unsigned long long size = [attributes[NSFileSize] unsignedLongLongValue];
    NSURL *destination = nil;
    if (![attributes[NSFileType] isEqualToString:NSFileTypeRegular] || size == 0) {
        if (message) *message = @"所选照片文件不可读或为空。";
    } else if (size > JBOImportByteLimit) {
        if (message) *message = @"原图超过 20 MB，请先缩小图片后再导入。";
    } else {
        NSString *name = [NSString stringWithFormat:@"JBOIcon-%@.image", NSUUID.UUID.UUIDString];
        destination = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
        if (![files copyItemAtURL:source toURL:destination error:NULL]) {
            [files removeItemAtURL:destination error:NULL];
            destination = nil;
            if (message) *message = @"未能复制所选照片，请检查临时目录空间后重试。";
        } else {
            NSDictionary *copied = [files attributesOfItemAtPath:destination.path error:NULL];
            unsigned long long copiedSize = [copied[NSFileSize] unsignedLongLongValue];
            if (!copied || copiedSize == 0 || copiedSize > JBOImportByteLimit) {
                [files removeItemAtURL:destination error:NULL];
                destination = nil;
                if (message) *message = @"照片大小异常或超过 20 MB，原图没有更改。";
            }
        }
    }
    if (scoped) [source stopAccessingSecurityScopedResource];
    return destination;
}

/// ImageIO downsamples before any bitmap is drawn; the only allocated output is 256x256.
/// The orientation-correct thumbnail is aspect-fit on a transparent PNG canvas.
static NSData *JBOCreateIconPNG(NSURL *url, UIImage **preview, NSString **message) {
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
        (id)kCGImageSourceThumbnailMaxPixelSize: @(JBOIconSide),
        (id)kCGImageSourceShouldCacheImmediately: @YES
    };
    CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!thumbnail) { if (message) *message = @"图片缩略图生成失败，原图没有更改。"; return nil; }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, JBOIconSide, JBOIconSide, 8, JBOIconSide * 4,
        space, kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) {
        CGImageRelease(thumbnail);
        if (message) *message = @"没有足够内存生成图标，请稍后重试。";
        return nil;
    }
    CGFloat w = CGImageGetWidth(thumbnail), h = CGImageGetHeight(thumbnail);
    CGFloat ratio = MIN((CGFloat)JBOIconSide / MAX(w, 1), (CGFloat)JBOIconSide / MAX(h, 1));
    CGRect rect = CGRectMake((JBOIconSide - w * ratio) / 2, (JBOIconSide - h * ratio) / 2, w * ratio, h * ratio);
    CGContextClearRect(context, CGRectMake(0, 0, JBOIconSide, JBOIconSide));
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
    if (success && preview) *preview = [UIImage imageWithCGImage:icon scale:1 orientation:UIImageOrientationUp];
    CGImageRelease(icon);
    if (!success) { if (message) *message = @"PNG 图标编码失败，原图没有更改。"; return nil; }
    return data;
}

@interface JBOItemEditor () <UITextFieldDelegate, PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate>
@property(nonatomic,strong) JBOStore *jboStore;
@property (nonatomic, strong) JBOItem *jboItem;
@property (nonatomic, strong) UITextField *jboNameField;
@property (nonatomic, strong) UISwitch *jboFavoriteSwitch;
@property (nonatomic, strong) UIImageView *jboIconView;
@property (nonatomic, strong) UIActivityIndicatorView *jboSpinner;
@property (nonatomic, strong) UIBarButtonItem *jboSaveButton;
@property (nonatomic, copy) NSString *jboLoadedName;
@property (nonatomic) BOOL jboLoadedFavorite;
@property (nonatomic, strong) UIImage *jboPreviewIcon;
@property (nonatomic, strong) NSData *jboImportedPNG;
@property (nonatomic) JBOIconChange jboIconChange;
@property (nonatomic) BOOL jboBusy;
@property (nonatomic) BOOL jboSaving;
@property (nonatomic) NSUInteger jboImportGeneration;
@property (nonatomic, strong) NSItemProvider *jboProvider;
@end

@implementation JBOItemEditor

- (instancetype)initWithItem:(JBOItem *)item store:(JBOStore *)store {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _jboItem = item;
        _jboStore = store;
        _jboLoadedName = JBOEditorTrim([self.jboStore displayNameForItem:item]);
        _jboLoadedFavorite = [self.jboStore isFavorite:item.key];
        _jboPreviewIcon = [self.jboStore iconForItem:item];
    }
    return self;
}

- (NSString *)jboOriginalName {
    NSString *name = JBOEditorTrim(self.jboItem.originalName);
    if (!name.length) name = JBOEditorTrim(self.jboItem.specifier.name);
    return name.length ? name : self.jboItem.key;
}

- (NSString *)jboEffectiveDraftName {
    NSString *name = JBOEditorTrim(self.jboNameField.text);
    return name.length ? name : [self jboOriginalName];
}

- (BOOL)jboNameIsDirty {
    return ![[self jboEffectiveDraftName] isEqualToString:self.jboLoadedName.length ? self.jboLoadedName : [self jboOriginalName]];
}

- (BOOL)jboHasChanges {
    return [self jboNameIsDirty] || self.jboIconChange != JBOIconChangeUnchanged ||
        self.jboFavoriteSwitch.isOn != self.jboLoadedFavorite;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"名称与图标";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
        target:self action:@selector(jboCancel)];
    self.jboSaveButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSave
        target:self action:@selector(jboSave)];
    self.navigationItem.rightBarButtonItem = self.jboSaveButton;
    self.jboNameField = [[UITextField alloc] init];
    self.jboNameField.delegate = self;
    self.jboNameField.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.jboNameField.adjustsFontForContentSizeCategory = YES;
    self.jboNameField.text = self.jboLoadedName;
    self.jboNameField.placeholder = [self jboOriginalName];
    self.jboNameField.accessibilityLabel = @"自定义名称";
    self.jboNameField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.jboNameField.returnKeyType = UIReturnKeyDone;
    self.jboNameField.autocorrectionType = UITextAutocorrectionTypeNo;
    [self.jboNameField addTarget:self action:@selector(jboDraftChanged) forControlEvents:UIControlEventEditingChanged];
    self.jboFavoriteSwitch = [[UISwitch alloc] init];
    self.jboFavoriteSwitch.on = self.jboLoadedFavorite;
    self.jboFavoriteSwitch.accessibilityLabel = @"加入常用";
    [self.jboFavoriteSwitch addTarget:self action:@selector(jboDraftChanged) forControlEvents:UIControlEventValueChanged];
    self.jboIconView = [[UIImageView alloc] initWithImage:self.jboPreviewIcon];
    self.jboIconView.frame = CGRectMake(0, 0, 44, 44);
    self.jboIconView.contentMode = UIViewContentModeScaleAspectFit;
    self.jboIconView.layer.cornerRadius = 9;
    self.jboIconView.clipsToBounds = YES;
    self.jboIconView.isAccessibilityElement = YES;
    self.jboIconView.accessibilityLabel = @"当前图标预览";
    self.jboSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
    [self jboDraftChanged];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.navigationController.presentationController.delegate = self;
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed || self.isMovingFromParentViewController) {
        self.jboImportGeneration++;
        self.jboProvider = nil;
    }
}

- (void)jboDraftChanged {
    self.jboSaveButton.enabled = !self.jboBusy && !self.jboSaving;
    self.jboNameField.enabled = !self.jboBusy && !self.jboSaving;
    self.jboFavoriteSwitch.enabled = !self.jboBusy && !self.jboSaving;
    self.navigationController.modalInPresentation = self.jboBusy || [self jboHasChanges];
    self.modalInPresentation = self.navigationController.modalInPresentation;
    [self setNeedsUpdateOfSupportedInterfaceOrientationsIfAvailable];
}

- (void)setNeedsUpdateOfSupportedInterfaceOrientationsIfAvailable {
    // No additional UIKit availability-dependent selectors are needed for this form.
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 2 : (section == 1 ? 2 : 3);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"显示与常用" : (section == 1 ? @"自定义图标" : @"恢复默认");
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return [NSString stringWithFormat:@"原名：%@\n最多 80 个字符；留空等同恢复原名。点右上角「保存」才会提交名称、收藏和图标。", [self jboOriginalName]];
    if (section == 1) return @"从系统照片选择器选取单张图片，无需读取整个相册。原文件最多 20 MB、1 亿像素；仅生成 256 × 256 PNG，取消选择不会改图标。";
    return @"恢复名称或图标会先暂存，点「保存」生效。恢复整项会再次确认并立即恢复原名和图标；收藏、排序及原生设置不变。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.numberOfLines = 0;
    if (path.section == 0 && path.row == 0) {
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
    } else if (path.section == 0) {
        cell.textLabel.text = @"加入常用";
        cell.accessoryView = self.jboFavoriteSwitch;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (path.section == 1 && path.row == 0) {
        cell.textLabel.text = self.jboIconChange == JBOIconChangeUnchanged ? @"当前图标" : @"图标预览（待保存）";
        cell.accessoryView = self.jboIconView;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        [cell.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:60].active = YES;
    } else {
        if (path.section == 1) {
            cell.textLabel.text = self.jboBusy ? @"正在处理图片…" : @"从照片选择图标…";
            cell.accessoryView = self.jboBusy ? self.jboSpinner : nil;
            if (self.jboBusy) [self.jboSpinner startAnimating];
        } else {
            cell.textLabel.text = @[@"恢复默认名称", @"恢复默认图标", @"恢复整项名称与图标…"][(NSUInteger)path.row];
        }
        cell.textLabel.textColor = self.jboBusy ? UIColor.tertiaryLabelColor :
            (path.section == 2 && path.row == 2 ? UIColor.systemRedColor : self.view.tintColor);
        cell.accessibilityTraits |= UIAccessibilityTraitButton;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    [tableView deselectRowAtIndexPath:path animated:YES];
    if (self.jboBusy || self.jboSaving) return;
    if (path.section == 1 && path.row == 1) { [self jboChooseIcon]; return; }
    if (path.section != 2) return;
    if (path.row == 0) {
        self.jboNameField.text = [self jboOriginalName];
        [self jboDraftChanged];
    } else if (path.row == 1) {
        self.jboImportedPNG = nil;
        self.jboIconChange = JBOIconChangeDefault;
        self.jboPreviewIcon = self.jboItem.originalIcon ?: [UIImage systemImageNamed:@"puzzlepiece.extension.fill"];
        self.jboIconView.image = self.jboPreviewIcon;
        [self jboReloadIconRows];
        [self jboDraftChanged];
    } else {
        [self jboConfirmResetItem];
    }
}

- (void)jboReloadIconRows { [self.tableView reloadData]; }
- (BOOL)textFieldShouldReturn:(UITextField *)field { [field resignFirstResponder]; return YES; }
- (void)jboCancel {
    if (self.jboBusy || self.jboSaving) return;
    if (![self jboHasChanges]) { [self dismissViewControllerAnimated:YES completion:nil]; return; }
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"放弃未保存的修改？" message:@"原名称、收藏与图标保持不变。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"继续编辑" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"放弃" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){ self.jboImportGeneration++; [self dismissViewControllerAnimated:YES completion:nil]; }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)presentationControllerDidAttemptToDismiss:(UIPresentationController *)controller { [self jboCancel]; }
- (void)jboSave {
    if (self.jboBusy || self.jboSaving) return;
    NSString *name=JBOEditorTrim(self.jboNameField.text);
    if (name.length>80) { JBOEditorReportError(self,@"自定义名称最多 80 个字符，请缩短后保存。"); return; }
    if ([name isEqual:[self jboOriginalName]]) name=@"";
    self.jboSaving=YES; [self jboDraftChanged];
    BOOL ok=[self.jboStore saveName:name favorite:self.jboFavoriteSwitch.isOn iconData:self.jboImportedPNG updateIcon:self.jboIconChange!=JBOIconChangeUnchanged forKey:self.jboItem.key];
    self.jboSaving=NO; [self jboDraftChanged];
    if (!ok) { JBOEditorReportError(self,@"修改未能保存，已保存的名称、收藏和图标保持不变。请检查存储空间或目录权限后重试。"); return; }
    [self dismissViewControllerAnimated:YES completion:nil];
}
- (void)jboConfirmResetItem {
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"恢复整项名称与图标？" message:@"此操作立即保存；收藏和排序不变。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){
        if (![self.jboStore resetItem:self.jboItem.key]) { JBOEditorReportError(self,@"恢复没有写入，原设置保持不变。"); return; }
        self.jboLoadedName=[self jboOriginalName]; self.jboNameField.text=self.jboLoadedName;
        self.jboLoadedFavorite=[self.jboStore isFavorite:self.jboItem.key]; self.jboFavoriteSwitch.on=self.jboLoadedFavorite;
        self.jboImportedPNG=nil; self.jboIconChange=JBOIconChangeUnchanged;
        self.jboPreviewIcon=[self.jboStore iconForItem:self.jboItem]; self.jboIconView.image=self.jboPreviewIcon;
        [self jboReloadIconRows]; [self jboDraftChanged];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)jboChooseIcon {
    PHPickerConfiguration *configuration=[[PHPickerConfiguration alloc] init];
    configuration.filter=PHPickerFilter.imagesFilter; configuration.selectionLimit=1;
    PHPickerViewController *picker=[[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate=self; [self presentViewController:picker animated:YES completion:nil];
}
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) return;
    NSItemProvider *provider=results.firstObject.itemProvider;
    NSString *type=UTTypeImage.identifier ?: @"public.image";
    if (![provider hasItemConformingToTypeIdentifier:type]) { JBOEditorReportError(self,@"所选内容不是可读取的图片。"); return; }
    self.jboBusy=YES; self.jboProvider=provider; NSUInteger generation=++self.jboImportGeneration;
    [self jboDraftChanged]; [self jboReloadIconRows];
    __weak typeof(self) weakSelf=self;
    [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url,NSError *error){
        NSString *message=nil; UIImage *preview=nil; NSData *png=nil;
        if (!url || error) message=@"读取所选照片失败，原图标没有更改。";
        else {
            NSURL *copy=JBOCopyBoundedImageFile(url,&message);
            if (copy) { png=JBOCreateIconPNG(copy,&preview,&message); [NSFileManager.defaultManager removeItemAtURL:copy error:NULL]; }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            JBOItemEditor *host=weakSelf; if (!host || generation!=host.jboImportGeneration) return;
            host.jboBusy=NO; host.jboProvider=nil;
            if (png) { host.jboImportedPNG=png; host.jboPreviewIcon=preview; host.jboIconView.image=preview; host.jboIconChange=JBOIconChangeImported; }
            [host jboDraftChanged]; [host jboReloadIconRows];
            if (!png) JBOEditorReportError(host,message ?: @"图片导入失败，原图标没有更改。");
        });
    }];
}
@end
