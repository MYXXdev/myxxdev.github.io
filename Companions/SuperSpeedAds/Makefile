TARGET = iphone:clang:latest:15.0
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXSuperSpeedAds
MBXSuperSpeedAds_FILES = Tweak.xm
MBXSuperSpeedAds_CFLAGS = -fobjc-arc
MBXSuperSpeedAds_CCFLAGS = -std=c++11 -fno-rtti -fno-exceptions -DNDEBUG
MBXSuperSpeedAds_FRAMEWORKS = UIKit QuartzCore CoreGraphics AVFoundation WebKit
include $(THEOS_MAKE_PATH)/tweak.mk

