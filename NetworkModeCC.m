//
//  NetworkModeCC.m — 4G/LTE ⇄ 5G NR switch for Control Center.
//
//  Performance model
//  -----------------
//  * The two glyphs used to be rasterised with CoreGraphics inside -init, which
//    runs while Control Center is cold-loading every module.  They are now
//    rendered on first display only, and reused forever after.
//  * CoreTelephony is dlopen'd lazily on first actual switch instead of in
//    -init, so simply opening Control Center never touches the CT framework.
//  * CTServerConnectionCreate used to run on every tap and was never released —
//    one leaked XPC connection per toggle.  The connection is now created once,
//    reused, and CFRelease'd in -dealloc.
//  * _CTServerConnectionSetRATSelection can block while the baseband is busy,
//    so it runs on a private serial queue: the toggle paints instantly and the
//    switch happens behind it.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import <dlfcn.h>
#import <objc/message.h>

#import "CCSupport.h"

@interface CCUIToggleModule : NSObject
- (void)refreshState;
@end

typedef void *CTServerConnectionRef;
typedef CTServerConnectionRef (*CTServerConnectionCreateFunction)(
    CFAllocatorRef allocator, void *callback, void *context);
typedef void *(*CTServerConnectionSetRATSelectionFunction)(
    CTServerConnectionRef connection, CFStringRef selection, void *line);

static NSString *const kCoreTelephonyPath =
    @"/System/Library/Frameworks/CoreTelephony.framework/CoreTelephony";
static CFStringRef const kPreferencesDomain = CFSTR("com.local.networkmodecc.roothide");
static CFStringRef const kFiveGEnabledKey = CFSTR("FiveGEnabled");

static CTServerConnectionCreateFunction CTServerConnectionCreate = NULL;
static CTServerConnectionSetRATSelectionFunction CTServerConnectionSetRATSelection = NULL;
static CFStringRef kLTESelection = NULL;
static CFStringRef kFiveGSelection = NULL;
static void *coreTelephonyHandle = NULL;
static BOOL coreTelephonySymbolsResolved = NO;

static void NetworkModeConnectionCallback(void) {}

static CFStringRef LoadCoreTelephonyString(void *handle, const char *symbolName) {
    CFStringRef *symbol = (CFStringRef *)dlsym(handle, symbolName);
    return symbol != NULL ? *symbol : NULL;
}

static BOOL LoadCoreTelephonySymbols(void) {
    if (coreTelephonySymbolsResolved) {
        return CTServerConnectionCreate != NULL &&
               CTServerConnectionSetRATSelection != NULL &&
               kLTESelection != NULL && kFiveGSelection != NULL;
    }
    coreTelephonySymbolsResolved = YES;

    if (coreTelephonyHandle == NULL) {
        coreTelephonyHandle = dlopen(kCoreTelephonyPath.fileSystemRepresentation,
                                     RTLD_LAZY | RTLD_LOCAL);
    }
    if (coreTelephonyHandle == NULL) {
        NSLog(@"[NetworkModeCC] unable to load CoreTelephony: %s", dlerror());
        return NO;
    }

    CTServerConnectionCreate =
        (CTServerConnectionCreateFunction)dlsym(coreTelephonyHandle,
                                                "_CTServerConnectionCreate");
    CTServerConnectionSetRATSelection =
        (CTServerConnectionSetRATSelectionFunction)dlsym(
            coreTelephonyHandle, "_CTServerConnectionSetRATSelection");

    // CoreTelephony private RAT values used by Apple's registration service:
    // 6 = LTE (4G), 11 = generic NR (5G, allowing SA/NSA as supported).
    kLTESelection = LoadCoreTelephonyString(coreTelephonyHandle,
                                            "kCTRegistrationRATSelection6");
    kFiveGSelection = LoadCoreTelephonyString(coreTelephonyHandle,
                                              "kCTRegistrationRATSelection11");

    BOOL ready = CTServerConnectionCreate != NULL &&
                 CTServerConnectionSetRATSelection != NULL &&
                 kLTESelection != NULL && kFiveGSelection != NULL;
    if (!ready) {
        NSLog(@"[NetworkModeCC] required CoreTelephony symbols unavailable");
    }
    return ready;
}

@interface NetworkModeCC : CCUIToggleModule
@end

