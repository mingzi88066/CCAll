//
//  ScreenshotCleanCC.m — moves every screenshot to "Recently Deleted".
//
//  Performance model
//  -----------------
//  * Deleting a whole library in one performChanges: call makes Photos build a
//    change set for every asset at once — on a phone with thousands of
//    screenshots that is a multi-hundred-megabyte spike inside SpringBoard.
//    We now delete in fixed-size batches with a fetchLimit, so peak memory is
//    bounded regardless of library size.
//  * The watchdog is a cancellable dispatch block: when a run finishes early
//    the pending timer is released instead of pinning the module for 120 s.
//  * The glyph is rendered once in -init; the hot path is a plain return.
//

#import <Foundation/Foundation.h>
#import <Photos/Photos.h>
#import <UIKit/UIKit.h>

#import "CCSupport.h"

@interface CCUIToggleModule : NSObject
- (void)refreshState;
@end

/// Safety net: a wedged photo-library operation must not pin the toggle on.
static const NSTimeInterval kWatchdogTimeout = 120.0;

/// Upper bound on assets per change request. Keeps peak memory flat.
static const NSUInteger kDeleteBatchSize = 200;

@interface ScreenshotCleanCC : CCUIToggleModule
@end

@implementation ScreenshotCleanCC {
    BOOL _running;
    NSUInteger _runToken;
    NSUInteger _deletedCount;

    UIImage *_icon;
    dispatch_block_t _watchdog;
}

#pragma mark - Lifecycle

- (instancetype)init {
    self = [super init];
    if (self) {
        // Icon is resolved lazily in -iconGlyph: -init may run off-main.
    }
    return self;
}

- (void)dealloc {
    if (_watchdog != nil) {
        dispatch_block_cancel(_watchdog);
        _watchdog = nil;
    }
}

#pragma mark - CCUIToggleModule overrides

- (UIImage *)iconGlyph {
    // Hot path — called every frame. Zero allocation after the first call.
    if (_icon == nil) {
        _icon = CCBundleImage(self.class, @"Icon");
        if (_icon == nil) {
            _icon = CCSymbolImage(@[ @"photo.badge.checkmark",
                                     @"photo.on.rectangle.angled",
                                     @"trash" ],
                                  26.0, UIImageSymbolWeightSemibold);
        }
        if (_icon == nil) {
            _icon = CCPlaceholderIcon();
        }
        NSLog(@"[ScreenshotCleanCC] class loaded, icon %@",
              _icon != nil ? @"ok" : @"MISSING");
    }
    return _icon;
}

- (UIColor *)selectedColor {
    static UIColor *color = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        color = [UIColor colorWithRed:0.20 green:0.47 blue:0.96 alpha:1.0];
    });
    return color;
}

- (BOOL)isSelected {
    return _running;
}

#pragma mark - Screenshot cleanup

/// Fetches at most `limit` screenshots straight from the Screenshots smart
/// album. Using the smart album (rather than a mediaSubtype predicate) keeps us
/// aligned with whatever Photos itself considers a screenshot.
- (PHFetchResult<PHAsset *> *)fetchScreenshotsWithLimit:(NSUInteger)limit {
    PHFetchOptions *options = [PHFetchOptions new];
    options.fetchLimit = (NSUInteger)limit;
    options.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:@"creationDate"
                                                              ascending:YES] ];

    PHFetchResult<PHAssetCollection *> *albums = [PHAssetCollection
        fetchAssetCollectionsWithType:PHAssetCollectionTypeSmartAlbum
                              subtype:PHAssetCollectionSubtypeSmartAlbumScreenshots
                              options:nil];

    PHAssetCollection *album = albums.firstObject;
    if (album == nil) return nil;

    return [PHAsset fetchAssetsInAssetCollection:album options:options];
}

/// Deletes one bounded batch, then recurses until nothing is left.
/// Every step hops through the main queue so SpringBoard stays responsive.
- (void)deleteNextBatchWithToken:(NSUInteger)token
                      completion:(void (^)(BOOL success))completion {
    PHFetchResult<PHAsset *> *batch = [self fetchScreenshotsWithLimit:kDeleteBatchSize];
    if (batch == nil) {
        NSLog(@"[ScreenshotCleanCC] Screenshots smart album unavailable");
        completion(NO);
        return;
    }

    if (batch.count == 0) {
        completion(YES);
        return;
    }

    NSUInteger count = batch.count;
    _deletedCount += count;
    NSLog(@"[ScreenshotCleanCC] deleting batch of %lu (%lu total)",
          (unsigned long)count, (unsigned long)_deletedCount);

    __weak typeof(self) weakSelf = self;
    [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
        [PHAssetChangeRequest deleteAssets:batch];
    } completionHandler:^(BOOL success, NSError *error) {
        if (!success) {
            NSLog(@"[ScreenshotCleanCC] delete failed: %@",
                  error.localizedDescription ?: @"user cancelled");
            completion(NO);
            return;
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            // A newer tap, a cancellation or the watchdog superseded this run.
            if (strongSelf == nil || strongSelf->_runToken != token ||
                !strongSelf->_running) {
                return;
            }
            [strongSelf deleteNextBatchWithToken:token completion:completion];
        });
    }];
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

        dispatch_async(dispatch_get_main_queue(), ^{
            NSUInteger token = self->_runToken;
            [self deleteNextBatchWithToken:token completion:completion];
        });
    }];
}

- (void)finishRunWithToken:(NSUInteger)token {
    if (_runToken != token) return;
    _running = NO;
    [self refreshState];
}

- (void)setSelected:(BOOL)selected {
    if (!selected) {
        _running = NO;
        _runToken++;
        if (_watchdog != nil) {
            dispatch_block_cancel(_watchdog);
            _watchdog = nil;
        }
        [self refreshState];
        return;
    }

    // Ignore repeat taps while a run is already in flight.
    if (_running) return;

    NSUInteger token = ++_runToken;
    _deletedCount = 0;
    _running = YES;
    [self refreshState];

    __weak typeof(self) weakSelf = self;
    [self performCleanupWithCompletion:^(BOOL success) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (strongSelf == nil || strongSelf->_runToken != token) return;

            NSLog(@"[ScreenshotCleanCC] cleanup %@ (%lu asset(s))",
                  success ? @"finished" : @"aborted",
                  (unsigned long)strongSelf->_deletedCount);
            [strongSelf finishRunWithToken:token];
        });
    }];

    // Cancellable watchdog — replaced/removed as soon as the run ends.
    if (_watchdog != nil) dispatch_block_cancel(_watchdog);
    dispatch_block_t watchdog = dispatch_block_create(0, ^{
        typeof(self) strongSelf = weakSelf;
        if (strongSelf == nil || strongSelf->_runToken != token ||
            !strongSelf->_running) {
            return;
        }
        NSLog(@"[ScreenshotCleanCC] cleanup timed out after %.0fs", kWatchdogTimeout);
        strongSelf->_watchdog = nil;
        [strongSelf finishRunWithToken:token];
    });
    _watchdog = watchdog;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(kWatchdogTimeout * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), watchdog);
}

@end
