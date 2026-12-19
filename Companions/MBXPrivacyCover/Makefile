TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXPrivacyCover
MBXPrivacyCover_FILES = Tweak.xm
MBXPrivacyCover_FRAMEWORKS = UIKit LocalAuthentication
MBXPrivacyCover_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tweak.mk
