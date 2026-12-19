TARGET = iphone:clang:latest:16.0
ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = MBXPrivatePhotos
MBXPrivatePhotos_FILES = Tweak.x PrivateAlbum.m PrivateUI.m
MBXPrivatePhotos_FRAMEWORKS = Photos PhotosUI UIKit AVKit AVFoundation ImageIO LocalAuthentication
MBXPrivatePhotos_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tweak.mk
