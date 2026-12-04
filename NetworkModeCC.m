#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#import "CCFallbackGlyph.h"

#import <dlfcn.h>
#import <objc/message.h>

// Minimal declaration for the private class supplied by ControlCenterUIKit in
// SpringBoard. Keeping it local lets the bundle build with a public SDK.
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
static CFStringRef const kPreferencesDomain =
    CFSTR("com.local.networkmodecc.roothide");
static CFStringRef const kFiveGEnabledKey = CFSTR("FiveGEnabled");

static CTServerConnectionCreateFunction CTServerConnectionCreate = NULL;
static CTServerConnectionSetRATSelectionFunction
    CTServerConnectionSetRATSelection = NULL;
static CFStringRef kLTESelection = NULL;
static CFStringRef kFiveGSelection = NULL;
static void *coreTelephonyHandle = NULL;

static void NetworkModeConnectionCallback(void) {}

static CFStringRef LoadCoreTelephonyString(void *handle,
                                           const char *symbolName) {
    CFStringRef *symbol = (CFStringRef *)dlsym(handle, symbolName);
    return symbol != NULL ? *symbol : NULL;
}

static BOOL LoadCoreTelephonySymbols(void) {
    if (CTServerConnectionCreate != NULL &&
        CTServerConnectionSetRATSelection != NULL &&
        kLTESelection != NULL && kFiveGSelection != NULL) {
        return YES;
    }

    if (coreTelephonyHandle == NULL) {
        coreTelephonyHandle = dlopen(kCoreTelephonyPath.fileSystemRepresentation,
                                     RTLD_LAZY | RTLD_LOCAL);
    }
    if (coreTelephonyHandle == NULL) {
        NSLog(@"[NetworkModeCC] unable to load CoreTelephony: %s", dlerror());
        return NO;
    }

    CTServerConnectionCreate =
        (CTServerConnectionCreateFunction)dlsym(
            coreTelephonyHandle, "_CTServerConnectionCreate");
    CTServerConnectionSetRATSelection =
        (CTServerConnectionSetRATSelectionFunction)dlsym(
            coreTelephonyHandle, "_CTServerConnectionSetRATSelection");

    // CoreTelephony private RAT values used by Apple's registration service:
    // 6 = LTE (4G), 11 = generic NR (5G, allowing SA/NSA as supported).
    kLTESelection = LoadCoreTelephonyString(
        coreTelephonyHandle, "kCTRegistrationRATSelection6");
    kFiveGSelection = LoadCoreTelephonyString(
        coreTelephonyHandle, "kCTRegistrationRATSelection11");

    BOOL ready = CTServerConnectionCreate != NULL &&
                 CTServerConnectionSetRATSelection != NULL &&
                 kLTESelection != NULL && kFiveGSelection != NULL;
    if (!ready) {
        NSLog(@"[NetworkModeCC] required CoreTelephony symbols unavailable");
    }
    return ready;
}

/// Pre-render a template UIImage containing the given text.
/// Called exactly twice at init — never in the render hot path.
static UIImage *MakeModeIcon(NSString *text) {
    CGRect rect = CGRectMake(0, 0, 70, 70);
    UIGraphicsBeginImageContextWithOptions(rect.size, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    // Fill transparent background so the image is clean.
    CGContextClearRect(ctx, rect);

    NSDictionary *attrs = @{
        NSFontAttributeName:
            [UIFont systemFontOfSize:22.0 weight:UIFontWeightBold],
        NSForegroundColorAttributeName: UIColor.blackColor,
    };
    CGSize textSize = [text sizeWithAttributes:attrs];
    CGPoint origin = CGPointMake(
        (rect.size.width - textSize.width) * 0.5,
        (rect.size.height - textSize.height) * 0.5);
    [text drawAtPoint:origin withAttributes:attrs];

    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@interface NetworkModeCC : CCUIToggleModule
@end

@implementation NetworkModeCC {
    BOOL _fiveGEnabled;
    BOOL _coreTelephonyAvailable;

    // Cached template images — generated once, reused forever.
    UIImage *_icon4G;
    UIImage *_icon5G;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        // Pre-render BOTH icons once so iconGlyph (called at display refresh
        // rate) does zero heavy work.
        _icon4G = MakeModeIcon(@"4G");
        _icon5G = MakeModeIcon(@"5G");

        _coreTelephonyAvailable = LoadCoreTelephonySymbols();

        CFPropertyListRef storedValue =
            CFPreferencesCopyAppValue(kFiveGEnabledKey, kPreferencesDomain);
        if (storedValue != NULL &&
            CFGetTypeID(storedValue) == CFBooleanGetTypeID()) {
            _fiveGEnabled = CFBooleanGetValue((CFBooleanRef)storedValue);
        } else {
            // The safe default is LTE. The module records future selections.
            _fiveGEnabled = NO;
        }
        if (storedValue != NULL) {
            CFRelease(storedValue);
        }
    }
    return self;
}

// ── CCUIToggleModule overrides ─────────────────────────────────────────────

- (UIImage *)iconGlyph {
    // Hot path — called every frame CC renders. Just return a cached image.
    if (_icon4G == nil) _icon4G = CCFallbackGlyph();
    if (_icon5G == nil) _icon5G = CCFallbackGlyph();
    return _fiveGEnabled ? _icon5G : _icon4G;
}

- (UIColor *)selectedColor {
    return [UIColor colorWithRed:0.12 green:0.48 blue:0.96 alpha:1.0];
}

- (BOOL)isSelected {
    return _fiveGEnabled;
}

// ── Network switching ──────────────────────────────────────────────────────

- (BOOL)applyFiveGEnabled:(BOOL)enabled {
    if (!_coreTelephonyAvailable && !LoadCoreTelephonySymbols()) {
        NSLog(@"[NetworkModeCC] cannot switch network mode: API unavailable");
        return NO;
    }
    _coreTelephonyAvailable = YES;

    CFStringRef selection = enabled ? kFiveGSelection : kLTESelection;
    CTServerConnectionRef connection = CTServerConnectionCreate(
        kCFAllocatorDefault, (void *)NetworkModeConnectionCallback, NULL);
    if (connection == NULL) {
        NSLog(@"[NetworkModeCC] failed to create CoreTelephony connection");
        return NO;
    }

    // The final argument selects the primary cellular line.
    CTServerConnectionSetRATSelection(connection, selection, NULL);
    NSLog(@"[NetworkModeCC] requested %@ mode", enabled ? @"5G" : @"4G/LTE");
    return YES;
}

- (void)setSelected:(BOOL)selected {
    if (![self applyFiveGEnabled:selected]) {
        [self refreshState];
        return;
    }

    _fiveGEnabled = selected;
    CFPreferencesSetAppValue(kFiveGEnabledKey,
                             selected ? kCFBooleanTrue : kCFBooleanFalse,
                             kPreferencesDomain);
    CFPreferencesAppSynchronize(kPreferencesDomain);

    // A single refreshState is sufficient.  CCUIToggleModule internally
    // updates the glyph after refreshState returns.
    [self refreshState];
}

@end
