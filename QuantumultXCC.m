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
static NSString *const kTargetBundleID = @"com.crossutility.quantumult-x";

@interface QuantumultXCC : CCUIToggleModule
@end

@implementation QuantumultXCC {
    // Cached icon — loaded once from the bundle, reused every frame.
    UIImage *_cachedIcon;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        // Lookup matches CCLess++ style: bundle image asset, scaled variants
        // (Icon@3x.png / Icon@2x.png / Icon.png) are resolved automatically.
        _cachedIcon = [UIImage imageNamed:@"Icon"
                                 inBundle:[NSBundle bundleForClass:self.class]
           compatibleWithTraitCollection:nil];
    }
    return self;
}

// ── CCUIToggleModule overrides ─────────────────────────────────────────────

- (UIImage *)iconGlyph {
    // Hot path — called every frame. Resolved once, then never allocated again.
    if (_cachedIcon == nil) {
        _cachedIcon = CCFallbackGlyph();
    }
    return _cachedIcon;
}

- (UIColor *)selectedColor {
    return [UIColor colorWithRed:0.20 green:0.47 blue:0.96 alpha:1.0];
}

// A launcher has no persistent "on" state — it never stays lit.
- (BOOL)isSelected {
    return NO;
}

// ── App launch ─────────────────────────────────────────────────────────────

// Launch via FrontBoard instead of LSApplicationWorkspace. CCLess++ opens apps
// this way: it goes straight through SpringBoard's native open-application
// path (FBSOpenApplicationRequest + FBSSystemService) with "unlock device +
// activate immediately" options, skipping the extra LaunchServices hop.
- (void)launchTargetApp {
    NSDictionary *options = @{
        @"__UnlockDevice" : @YES,       // FBSOpenApplicationOptionKeyUnlockDevice
        @"__ActivateSuspended" : @NO,   // bring to foreground immediately
    };

    // Preferred: FBSSystemService (FrontBoard).
    Class serviceClass = NSClassFromString(@"FBSSystemService");
    if (serviceClass != Nil) {
        id service = ((id (*)(id, SEL))objc_msgSend)(
            serviceClass, NSSelectorFromString(@"sharedService"));
        SEL openSelector =
            NSSelectorFromString(@"openApplication:options:withResult:");
        if (service != nil && [service respondsToSelector:openSelector]) {
            ((void (*)(id, SEL, id, id, id))objc_msgSend)(
                service, openSelector, kTargetBundleID, options, nil);
            NSLog(@"[QuantumultXCC] launched %@ via FBSSystemService",
                  kTargetBundleID);
            return;
        }
    }

    // Fallback: FBSOpenApplicationService (FrontBoard).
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
            NSLog(@"[QuantumultXCC] launched %@ via FBSOpenApplicationService",
                  kTargetBundleID);
            return;
        }
    }

    NSLog(@"[QuantumultXCC] no FrontBoard open-application API available");
}

- (void)setSelected:(BOOL)selected {
    // Only act on the rising edge of a tap; immediately reset the highlight.
    if (selected) {
        [self launchTargetApp];
    }
    [self refreshState];
}

@end
