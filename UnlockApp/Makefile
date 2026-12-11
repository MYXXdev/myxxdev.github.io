include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = OneUnlock
OneUnlock_FILES = main.m OUAppDelegate.m OUSetup.m
OneUnlock_FRAMEWORKS = UIKit Foundation LocalAuthentication
OneUnlock_CFLAGS = -fobjc-arc -Wall -Wextra
OneUnlock_CODESIGN_FLAGS = -Sentitlements.plist
INSTALL_TARGET_PROCESSES = OneUnlock

include $(THEOS_MAKE_PATH)/application.mk
