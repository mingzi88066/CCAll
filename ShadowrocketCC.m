#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "CCFallbackGlyph.h"

#import <objc/message.h>

// Minimal declaration for a private class supplied by ControlCenterUIKit in
// the host process. This keeps the project buildable with public Xcode SDKs.
@interface CCUIToggleModule : NSObject
- (void)refreshState;
@end

/// The app this Control Center module launches when tapped.
static NSString *const kTargetBundleID = @"com.liguangming.Shadowrocket";

/// Resolve the icon: prefer a bundle PNG asset (drop `Icon@3x.png` in
/// Resources/ to use the real Shadowrocket icon), otherwise fall back to a
/// SF Symbol. Result is cached and reused every frame.
static UIImage *MakeIcon(void) {
    NSBundle *ownBundle = [NSBundle bundleForClass:NSClassFromString(@"ShadowrocketCC")];
    UIImage *asset = [UIImage imageNamed:@"Icon"
                                 inBundle:ownBundle
            compatibleWithTraitCollection:nil];
    if (asset != nil) {
        return asset;
    }

    UIImageSymbolConfiguration *configuration =
        [UIImageSymbolConfiguration configurationWithPointSize:26.0
                                                        weight:UIImageSymbolWeightSemibold];
    for (NSString *symbolName in @[ @"paperplane.fill",
                                    @"paperplane",
                                    @"bolt.horizontal.fill",
                                    @"globe.americas.fill" ]) {
        UIImage *glyph = [UIImage systemImageNamed:symbolName
                                 withConfiguration:configuration];
        if (glyph != nil) {
            return glyph;
        }
    }
    return nil;
}

@interface ShadowrocketCC : CCUIToggleModule
@end

@implementation ShadowrocketCC {
    UIImage *_cachedIcon;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _cachedIcon = MakeIcon();
    }
    return self;
}

// ── CCUIToggleModule overrides ─────────────────────────────────────────────

- (UIImage *)iconGlyph {
    if (_cachedIcon == nil) {
        _cachedIcon = CCFallbackGlyph();
    }
    return _cachedIcon;
}

- (UIColor *)selectedColor {
    return [UIColor colorWithRed:0.13 green:0.50 blue:0.85 alpha:1.0];
}

// A launcher has no persistent "on" state — it never stays lit.
- (BOOL)isSelected {
    return NO;
}

// ── App launch ─────────────────────────────────────────────────────────────

// Same FrontBoard path as QuantumultXCC: goes straight through SpringBoard's
// native open-application path with "unlock device + activate immediately"
// options, skipping the extra LaunchServices hop.
- (void)launchTargetApp {
    NSDictionary *options = @{
        @"__UnlockDevice" : @YES,
        @"__ActivateSuspended" : @NO,
    };

    Class serviceClass = NSClassFromString(@"FBSSystemService");
    if (serviceClass != Nil) {
        id service = ((id (*)(id, SEL))objc_msgSend)(
            serviceClass, NSSelectorFromString(@"sharedService"));
        SEL openSelector =
            NSSelectorFromString(@"openApplication:options:withResult:");
        if (service != nil && [service respondsToSelector:openSelector]) {
            ((void (*)(id, SEL, id, id, id))objc_msgSend)(
                service, openSelector, kTargetBundleID, options, nil);
            NSLog(@"[ShadowrocketCC] launched %@ via FBSSystemService",
                  kTargetBundleID);
            return;
        }
    }

    Class openServiceClass = NSClassFromString(@"FBSOpenApplicationService");
    if (openServiceClass != Nil) {
        id service = ((id (*)(id, SEL))objc_msgSend)(
            openServiceClass,
            NSSelectorFromString(@"serviceWithDefaultShellEndpoint"));
        SEL openSelector =
            NSSelectorFromString(@"openApplication:withOptions:completion:");
        if (service != nil && [service respondsToSelector:openSelector]) {
            ((void (*)(id, SEL, id, id, id))objc_msgSend)(
                service, openSelector, kTargetBundleID, options, nil);
            NSLog(@"[ShadowrocketCC] launched %@ via FBSOpenApplicationService",
                  kTargetBundleID);
            return;
        }
    }

    NSLog(@"[ShadowrocketCC] no FrontBoard open-application API available");
}

- (void)setSelected:(BOOL)selected {
    if (selected) {
        [self launchTargetApp];
    }
    [self refreshState];
}

@end
