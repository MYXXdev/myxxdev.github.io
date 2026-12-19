TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = OneBrowser
include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = OneBrowser
OneBrowser_FILES = main.m MBXPBAppDelegate.m MBXPBBrowserController.m MBXPBPrivacy.m MBXPBProbe.m
OneBrowser_FRAMEWORKS = UIKit Foundation WebKit QuartzCore
OneBrowser_CFLAGS = -fobjc-arc -Wall -Wextra

include $(THEOS_MAKE_PATH)/application.mk
