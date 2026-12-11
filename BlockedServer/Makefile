TARGET = iphone:clang:latest:15.0
include $(THEOS)/makefiles/common.mk
TOOL_NAME = mybloxx-one-blockd
mybloxx-one-blockd_FILES = main.m
mybloxx-one-blockd_FRAMEWORKS = Foundation Security JavaScriptCore
mybloxx-one-blockd_CFLAGS = -fobjc-arc -Wall -Wextra
mybloxx-one-blockd_CODESIGN_FLAGS = -S$(THEOS_PROJECT_DIR)/PACServer/entitlements.plist
mybloxx-one-blockd_INSTALL_PATH = /usr/libexec
include $(THEOS_MAKE_PATH)/tool.mk
