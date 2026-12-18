TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = WallpaperLoader
WallpaperLoader_FILES = Tweak.xm
WallpaperLoader_FRAMEWORKS = UIKit
WallpaperLoader_CFLAGS = -fno-autolink
WallpaperLoader_CXXFLAGS = -fno-autolink
WallpaperLoader_CCFLAGS = -fno-autolink
WallpaperLoader_LDFLAGS = $(THEOS_PROJECT_DIR)/wl_lib/libsubstrate.tbd

include $(THEOS_MAKE_PATH)/tweak.mk
