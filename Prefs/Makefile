include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = xrsylphPrefs
xrsylphPrefs_FILES = $(wildcard *.m) ../Shared/XRSPrefs.m ../Shared/XRSGeometry.m ../Shared/XRSBootGuard.m ../Shared/XRSReport.m ../Shared/XRSPush.m
xrsylphPrefs_FRAMEWORKS = UIKit
xrsylphPrefs_PRIVATE_FRAMEWORKS = Preferences
xrsylphPrefs_INSTALL_PATH = /Library/PreferenceBundles
xrsylphPrefs_CFLAGS = -fobjc-arc -I../Shared

include $(THEOS_MAKE_PATH)/bundle.mk
