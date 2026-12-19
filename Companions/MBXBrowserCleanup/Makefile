TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXBrowserCleanup
MBXBrowserCleanup_FILES = Tweak.xm
MBXBrowserCleanup_FRAMEWORKS = UIKit WebKit
MBXBrowserCleanup_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tweak.mk
