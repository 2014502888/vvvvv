TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = WallpaperLoader
WallpaperLoader_FILES = Tweak.xm
WallpaperLoader_FRAMEWORKS = UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
