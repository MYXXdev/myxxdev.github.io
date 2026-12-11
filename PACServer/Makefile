TARGET = iphone:clang:latest:15.0
include $(THEOS)/makefiles/common.mk
TOOL_NAME = mybloxx-one-pacd
mybloxx-one-pacd_FILES = main.m
mybloxx-one-pacd_FRAMEWORKS = Foundation
mybloxx-one-pacd_CFLAGS = -fobjc-arc -Wall -Wextra
mybloxx-one-pacd_CODESIGN_FLAGS = -S$(THEOS_PROJECT_DIR)/PACServer/entitlements.plist
mybloxx-one-pacd_INSTALL_PATH = /usr/libexec
include $(THEOS_MAKE_PATH)/tool.mk
