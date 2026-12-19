TARGET = iphone:clang:latest:15.0
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXSupervisionSign
MBXSupervisionSign_FILES = Tweak.xm
MBXSupervisionSign_CFLAGS = -fobjc-arc
MBXSupervisionSign_FRAMEWORKS = UIKit Foundation CFNetwork
include $(THEOS_MAKE_PATH)/tweak.mk
