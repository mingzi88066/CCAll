//
//  CCSupport.m — shared helpers for all five Control Center bundles.
//

#import "CCSupport.h"

#import <objc/message.h>
#import <objc/runtime.h>

#pragma mark - App launch

/// FrontBoard / LaunchServices private classes are resolved lazily with
/// NSClassFromString so the bundles keep building against a public SDK.
static BOOL CCOpenViaFBSSystemService(NSString *bundleID) {
    Class serviceClass = NSClassFromString(@"FBSSystemService");
    if (serviceClass == Nil) return NO;

    id service = ((id (*)(id, SEL))objc_msgSend)(
        serviceClass, NSSelectorFromString(@"sharedService"));
    if (service == nil) return NO;

    SEL openSelector = NSSelectorFromString(@"openApplication:options:withResult:");
    if (![service respondsToSelector:openSelector]) return NO;

    NSDictionary *options = @{
        @"__UnlockDevice" : @YES,      // FBSOpenApplicationOptionKeyUnlockDevice
        @"__ActivateSuspended" : @NO,  // foreground immediately, no resume delay
    };
    ((void (*)(id, SEL, id, id, id))objc_msgSend)(service, openSelector,
                                                 bundleID, options, nil);
    return YES;
}

static BOOL CCOpenViaFBSOpenApplicationService(NSString *bundleID) {
    Class serviceClass = NSClassFromString(@"FBSOpenApplicationService");
    if (serviceClass == Nil) return NO;

    id service = ((id (*)(id, SEL))objc_msgSend)(
        serviceClass, NSSelectorFromString(@"serviceWithDefaultShellEndpoint"));
    if (service == nil) return NO;

    SEL openSelector = NSSelectorFromString(@"openApplication:withOptions:completion:");
    if (![service respondsToSelector:openSelector]) return NO;

    NSDictionary *options = @{
        @"__UnlockDevice" : @YES,
        @"__ActivateSuspended" : @NO,
    };
    ((void (*)(id, SEL, id, id, id))objc_msgSend)(service, openSelector,
                                                 bundleID, options, nil);
    return YES;
}

static BOOL CCOpenViaLaunchServices(NSString *bundleID) {
    Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
    if (workspaceClass == Nil) return NO;

    id workspace = ((id (*)(id, SEL))objc_msgSend)(
        workspaceClass, NSSelectorFromString(@"defaultWorkspace"));
    if (workspace == nil) return NO;

    SEL specSelector = NSSelectorFromString(@"applicationProxyForIdentifier:");
    if (![workspace respondsToSelector:specSelector]) return NO;

    id proxy = ((id (*)(id, SEL, id))objc_msgSend)(workspace, specSelector, bundleID);
    if (proxy == nil) return NO;

    SEL openSelector = NSSelectorFromString(@"openApplicationWithBundleID:");
    if (![workspace respondsToSelector:openSelector]) return NO;

    return ((BOOL (*)(id, SEL, id))objc_msgSend)(workspace, openSelector, bundleID);
}

BOOL CCLaunchApplication(NSString *bundleID) {
    if (bundleID.length == 0) return NO;

    if (CCOpenViaFBSSystemService(bundleID)) return YES;
    if (CCOpenViaFBSOpenApplicationService(bundleID)) return YES;
    return CCOpenViaLaunchServices(bundleID);
}

#pragma mark - Icon helpers

UIImage *CCSymbolImage(NSArray<NSString *> *candidateNames,
                       CGFloat pointSize,
                       UIImageSymbolWeight weight) {
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *configuration =
            [UIImageSymbolConfiguration configurationWithPointSize:pointSize
                                                            weight:weight];
        for (NSString *name in candidateNames) {
            UIImage *glyph = [UIImage systemImageNamed:name
                                     withConfiguration:configuration];
            if (glyph != nil) return glyph;
        }
    }
    return nil;
}

UIImage *CCBundleIcon(Class cls) {
    return CCBundleImage(cls, @"Icon");
}

UIImage *CCBundleImage(Class cls, NSString *name) {
    NSBundle *bundle = cls != Nil ? [NSBundle bundleForClass:cls] : nil;
    if (bundle == nil) return nil;

    UIImage *image = [UIImage imageNamed:name
                                inBundle:bundle
           compatibleWithTraitCollection:nil];

    // -imageNamed:inBundle: needs an asset catalog or a base-scale file to
    // build its cache key; when the bundle only ships @2x/@3x PNGs it can miss.
    // Fall back to reading the file off disk so the glyph can never go nil.
    if (image == nil) {
        for (NSString *suffix in @[ @"@3x", @"@2x", @"" ]) {
            NSString *resource = [name stringByAppendingString:suffix];
            NSString *path = [bundle pathForResource:resource ofType:@"png"];
            if (path == nil) continue;

            image = [UIImage imageWithContentsOfFile:path];
            if (image != nil) break;
        }
    }

    if (image == nil) return nil;

    // Template mode is what makes one asset work on both backgrounds.
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

UIImage *CCPlaceholderIcon(void) {
    static UIImage *placeholder = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // UIGraphicsImageRenderer is thread-safe, unlike the legacy
        // UIGraphicsBeginImageContext family. The first -iconGlyph pass can run
        // off the main thread while SpringBoard is still wiring up the module,
        // and a nil glyph there makes Control Center drop the module entirely.
        UIGraphicsImageRendererFormat *format =
            [UIGraphicsImageRendererFormat defaultFormat];
        format.opaque = NO;
        format.scale = 2.0;

        UIGraphicsImageRenderer *renderer =
            [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(28.0, 28.0)
                                                   format:format];
        UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [[UIColor whiteColor] setFill];
            UIBezierPath *dot = [UIBezierPath bezierPathWithOvalInRect:
                                 CGRectMake(7.0, 7.0, 14.0, 14.0)];
            [dot fill];
        }];

        placeholder = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    });

    // Never return nil: a nil glyph is why modules vanish from Settings.
    return placeholder ?: [[UIImage alloc] init];
}
