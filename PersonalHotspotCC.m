//
//  PersonalHotspotCC.m — personal hotspot toggle for Control Center.
//
//  Performance model
//  -----------------
//  This bundle lives inside SpringBoard, so anything that runs repeatedly
//  costs the whole system: heat, battery and dropped frames.  Three rules:
//
//   1. -iconGlyph is called on every display refresh.  It returns a cached
//      UIImage and does zero work (the previous version built an
//      UIImageSymbolConfiguration + SF Symbol on every call).
//   2. "com.apple.system.configchange" fires for Wi-Fi, Bluetooth, cellular
//      and hotspot changes alike — it is a *storm*, not an event.  We coalesce
//      bursts into a single state query and only call -refreshState when the
//      value actually changed, so SpringBoard does not re-layout the module
//      dozens of times a minute for nothing.
//   3. MISManager is a synchronous XPC client.  -isSelected never blocks on it
//      after the first call; an expired cache schedules an async refresh.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import <dlfcn.h>
#import <notify.h>
#import <objc/message.h>
#import <objc/runtime.h>

#import "CCSupport.h"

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

/// How long a probed hotspot state stays authoritative for -isSelected.
static const NSTimeInterval kStateCacheTTL = 3.0;
/// Notification bursts (config changes arrive in groups) collapse into one query.
static const NSTimeInterval kRefreshCoalesceDelay = 0.35;
/// Post-toggle verification: let MobileInternetSharing settle before re-reading.
static const NSTimeInterval kVerifyDelay = 0.9;

@interface PersonalHotspotCC : CCUIToggleModule
@end

@implementation PersonalHotspotCC {
    id _misManager;
    BOOL _misManagerLoaded;

    id _hotspotController;
    BOOL _hotspotControllerLoaded;

    UIImage *_icon;

    BOOL _cachedState;
    NSTimeInterval _lastQueryTime;

    int _notifyToken;
    BOOL _notifyRegistered;

    BOOL _refreshPending;
    dispatch_block_t _verifyBlock;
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
                [weakSelf scheduleStateRefresh];
            });
        _notifyRegistered = (status == NOTIFY_STATUS_OK);
    }
    return self;
}

- (void)dealloc {
    if (_verifyBlock != nil) {
        dispatch_block_cancel(_verifyBlock);
        _verifyBlock = nil;
    }
    if (_notifyRegistered && _notifyToken >= 0) {
        notify_cancel(_notifyToken);
        _notifyToken = -1;
        _notifyRegistered = NO;
    }
}

#pragma mark - Lazy loading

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

#pragma mark - State cache

- (BOOL)isCacheValid {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    return _lastQueryTime > 0 && (now - _lastQueryTime) < kStateCacheTTL;
}

- (void)storeState:(BOOL)state {
    _cachedState = state;
    _lastQueryTime = [NSDate timeIntervalSinceReferenceDate];
}

/// Collapses notification bursts and expired-cache probes into one query.
- (void)scheduleStateRefresh {
    if (_refreshPending) return;
    _refreshPending = YES;

    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(kRefreshCoalesceDelay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        typeof(self) strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_refreshPending = NO;
        [strongSelf refreshStateIfChanged];
    });
}

/// Queries the hotspot once and repaints only on an actual transition.
///
/// This is the single most important change for heat: previously every config
/// change triggered -refreshState unconditionally, so a phone sitting on a busy
/// Wi-Fi network re-laid-out the module non-stop.
- (void)refreshStateIfChanged {
    BOOL fresh = [self queryHotspotState];
    _lastQueryTime = [NSDate timeIntervalSinceReferenceDate];

    if (fresh == _cachedState) return;

    _cachedState = fresh;
    [self refreshState];
}

#pragma mark - CCUIToggleModule overrides

- (UIImage *)iconGlyph {
    // Hot path — called every frame. Resolve once, then just hand it back.
    // Done lazily (not in -init) because -init can run off the main thread and
    // before UIKit is ready, which silently yields nil glyphs.
    if (_icon == nil) {
        _icon = CCBundleImage(self.class, @"Icon");
        if (_icon == nil) {
            _icon = CCSymbolImage(@[ @"personalhotspot" ], 26.0,
                                  UIImageSymbolWeightSemibold);
        }
        if (_icon == nil) {
            _icon = CCPlaceholderIcon();
        }
        NSLog(@"[PersonalHotspotCC] class loaded, icon %@",
              _icon != nil ? @"ok" : @"MISSING");
    }
    return _icon;
}

- (UIColor *)selectedColor {
    static UIColor *color = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        color = [UIColor colorWithRed:0.12 green:0.63 blue:0.39 alpha:1.0];
    });
    return color;
}

- (BOOL)isSelected {
    // The first call is allowed one synchronous probe so the module never
    // renders a wrong state; afterwards the cache plus async refresh covers us.
    if (_lastQueryTime == 0) {
        [self storeState:[self queryHotspotState]];
        return _cachedState;
    }

    if (![self isCacheValid]) {
        // Never block the render pass on a MobileInternetSharing round-trip.
        [self scheduleStateRefresh];
    }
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
    [self applySelection:selected];

    // Optimistic UI: reflect the tap immediately, verify shortly after.
    [self storeState:selected];
    [self refreshState];

    if (_verifyBlock != nil) {
        dispatch_block_cancel(_verifyBlock);
        _verifyBlock = nil;
    }

    __weak typeof(self) weakSelf = self;
    dispatch_block_t block = dispatch_block_create(0, ^{
        typeof(self) strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_verifyBlock = nil;
        [strongSelf refreshStateIfChanged];
    });
    _verifyBlock = block;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(kVerifyDelay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), block);
}

- (void)applySelection:(BOOL)selected {
    id manager = [self misManager];
    SEL setStateSelector = NSSelectorFromString(@"setState:");
    if ([manager respondsToSelector:setStateSelector]) {
        MISServiceState targetState = selected ? MISServiceStateOn : MISServiceStateOff;
        ((void (*)(id, SEL, MISServiceState))objc_msgSend)(manager,
                                                           setStateSelector,
                                                           targetState);
        return;
    }

    // Legacy path: only touch the connectivity controller on a real transition.
    if ([self queryHotspotState] == selected) return;

    id controller = [self hotspotController];
    SEL toggleSelector = NSSelectorFromString(@"_toggleState");
    if ([controller respondsToSelector:toggleSelector]) {
        ((BOOL (*)(id, SEL))objc_msgSend)(controller, toggleSelector);
    }
}

@end
