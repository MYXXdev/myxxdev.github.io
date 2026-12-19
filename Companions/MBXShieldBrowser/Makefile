TARGET = iphone:clang:latest:15.0
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXShieldBrowser
MBXShieldBrowser_FILES = Tweak.xm
MBXShieldBrowser_CFLAGS = -fobjc-arc -Wall -Wextra
MBXShieldBrowser_FRAMEWORKS = Foundation WebKit UIKit QuartzCore JavaScriptCore
include $(THEOS_MAKE_PATH)/tweak.mk
