THEOS_PACKAGE_SCHEME = rootless
ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = SpringBoard
include $(THEOS)/makefiles/common.mk
BUNDLE_NAME = MYbloXXOneControlCenter
MYbloXXOneControlCenter_FILES = MYbloXXOneControlCenter.m
MYbloXXOneControlCenter_FRAMEWORKS = Foundation UIKit
MYbloXXOneControlCenter_LDFLAGS = -Wl,-undefined,dynamic_lookup
MYbloXXOneControlCenter_INSTALL_PATH = /Library/ControlCenter/Bundles
MYbloXXOneControlCenter_CFLAGS = -fobjc-arc -Wall -Wextra
include $(THEOS_MAKE_PATH)/bundle.mk
