TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MYBAppVault
MYBAppVault_FILES = Tweak.m VaultUI.m ../MYBPrivatePhotos/PrivateUI.m
MYBAppVault_FRAMEWORKS = UIKit LocalAuthentication
MYBAppVault_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tweak.mk
