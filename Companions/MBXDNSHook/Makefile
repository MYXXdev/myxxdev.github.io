TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXDNSHook
MBXDNSHook_FILES = Tweak.xm
MBXDNSHook_CFLAGS = -fobjc-arc
MBXDNSHook_FRAMEWORKS = Foundation
include $(THEOS_MAKE_PATH)/tweak.mk
