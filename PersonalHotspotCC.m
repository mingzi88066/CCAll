#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "CCFallbackGlyph.h"

#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>

@interface CCUIToggleModule : NSObject
- (void)refreshState;
@end

typedef NS_ENUM(int, MISServiceState) {
    MISServiceStateOff = 1022,
    MISServiceStateOn = 1023,
};

static NSString *const kConnectivityModulePath =
    @"/System/Library/ControlCenter/Bundles/ConnectivityModule.bundle/ConnectivityModule";
static NSString *const kWirelessModemSettingsPath =
    @"/System/Library/PreferenceBundles/WirelessModemSettings.bundle/WirelessModemSettings";

static const NSTimeInterval kStateCacheTTL = 3.0;

@interface PersonalHotspotCC : CCUIToggleModule
@end

@implementation PersonalHotspotCC {
    id _misManager;
    BOOL _misManagerLoaded;

    id _hotspotController;
    BOOL _hotspotControllerLoaded;

    BOOL _cachedState;
    NSTimeInterval _lastQueryTime;

    int _notifyToken;
    BOOL _notifyRegistered;

    // Resolved once on the first render pass, then reused every frame.
    UIImage *_cachedIcon;
}

#pragma mark - Lifecycle

- (instancetype)init {
    self = [super init];
    if (self) {
        _notifyToken = -1;

        __weak typeof(self) weakSelf = self;
        int status = notify_register_dispatch(
            "com.apple.system.configchange",
            &_notifyToken,
            dispatch_get_main_queue(),
            ^(int token) {
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                [strongSelf invalidateStateCache];
                [strongSelf refreshState];
            }
        );
        _notifyRegistered = (status == NOTIFY_STATUS_OK);
    }
    return self;
}

- (void)dealloc {
    if (_notifyRegistered && _notifyToken >= 0) {
        notify_cancel(_notifyToken);
    }
}

#pragma mark - Lazy Loading

- (id)misManager {
    if (!_misManagerLoaded) {
        _misManagerLoaded = YES;
        dlopen(kWirelessModemSettingsPath.fileSystemRepresentation,
               RTLD_LAZY | RTLD_LOCAL);

        Class managerClass = NSClassFromString(@"MISManager");
        SEL sharedManagerSelector = NSSelectorFromString(@"sharedManager");
        if ([managerClass respondsToSelector:sharedManagerSelector]) {
            _misManager = ((id (*)(id, SEL))objc_msgSend)(managerClass,
                                                         sharedManagerSelector);
        }
    }
    return _misManager;
}

- (id)hotspotController {
    if (!_hotspotControllerLoaded) {
        _hotspotControllerLoaded = YES;
        dlopen(kConnectivityModulePath.fileSystemRepresentation,
               RTLD_LAZY | RTLD_LOCAL);

        Class controllerClass = NSClassFromString(@"CCUIConnectivityHotspotViewController");
        if (controllerClass != Nil) {
            _hotspotController = [[controllerClass alloc] init];
        }
    }
    return _hotspotController;
}

#pragma mark - State Cache

- (void)invalidateStateCache {
    _lastQueryTime = 0;
}

- (BOOL)isCacheValid {
    return ([NSDate timeIntervalSinceReferenceDate] - _lastQueryTime) < kStateCacheTTL;
}

#pragma mark - CCUIToggleModule Overrides

- (UIImage *)iconGlyph {
    // Called at display refresh rate: resolve once, then hand back the cache.
    if (_cachedIcon != nil) return _cachedIcon;

    UIImage *glyph = nil;
    if (@available(iOS 13.0, *)) {
        UIImageSymbolConfiguration *configuration =
            [UIImageSymbolConfiguration configurationWithPointSize:26.0
                                                            weight:UIImageSymbolWeightSemibold];
        glyph = [UIImage systemImageNamed:@"personalhotspot"
                        withConfiguration:configuration];
    }
    if (glyph == nil) {
        glyph = [UIImage imageNamed:@"Icon"
                          inBundle:[NSBundle bundleForClass:self.class]
            compatibleWithTraitCollection:nil];
    }

    _cachedIcon = glyph ?: CCFallbackGlyph();
    return _cachedIcon;
}

- (UIColor *)selectedColor {
    return [UIColor colorWithRed:0.12 green:0.63 blue:0.39 alpha:1.0];
}

- (BOOL)isSelected {
    if ([self isCacheValid]) {
        return _cachedState;
    }

    _cachedState = [self queryHotspotState];
    _lastQueryTime = [NSDate timeIntervalSinceReferenceDate];
    return _cachedState;
}

- (BOOL)queryHotspotState {
    id manager = [self misManager];
    SEL getStateSelector = NSSelectorFromString(@"getState:andReason:");
    if ([manager respondsToSelector:getStateSelector]) {
        MISServiceState state = 0;
        int reason = 0;
        ((void (*)(id, SEL, MISServiceState *, int *))objc_msgSend)(
            manager, getStateSelector, &state, &reason);

        if (state == MISServiceStateOn) return YES;
        if (state == MISServiceStateOff) return NO;
    }

    id controller = [self hotspotController];
    SEL stateSelector = NSSelectorFromString(@"isDiscoverable");
    if (![controller respondsToSelector:stateSelector]) {
        stateSelector = NSSelectorFromString(@"discoverable");
    }

    if ([controller respondsToSelector:stateSelector]) {
        return ((BOOL (*)(id, SEL))objc_msgSend)(controller, stateSelector);
    }

    return NO;
}

- (void)setSelected:(BOOL)selected {
    id manager = [self misManager];
    SEL setStateSelector = NSSelectorFromString(@"setState:");
    if ([manager respondsToSelector:setStateSelector]) {
        MISServiceState targetState =
            selected ? MISServiceStateOn : MISServiceStateOff;
        ((void (*)(id, SEL, MISServiceState))objc_msgSend)(
            manager, setStateSelector, targetState);
    } else {
        BOOL currentState = [self isSelected];
        SEL toggleSelector = NSSelectorFromString(@"_toggleState");

        if (currentState != selected) {
            id controller = [self hotspotController];
            if ([controller respondsToSelector:toggleSelector]) {
                ((BOOL (*)(id, SEL))objc_msgSend)(controller,
                                                  toggleSelector);
            }
        }
    }

    _cachedState = selected;
    _lastQueryTime = [NSDate timeIntervalSinceReferenceDate];
    [self refreshState];

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf invalidateStateCache];
        [strongSelf refreshState];
    });
}

@end
