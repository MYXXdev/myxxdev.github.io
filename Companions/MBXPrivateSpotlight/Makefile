TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXPrivateSpotlight
MBXPrivateSpotlight_FILES = Tweak.m
MBXPrivateSpotlight_FRAMEWORKS = UIKit
MBXPrivateSpotlight_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tweak.mk
