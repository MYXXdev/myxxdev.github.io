THEOS_PACKAGE_SCHEME = rootless
ARCHS = arm64
TARGET = iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = Preferences
include $(THEOS)/makefiles/common.mk
SUBPROJECTS = Preferences Helper PACServer BlockedServer NetGuard CCPreview PrivateBrowser UnlockApp Companions/SuperSpeedAds Companions/MBXShieldBrowser Companions/MBXShieldRedirects Companions/MBXAppControl Companions/MBXConnectivity Companions/MBXDataPlus Companions/MBXDNSHook Companions/MBXPrivatePhotos Companions/MBXPrivateMessages Companions/MBXPrivateCalls Companions/MBXPrivateCallService Companions/MBXMessageFirewall Companions/MBXPrivateSpotlight Companions/MBXAppVault Companions/MBXBrowserCleanup Companions/MBXPrivacyCover Companions/InAppAds Companions/MBXSupervisionSign Companions/MBXProfileAlert Companions/MBXReserve
include $(THEOS_MAKE_PATH)/aggregate.mk

# The Reserve power helper must start as root (iOS refuses the power-management connection to a process running as mobile).
after-stage::
	chmod 4755 "$(THEOS_STAGING_DIR)/usr/libexec/myxxreserved"
