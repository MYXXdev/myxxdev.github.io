TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MBXReserve
MBXReserve_FILES = Tweak.m
MBXReserve_CFLAGS = -fobjc-arc -Wall -Wno-unused-function
MBXReserve_FRAMEWORKS = UIKit Foundation CoreFoundation IOKit
MBXReserve_LIBRARIES = roothide

include $(THEOS_MAKE_PATH)/tweak.mk
