# ---- 构建环境（roothide, iOS 17）----
# 环境变量里的 ~/theos 没有 roothide 支持，这里强制指向 ~/theos-roothide
export THEOS := $(HOME)/theos-roothide
export THEOS_PACKAGE_SCHEME = roothide
export TARGET := iphone:clang:16.5:16.0
export ARCHS = arm64 arm64e
# 装机用的手机地址写在 local.mk（不进仓库），例如：THEOS_DEVICE_IP = iphone.local
-include local.mk
INSTALL_TARGET_PROCESSES = SpringBoard Preferences

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = xrsylph
xrsylph_FILES = $(filter-out Tweak/XRSProbe%.m,$(wildcard Tweak/*.x Tweak/*.m)) $(filter-out Shared/XRSReport.m,$(wildcard Shared/*.m))
xrsylph_CFLAGS = -fobjc-arc -IShared -ITweak
xrsylph_FRAMEWORKS = UIKit QuartzCore UserNotifications
ifneq ($(FINALPACKAGE),1)
xrsylph_CFLAGS += -DXRS_DEBUG=1
endif
# 调研探针（只在作者本地，不进仓库）：gmake package install XRS_PROBE=1
ifeq ($(XRS_PROBE),1)
xrsylph_FILES += $(wildcard Tweak/XRSProbe*.m)
xrsylph_CFLAGS += -DXRS_PROBE=1
endif

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += Prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
