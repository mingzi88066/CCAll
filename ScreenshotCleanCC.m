#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <UIKit/UIKit.h>

#import "CCFallbackGlyph.h"

// Minimal declaration for a private class supplied by ControlCenterUIKit in
// the host process. This keeps the project buildable with public Xcode SDKs.
@interface CCUIToggleModule : NSObject
- (void)refreshState;
@end

// Safety net: a wedged photo-library operation must not pin the toggle on.
static const NSTimeInterval kWatchdogTimeout = 120.0;

/// Resolve the first available SF Symbol from a preference-ordered list.
/// Called exactly ONCE at init, then cached.
static UIImage *MakeIcon(void) {
    UIImageSymbolConfiguration *configuration =
        [UIImageSymbolConfiguration configurationWithPointSize:26.0
                                                        weight:UIImageSymbolWeightSemibold];

    // Newest-first; older systems fall back to a symbol they actually ship.
    for (NSString *symbolName in @[ @"photo.badge.checkmark",
                                    @"photo.on.rectangle.angled",
                                    @"trash" ]) {
        UIImage *glyph = [UIImage systemImageNamed:symbolName
                                 withConfiguration:configuration];
        if (glyph != nil) {
            return glyph;
        }
    }

    // Last-resort fallback — this bundle's own image asset. mainBundle points
    // at SpringBoard, so it could never resolve a module asset.
    NSBundle *ownBundle = [NSBundle bundleForClass:NSClassFromString(@"ScreenshotCleanCC")];
    return [UIImage imageNamed:@"Icon"
                      inBundle:ownBundle
 compatibleWithTraitCollection:nil];
}

// Deleted assets land in "Recently Deleted" and stay recoverable for 30 days,
// so this is reversible by design — we never bypass that.
@interface ScreenshotCleanCC : CCUIToggleModule
@end

@implementation ScreenshotCleanCC {
    BOOL _running;
    NSUInteger _runToken;

    // Cached icon — generated once, reused every frame.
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
    // Hot path — called every frame. Resolved once, then never allocated again.
    if (_cachedIcon == nil) {
        _cachedIcon = CCFallbackGlyph();
    }
    return _cachedIcon;
}

- (UIColor *)selectedColor {
    return [UIColor colorWithRed:0.20 green:0.47 blue:0.96 alpha:1.0];
}

- (BOOL)isSelected {
    return _running;
}

// ── Screenshot cleanup logic ───────────────────────────────────────────────

// Collects every asset in the system "Screenshots" smart album. Using the
// smart album rather than a mediaSubtype predicate keeps us aligned with
// whatever Photos itself considers a screenshot.
- (PHFetchResult<PHAsset *> *)fetchScreenshots {
    PHFetchResult<PHAssetCollection *> *albums = [PHAssetCollection
        fetchAssetCollectionsWithType:PHAssetCollectionTypeSmartAlbum
                              subtype:PHAssetCollectionSubtypeSmartAlbumScreenshots
                              options:nil];

    PHAssetCollection *screenshotAlbum = albums.firstObject;
    if (screenshotAlbum == nil) {
        return nil;
    }

    return [PHAsset fetchAssetsInAssetCollection:screenshotAlbum options:nil];
}

- (void)performCleanupWithCompletion:(void (^)(BOOL success))completion {
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelReadWrite
                                               handler:^(PHAuthorizationStatus status) {
        if (status != PHAuthorizationStatusAuthorized) {
            NSLog(@"[ScreenshotCleanCC] photo library access denied (status %ld)",
                  (long)status);
            completion(NO);
            return;
        }

        PHFetchResult<PHAsset *> *screenshots = [self fetchScreenshots];
        if (screenshots == nil) {
            NSLog(@"[ScreenshotCleanCC] Screenshots smart album unavailable");
            completion(NO);
            return;
        }

        if (screenshots.count == 0) {
            NSLog(@"[ScreenshotCleanCC] no screenshots to delete");
            completion(YES);
            return;
        }

        NSUInteger count = screenshots.count;
        NSLog(@"[ScreenshotCleanCC] deleting %lu screenshot(s)",
              (unsigned long)count);

        // The system presents its own confirmation alert here; assets move to
        // Recently Deleted rather than being destroyed.
        [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
            [PHAssetChangeRequest deleteAssets:screenshots];
        } completionHandler:^(BOOL success, NSError *error) {
            if (!success) {
                NSLog(@"[ScreenshotCleanCC] delete failed: %@",
                      error.localizedDescription ?: @"user cancelled");
            }
            completion(success);
        }];
    }];
}

- (void)setSelected:(BOOL)selected {
    if (!selected) {
        _running = NO;
        _runToken++;
        [self refreshState];
        return;
    }

    // Ignore repeat taps while a run is already in flight.
    if (_running) {
        return;
    }

    NSUInteger token = ++_runToken;
    __weak __typeof(self) weakSelf = self;

    _running = YES;
    [self refreshState];

    [self performCleanupWithCompletion:^(BOOL success) {
        dispatch_async(dispatch_get_main_queue(), ^{
            __typeof(self) strongSelf = weakSelf;
            // A newer tap (or the watchdog) already superseded this run.
            if (strongSelf == nil || strongSelf->_runToken != token) {
                return;
            }
            strongSelf->_running = NO;
            [strongSelf refreshState];
        });
    }];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(kWatchdogTimeout * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        __typeof(self) strongSelf = weakSelf;
        if (strongSelf == nil || strongSelf->_runToken != token ||
            !strongSelf->_running) {
            return;
        }
        NSLog(@"[ScreenshotCleanCC] cleanup timed out after %.0fs",
              kWatchdogTimeout);
        strongSelf->_running = NO;
        [strongSelf refreshState];
    });
}

@end
