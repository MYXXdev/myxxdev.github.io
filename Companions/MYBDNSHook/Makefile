TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MYBDNSHook
MYBDNSHook_FILES = Tweak.xm
MYBDNSHook_CFLAGS = -fobjc-arc
MYBDNSHook_FRAMEWORKS = Foundation
include $(THEOS_MAKE_PATH)/tweak.mk
