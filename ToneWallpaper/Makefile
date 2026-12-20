TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ToneWallpaper
ToneWallpaper_FILES = Tweak.xm
ToneWallpaper_FRAMEWORKS = UIKit
ToneWallpaper_CFLAGS = -fno-autolink
ToneWallpaper_CXXFLAGS = -fno-autolink
ToneWallpaper_CCFLAGS = -fno-autolink
ToneWallpaper_LDFLAGS = $(THEOS_PROJECT_DIR)/wl_lib/libsubstrate.tbd

include $(THEOS_MAKE_PATH)/tweak.mk