@implementation NetworkModeCC {
    BOOL _fiveGEnabled;

    UIImage *_icon4G;
    UIImage *_icon5G;

    // One long-lived CoreTelephony connection, created on _ctQueue only.
    CTServerConnectionRef _connection;
    dispatch_queue_t _ctQueue;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        // Cheap: a BOOL read from CFPreferences, no dlopen, no drawing.
        CFPropertyListRef storedValue =
            CFPreferencesCopyAppValue(kFiveGEnabledKey, kPreferencesDomain);
        if (storedValue != NULL && CFGetTypeID(storedValue) == CFBooleanGetTypeID()) {
            _fiveGEnabled = CFBooleanGetValue((CFBooleanRef)storedValue);
        } else {
            _fiveGEnabled = NO;  // LTE is the safe default
        }
        if (storedValue != NULL) CFRelease(storedValue);

        _ctQueue = dispatch_queue_create("com.local.networkmodecc.ct",
                                         DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (void)dealloc {
    if (_connection != NULL) {
        CFRelease(_connection);
        _connection = NULL;
    }
}

#pragma mark - Icons

/// Last-resort glyph: rasterised text. Only runs when the bundled PNG is
/// missing. Uses UIGraphicsImageRenderer so it also works off the main thread
/// (the legacy UIGraphicsBeginImageContext family silently returns nil there).
static UIImage *RenderModeIcon(NSString *text) {
    UIGraphicsImageRendererFormat *format =
        [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    format.scale = 2.0;

    UIGraphicsImageRenderer *renderer =
        [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(60.0, 60.0)
                                               format:format];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        NSDictionary *attrs = @{
            NSFontAttributeName : [UIFont systemFontOfSize:22.0 weight:UIFontWeightBold],
            NSForegroundColorAttributeName : UIColor.blackColor,
        };
        CGSize textSize = [text sizeWithAttributes:attrs];
        CGPoint origin = CGPointMake((60.0 - textSize.width) * 0.5,
                                     (60.0 - textSize.height) * 0.5);
        [text drawAtPoint:origin withAttributes:attrs];
    }];

    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

- (void)loadIconsIfNeeded {
    if (_icon4G != nil && _icon5G != nil) return;

    _icon4G = CCBundleImage(self.class, @"Icon4G");
    _icon5G = CCBundleImage(self.class, @"Icon5G");

    if (_icon4G == nil) _icon4G = RenderModeIcon(@"4G");
    if (_icon5G == nil) _icon5G = RenderModeIcon(@"5G");

    if (_icon4G == nil) _icon4G = CCPlaceholderIcon();
    if (_icon5G == nil) _icon5G = CCPlaceholderIcon();

    NSLog(@"[NetworkModeCC] class loaded, icons %@",
          (_icon4G != nil && _icon5G != nil) ? @"ok" : @"MISSING");
}

#pragma mark - CCUIToggleModule overrides

- (UIImage *)iconGlyph {
    // Hot path — called every frame. Cached after the first frame.
    if (_icon4G == nil || _icon5G == nil) {
        [self loadIconsIfNeeded];
    }
    return _fiveGEnabled ? _icon5G : _icon4G;
}

- (UIColor *)selectedColor {
    static UIColor *color = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        color = [UIColor colorWithRed:0.12 green:0.48 blue:0.96 alpha:1.0];
    });
    return color;
}

- (BOOL)isSelected {
    return _fiveGEnabled;
}

#pragma mark - Network switching

/// Performs the RAT selection. Must run on _ctQueue.
- (BOOL)performRATSelection:(BOOL)fiveG {
    if (!LoadCoreTelephonySymbols()) {
        NSLog(@"[NetworkModeCC] cannot switch network mode: API unavailable");
        return NO;
    }

    if (_connection == NULL) {
        _connection = CTServerConnectionCreate(kCFAllocatorDefault,
                                               (void *)NetworkModeConnectionCallback,
                                               NULL);
    }
    if (_connection == NULL) {
        NSLog(@"[NetworkModeCC] failed to create CoreTelephony connection");
        return NO;
    }

    CFStringRef selection = fiveG ? kFiveGSelection : kLTESelection;
    // Final argument NULL selects the primary cellular line.
    CTServerConnectionSetRATSelection(_connection, selection, NULL);
    return YES;
}

- (void)setSelected:(BOOL)selected {
    BOOL previous = _fiveGEnabled;

    // Paint first: the baseband round-trip must never stall the tap.
    _fiveGEnabled = selected;
    CFPreferencesSetAppValue(kFiveGEnabledKey,
                             selected ? kCFBooleanTrue : kCFBooleanFalse,
                             kPreferencesDomain);
    CFPreferencesAppSynchronize(kPreferencesDomain);
    [self refreshState];

    __weak typeof(self) weakSelf = self;
    dispatch_async(_ctQueue, ^{
        typeof(self) strongSelf = weakSelf;
        if (strongSelf == nil) return;

        BOOL applied = [strongSelf performRATSelection:selected];
        NSLog(@"[NetworkModeCC] requested %@ mode (%@)",
              selected ? @"5G" : @"4G/LTE", applied ? @"sent" : @"FAILED");
        if (applied) return;

        // Roll the UI back to reality when the request could not be issued.
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf2 = weakSelf;
            if (strongSelf2 == nil || strongSelf2->_fiveGEnabled != selected) return;
            strongSelf2->_fiveGEnabled = previous;
            CFPreferencesSetAppValue(kFiveGEnabledKey,
                                     previous ? kCFBooleanTrue : kCFBooleanFalse,
                                     kPreferencesDomain);
            CFPreferencesAppSynchronize(kPreferencesDomain);
            [strongSelf2 refreshState];
        });
    });
}

@end
