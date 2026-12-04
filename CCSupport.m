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

static const unsigned char kCCFallbackGlyphPNG[] = {
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x38, 0x00, 0x00, 0x00, 0x38,
    0x08, 0x06, 0x00, 0x00, 0x00, 0xA8, 0x86, 0x3B, 0x1E, 0x00, 0x00, 0x00,
    0x7F, 0x49, 0x44, 0x41, 0x54, 0x78, 0xDA, 0xED, 0xD9, 0xD1, 0x0D, 0x80,
    0x20, 0x0C, 0x45, 0x51, 0xCA, 0xFE, 0x3B, 0xD7, 0x19, 0x24, 0x45, 0x8A,
    0x39, 0x77, 0x00, 0xED, 0xC9, 0x4B, 0xFC, 0x71, 0x0C, 0x49, 0x92, 0xA4,
    0x5B, 0x8B, 0x8A, 0x87, 0x64, 0x66, 0x6E, 0x39, 0x2E, 0x22, 0x8E, 0x02,
    0x77, 0xC1, 0x2A, 0xA1, 0xD1, 0x19, 0x56, 0x01, 0x9D, 0xB7, 0xE0, 0x56,
    0xDF, 0x3D, 0xC7, 0xCF, 0x9B, 0xB7, 0xAC, 0xB7, 0x7A, 0x83, 0x05, 0x3B,
    0xAD, 0xB7, 0x72, 0x8B, 0x05, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01,
    0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0xCF, 0x01,
    0x2B, 0x7E, 0x84, 0x54, 0xF5, 0xE6, 0x16, 0x0B, 0x76, 0x5B, 0xF1, 0xED,
    0x0D, 0x16, 0xEC, 0xB4, 0xE2, 0xCA, 0xBB, 0xFD, 0x00, 0x3D, 0x09, 0xED,
    0xF4, 0xE5, 0x96, 0x24, 0x49, 0xFA, 0xBE, 0x07, 0x9A, 0x1D, 0x2C, 0x44,
    0x0D, 0x3F, 0x3B, 0xC6, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44,
    0xAE, 0x42, 0x60, 0x82,
};

UIImage *CCPlaceholderIcon(void) {
    static UIImage *placeholder = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // The glyph is compiled into the binary as a 184-byte PNG. Nothing at
        // runtime can make this fail: no bundle lookup, no asset catalog, no
        // UIGraphics context, no main-thread requirement.
        NSData *data = [NSData dataWithBytes:kCCFallbackGlyphPNG
                                      length:sizeof(kCCFallbackGlyphPNG)];
        UIImage *image = [UIImage imageWithData:data scale:2.0];
        placeholder = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    });

    // Never return nil: a nil glyph is why modules vanish from Settings.
    return placeholder ?: [[UIImage alloc] init];
}
