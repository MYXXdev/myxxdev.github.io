TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXAppVault
MBXAppVault_FILES = Tweak.m VaultUI.m ../MBXPrivatePhotos/PrivateUI.m
MBXAppVault_FRAMEWORKS = UIKit LocalAuthentication
MBXAppVault_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tweak.mk
