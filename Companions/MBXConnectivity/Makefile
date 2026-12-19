TARGET = iphone:clang:latest:15.0
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXConnectivity
MBXConnectivity_FILES = Tweak.xm
MBXConnectivity_CFLAGS = -fobjc-arc
MBXConnectivity_FRAMEWORKS = UIKit Foundation QuartzCore Contacts
include $(THEOS_MAKE_PATH)/tweak.mk
