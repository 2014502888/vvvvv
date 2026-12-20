TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ToneWallpaper16
ToneWallpaper16_FILES = Tweak.xm
ToneWallpaper16_FRAMEWORKS = UIKit
ToneWallpaper16_CFLAGS = -fno-autolink
ToneWallpaper16_CXXFLAGS = -fno-autolink
ToneWallpaper16_CCFLAGS = -fno-autolink
ToneWallpaper16_LDFLAGS = $(THEOS_PROJECT_DIR)/wl_lib/libsubstrate.tbd

include $(THEOS_MAKE_PATH)/tweak.mk