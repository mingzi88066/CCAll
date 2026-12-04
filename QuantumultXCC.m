//
//  QuantumultXCC.m — one-tap launcher for Quantumult X.
//
//  A launcher has no state, no timer and no polling: the only work it ever does
//  is a single FrontBoard open request when tapped.  The glyph is resolved once
//  in -init so -iconGlyph (called at display refresh rate) is a plain return.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "CCSupport.h"

@interface CCUIToggleModule : NSObject
- (void)refreshState;
@end

/// The app this Control Center module launches when tapped.
static NSString *const kTargetBundleID = @"com.crossutility.quantumult-x";

@interface QuantumultXCC : CCUIToggleModule
@end

@implementation QuantumultXCC {
    UIImage *_cachedIcon;
}

#pragma mark - CCUIToggleModule overrides

- (UIImage *)iconGlyph {
    // Hot path — called every frame. Resolved once, lazily, on the main thread.
    if (_cachedIcon == nil) {
        _cachedIcon = CCBundleImage(self.class, @"Icon");
        if (_cachedIcon == nil) {
            _cachedIcon = CCPlaceholderIcon();
        }
        NSLog(@"[QuantumultXCC] class loaded, icon %@",
              _cachedIcon != nil ? @"ok" : @"MISSING");
    }
    return _cachedIcon;
}

- (UIColor *)selectedColor {
    static UIColor *color = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        color = [UIColor colorWithRed:0.20 green:0.47 blue:0.96 alpha:1.0];
    });
    return color;
}

// A launcher has no persistent "on" state — it never stays lit.
- (BOOL)isSelected {
    return NO;
}

- (void)setSelected:(BOOL)selected {
    // Only act on the rising edge of a tap; immediately reset the highlight.
    if (selected && !CCLaunchApplication(kTargetBundleID)) {
        NSLog(@"[QuantumultXCC] no open-application API available");
    }
    [self refreshState];
}

@end
