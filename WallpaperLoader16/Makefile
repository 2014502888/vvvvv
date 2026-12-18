TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = WallpaperLoader16
WallpaperLoader16_FILES = Tweak.xm
WallpaperLoader16_FRAMEWORKS = UIKit
WallpaperLoader16_CFLAGS = -fno-autolink
WallpaperLoader16_CXXFLAGS = -fno-autolink
WallpaperLoader16_CCFLAGS = -fno-autolink
WallpaperLoader16_LDFLAGS = $(THEOS_PROJECT_DIR)/wl_lib/libsubstrate.tbd

include $(THEOS_MAKE_PATH)/tweak.mk