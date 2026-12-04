//
//  CCSupport.h — shared helpers for all five Control Center bundles.
//
//  Everything in here is deliberately stateless and allocation-free on the
//  hot paths, because these symbols are linked into bundles that live inside
//  SpringBoard.  A leak or a per-frame allocation here shows up as heat,
//  jank and battery drain for the whole system.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Launch an application through SpringBoard's native open-application path.
///
/// Tries, in order:
///   1. FBSSystemService      `openApplication:options:withResult:`
///   2. FBSOpenApplicationService `openApplication:withOptions:completion:`
///   3. LSApplicationWorkspace    `openSensitiveURL:withOptions:`
///
/// Returns YES when at least one channel accepted the request.
BOOL CCLaunchApplication(NSString *bundleID);

/// First SF Symbol that exists among @c candidateNames, rendered once.
/// Call at init and cache the result — never from -iconGlyph.
UIImage *CCSymbolImage(NSArray<NSString *> *candidateNames,
                       CGFloat pointSize,
                       UIImageSymbolWeight weight);

/// The bundle's `Icon` image asset, resolved against the class's own bundle
/// (NOT -[NSBundle mainBundle], which points at SpringBoard).
UIImage *CCBundleIcon(Class cls);

/// Any image asset from the class's own bundle, already switched to
/// UIImageRenderingModeAlwaysTemplate so Control Center tints it correctly
/// (white on the dark CC background, dark in the Settings list).
UIImage *CCBundleImage(Class cls, NSString *name);

/// Absolutely-never-nil glyph. Used as the last rung of the icon chain: a
/// module whose -iconGlyph returns nil is skipped by Control Center and shows
/// up as an empty square in Settings, which is exactly the bug we are fixing.
UIImage *CCPlaceholderIcon(void);

#ifdef __cplusplus
}
#endif
