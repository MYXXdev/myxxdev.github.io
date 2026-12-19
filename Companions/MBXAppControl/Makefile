TARGET = iphone:clang:latest:15.0
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXAppControl
MBXAppControl_FILES = Tweak.xm
MBXAppControl_CFLAGS = -fobjc-arc
MBXAppControl_FRAMEWORKS = UIKit Foundation
include $(THEOS_MAKE_PATH)/tweak.mk
