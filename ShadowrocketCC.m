//
//  ShadowrocketCC.m — one-tap launcher for Shadowrocket.
//
//  Identical strategy to QuantumultXCC: zero background work, one cached glyph,
//  one FrontBoard open request per tap.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "CCSupport.h"

@interface CCUIToggleModule : NSObject
- (void)refreshState;
@end

/// The app this Control Center module launches when tapped.
static NSString *const kTargetBundleID = @"com.liguangming.Shadowrocket";

@interface ShadowrocketCC : CCUIToggleModule
@end

@implementation ShadowrocketCC {
    UIImage *_cachedIcon;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        // Prefer the real app icon dropped in Resources/; fall back to SF Symbols.
        _cachedIcon = CCBundleIcon(self.class);
        if (_cachedIcon == nil) {
            _cachedIcon = CCSymbolImage(@[ @"paperplane.fill",
                                           @"paperplane",
                                           @"bolt.horizontal.fill",
                                           @"globe.americas.fill" ],
                                        26.0, UIImageSymbolWeightSemibold);
        }
    }
    return self;
}

#pragma mark - CCUIToggleModule overrides

- (UIImage *)iconGlyph {
    return _cachedIcon;
}

- (UIColor *)selectedColor {
    static UIColor *color = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        color = [UIColor colorWithRed:0.13 green:0.50 blue:0.85 alpha:1.0];
    });
    return color;
}

// A launcher has no persistent "on" state — it never stays lit.
- (BOOL)isSelected {
    return NO;
}

- (void)setSelected:(BOOL)selected {
    if (selected && !CCLaunchApplication(kTargetBundleID)) {
        NSLog(@"[ShadowrocketCC] no open-application API available");
    }
    [self refreshState];
}

@end
