TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXMessageFirewall
MBXMessageFirewall_FILES = Tweak.m
MBXMessageFirewall_FRAMEWORKS = Foundation
MBXMessageFirewall_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tweak.mk
