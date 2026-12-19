TARGET = iphone:clang:latest:15.0
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXShieldRedirects
MBXShieldRedirects_FILES = Tweak.xm
MBXShieldRedirects_CFLAGS = -fobjc-arc -Wall -Wextra
MBXShieldRedirects_FRAMEWORKS = UIKit Foundation QuartzCore
include $(THEOS_MAKE_PATH)/tweak.mk
