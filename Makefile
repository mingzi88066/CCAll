FINALPACKAGE = 1
THEOS_PACKAGE_SCHEME = rootless
TARGET = iphone:clang:latest:15.0
# arm64 only on purpose: every iOS 15+ device can load an arm64 slice into an
# arm64e process, while the arm64e objects emitted by the Linux toolchain are
# flagged "incompatible arm64e ABI" by ld64 (ABI v1 vs v2). Shipping a fat
# binary would let dyld pick that broken slice on A12+ hardware.
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

# ── 5 modules, one .deb. Each is compiled into its own .bundle and staged
# under /Library/ControlCenter/Bundles/. Each bundle keeps a private resource
# directory (<Name>/Resources) so their Info.plist files never collide. ──────
BUNDLE_NAME = QuantumultXCC ShadowrocketCC ScreenshotCleanCC PersonalHotspotCC NetworkModeCC

# ── Shared helpers (FrontBoard launch + cached icon resolution).
# Every bundle links its own copy; the symbols stay private because each
# bundle is loaded with RTLD_LOCAL. ─────────────────────────────────────────
CC_COMMON_FILES = CCSupport.m
CC_COMMON_CFLAGS = -fobjc-arc

# ── QuantumultXCC: launches com.crossutility.quantumult-x ──────────────────
QuantumultXCC_FILES = QuantumultXCC.m $(CC_COMMON_FILES)
QuantumultXCC_CFLAGS = $(CC_COMMON_CFLAGS)
QuantumultXCC_FRAMEWORKS = Foundation UIKit
QuantumultXCC_LDFLAGS = -Wl,-undefined,dynamic_lookup
QuantumultXCC_INSTALL_PATH = /Library/ControlCenter/Bundles
QuantumultXCC_RESOURCE_DIRS = QuantumultXCC/Resources

# ── ShadowrocketCC: launches com.liguangming.Shadowrocket ──────────────────
ShadowrocketCC_FILES = ShadowrocketCC.m $(CC_COMMON_FILES)
ShadowrocketCC_CFLAGS = $(CC_COMMON_CFLAGS)
ShadowrocketCC_FRAMEWORKS = Foundation UIKit
ShadowrocketCC_LDFLAGS = -Wl,-undefined,dynamic_lookup
ShadowrocketCC_INSTALL_PATH = /Library/ControlCenter/Bundles
ShadowrocketCC_RESOURCE_DIRS = ShadowrocketCC/Resources

# ── ScreenshotCleanCC: moves screenshots to Recently Deleted ───────────────
ScreenshotCleanCC_FILES = ScreenshotCleanCC.m $(CC_COMMON_FILES)
ScreenshotCleanCC_CFLAGS = $(CC_COMMON_CFLAGS)
ScreenshotCleanCC_FRAMEWORKS = Foundation UIKit Photos
ScreenshotCleanCC_LDFLAGS = -Wl,-undefined,dynamic_lookup
ScreenshotCleanCC_INSTALL_PATH = /Library/ControlCenter/Bundles
ScreenshotCleanCC_RESOURCE_DIRS = ScreenshotCleanCC/Resources

# ── PersonalHotspotCC: toggles personal hotspot ────────────────────────────
PersonalHotspotCC_FILES = PersonalHotspotCC.m $(CC_COMMON_FILES)
PersonalHotspotCC_CFLAGS = $(CC_COMMON_CFLAGS)
PersonalHotspotCC_FRAMEWORKS = Foundation UIKit
PersonalHotspotCC_LDFLAGS = -Wl,-undefined,dynamic_lookup
PersonalHotspotCC_INSTALL_PATH = /Library/ControlCenter/Bundles
PersonalHotspotCC_RESOURCE_DIRS = PersonalHotspotCC/Resources

# ── NetworkModeCC: switches LTE/4G ⇄ 5G NR ─────────────────────────────────
NetworkModeCC_FILES = NetworkModeCC.m $(CC_COMMON_FILES)
NetworkModeCC_CFLAGS = $(CC_COMMON_CFLAGS)
NetworkModeCC_FRAMEWORKS = Foundation UIKit QuartzCore
NetworkModeCC_LDFLAGS = -Wl,-undefined,dynamic_lookup
NetworkModeCC_INSTALL_PATH = /Library/ControlCenter/Bundles
NetworkModeCC_RESOURCE_DIRS = NetworkModeCC/Resources

include $(THEOS_MAKE_PATH)/bundle.mk

after-install::
	install.exec "sbreload"
