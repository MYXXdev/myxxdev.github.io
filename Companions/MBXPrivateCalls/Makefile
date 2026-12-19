TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXPrivateCalls
MBXPrivateCalls_FILES = Tweak.m PCStore.m PCPhone.m PCCall.m ../MBXPrivatePhotos/PrivateUI.m
MBXPrivateCalls_FRAMEWORKS = UIKit LocalAuthentication Contacts ContactsUI
MBXPrivateCalls_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tweak.mk
