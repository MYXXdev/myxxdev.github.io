TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXPrivateCallService
MBXPrivateCallService_FILES = Tweak.m
MBXPrivateCallService_FRAMEWORKS = Foundation
MBXPrivateCallService_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tweak.mk
