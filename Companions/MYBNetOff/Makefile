TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MYBNetOff
MYBNetOff_FILES = Tweak.m
MYBNetOff_FRAMEWORKS = Foundation
MYBNetOff_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tweak.mk
