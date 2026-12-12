TARGET = iphone:clang:latest:15.0
include $(THEOS)/makefiles/common.mk
TOOL_NAME = mybloxx-one-netguard
mybloxx-one-netguard_FILES = main.m MYBMonitor.m MYBLan.m MYBDNS.m
mybloxx-one-netguard_FRAMEWORKS = Foundation
mybloxx-one-netguard_CFLAGS = -fobjc-arc -Wall -Wextra
mybloxx-one-netguard_CODESIGN_FLAGS = -S$(THEOS_PROJECT_DIR)/NetGuard/entitlements.plist
mybloxx-one-netguard_INSTALL_PATH = /usr/libexec
include $(THEOS_MAKE_PATH)/tool.mk
