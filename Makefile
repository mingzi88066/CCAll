FINALPACKAGE = 1
THEOS_PACKAGE_SCHEME = rootless
TARGET = iphone:clang:latest:15.0
# arm64 only: the arm64e objects emitted by this Linux toolchain are rejected
# by ld64 as "incompatible arm64e ABI", so shipping that slice would let dyld
# pick a broken one on A12+. An arm64 slice loads fine inside an arm64e
# SpringBoard; this is the same setting the first working build used.
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

# ── 5 modules, one .deb. Each is compiled into its own .bundle and staged
# under /Library/ControlCenter/Bundles/. Each bundle keeps a private resource
# directory (<Name>/Resources) so their Info.plist files never collide. ──────
BUNDLE_NAME = QuantumultXCC ShadowrocketCC ScreenshotCleanCC PersonalHotspotCC NetworkModeCC

# ── QuantumultXCC: launches com.crossutility.quantumult-x ──────────────────
QuantumultXCC_FILES = QuantumultXCC.m
QuantumultXCC_CFLAGS = -fobjc-arc
QuantumultXCC_FRAMEWORKS = Foundation UIKit
QuantumultXCC_LDFLAGS = -Wl,-undefined,dynamic_lookup
QuantumultXCC_INSTALL_PATH = /Library/ControlCenter/Bundles
QuantumultXCC_RESOURCE_DIRS = QuantumultXCC/Resources

# ── ShadowrocketCC: launches com.liguangming.Shadowrocket ──────────────────
ShadowrocketCC_FILES = ShadowrocketCC.m
ShadowrocketCC_CFLAGS = -fobjc-arc
ShadowrocketCC_FRAMEWORKS = Foundation UIKit
ShadowrocketCC_LDFLAGS = -Wl,-undefined,dynamic_lookup
ShadowrocketCC_INSTALL_PATH = /Library/ControlCenter/Bundles
ShadowrocketCC_RESOURCE_DIRS = ShadowrocketCC/Resources

# ── ScreenshotCleanCC: moves screenshots to Recently Deleted ───────────────
ScreenshotCleanCC_FILES = ScreenshotCleanCC.m
ScreenshotCleanCC_CFLAGS = -fobjc-arc
ScreenshotCleanCC_FRAMEWORKS = Foundation UIKit Photos
ScreenshotCleanCC_LDFLAGS = -Wl,-undefined,dynamic_lookup
ScreenshotCleanCC_INSTALL_PATH = /Library/ControlCenter/Bundles
ScreenshotCleanCC_RESOURCE_DIRS = ScreenshotCleanCC/Resources

# ── PersonalHotspotCC: toggles personal hotspot ────────────────────────────
PersonalHotspotCC_FILES = PersonalHotspotCC.m
PersonalHotspotCC_CFLAGS = -fobjc-arc
PersonalHotspotCC_FRAMEWORKS = Foundation UIKit
PersonalHotspotCC_LDFLAGS = -Wl,-undefined,dynamic_lookup
PersonalHotspotCC_INSTALL_PATH = /Library/ControlCenter/Bundles
PersonalHotspotCC_RESOURCE_DIRS = PersonalHotspotCC/Resources

# ── NetworkModeCC: switches LTE/4G ⇄ 5G NR ─────────────────────────────────
NetworkModeCC_FILES = NetworkModeCC.m
NetworkModeCC_CFLAGS = -fobjc-arc
NetworkModeCC_FRAMEWORKS = Foundation UIKit QuartzCore
NetworkModeCC_LDFLAGS = -Wl,-undefined,dynamic_lookup
NetworkModeCC_INSTALL_PATH = /Library/ControlCenter/Bundles
NetworkModeCC_RESOURCE_DIRS = NetworkModeCC/Resources

include $(THEOS_MAKE_PATH)/bundle.mk

after-install::
	install.exec "sbreload"