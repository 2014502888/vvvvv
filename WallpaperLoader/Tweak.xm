// WallpaperLoader - iOS 15 rootless 适配版
// 基于 Skittyblock/WallpaperLoader（GPL-3.0），适配 RootHide rootless / iOS 15.0.2
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <dirent.h>
#import <string.h>
#import <mach-o/dyld.h>
#import <objc/runtime.h>
#import <stdio.h>
#import "Tweak.h"

static BOOL addLiveWallpapers = NO;
static NSMutableArray *stillList;
static NSMutableArray *liveList;

static void WLAppendLog(NSString *text) {
	const char *p = [text fileSystemRepresentation];
	if (!p) return;
	FILE *f = fopen("/var/mobile/Library/Preferences/WL_calls.txt", "a");
	if (!f) return;
	fputs(p, f);
	fputc('\n', f);
	fclose(f);
}

static void WLWriteDebug(NSString *text) {
	NSLog(@"[WallpaperLoader] %@", text);
	[text writeToFile:@"/tmp/WL_debug.txt" atomically:YES encoding:NSUTF8StringEncoding error:nil];
	[text writeToFile:@"/var/mobile/Library/Preferences/WL_debug.txt" atomically:YES encoding:NSUTF8StringEncoding error:nil];
	NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:@"WL_debug.txt"];
	[text writeToFile:tmp atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static void WLAddCand(NSMutableArray *arr, const char *p) {
	if (!p || !*p) return;
	NSString *s = [NSString stringWithUTF8String:p];
	if (s.length && ![arr containsObject:s]) [arr addObject:s];
}

// 列出 base 下含 Wallpaper.plist 的子目录名（POSIX 枚举优先，NSFileManager / 固定名兜底）
static NSArray *WLBundleDirs(NSString *base) {
	NSMutableArray *res = [NSMutableArray array];
	NSMutableSet *seen = [NSMutableSet set];
	NSFileManager *fm = [NSFileManager defaultManager];
	DIR *d = opendir([base fileSystemRepresentation]);
	if (d) {
		struct dirent *e;
		while ((e = readdir(d))) {
			const char *n = e->d_name;
			if (!n || n[0] == '.') continue;
			NSString *name = [NSString stringWithUTF8String:n];
			if (!name || [seen containsObject:name]) continue;
			NSString *pl = [NSString stringWithFormat:@"%@/%@/Wallpaper.plist", base, name];
			if ([fm fileExistsAtPath:pl]) { [seen addObject:name]; [res addObject:name]; }
		}
		closedir(d);
	}
	if (res.count == 0) {
		NSArray *sub = [fm subpathsOfDirectoryAtPath:base error:NULL];
		for (NSString *s in sub) {
			if ([seen containsObject:s]) continue;
			NSString *pl = [NSString stringWithFormat:@"%@/%@/Wallpaper.plist", base, s];
			if ([fm fileExistsAtPath:pl]) { [seen addObject:s]; [res addObject:s]; }
		}
	}
	if (res.count == 0) {
		for (int i = 1; i <= 20; i++) {
			NSString *name = [NSString stringWithFormat:@"壁纸%d", i];
			if ([seen containsObject:name]) continue;
			NSString *pl = [NSString stringWithFormat:@"%@/%@/Wallpaper.plist", base, name];
			if ([fm fileExistsAtPath:pl]) { [seen addObject:name]; [res addObject:name]; }
		}
	}
	return [res sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

// 解析资源基目录（RootHide rootless）：
// 1) libroothide / libroot 提供的 jbroot(const char *)（RootHide 隐根随机路径转换）
// 2) 从自身 dylib 的加载路径反推 jbroot 根目录
// 3) 扫描 /var/containers/Bundle/Application/.jbroot-* 目录
// 4) 常规 rootless 路径 /var/jb/Library/WallpaperLoader、/Library/WallpaperLoader
static NSString *WLJbrootTranslate(NSString *path) {
	static const char *(*jbroot_fn)(const char *) = NULL;
	static BOOL tried = NO;
	if (!tried) {
		tried = YES;
		void *sym = dlsym(RTLD_DEFAULT, "jbroot");
		if (sym) jbroot_fn = (const char *(*)(const char *))sym;
		if (!jbroot_fn) {
			uint32_t n = _dyld_image_count();
			for (uint32_t i = 0; i < n; i++) {
				const char *img = _dyld_get_image_name(i);
				if (!img) continue;
				if (!strstr(img, "libroothide") && !strstr(img, "libroot.dylib")) continue;
				void *h = dlopen(img, RTLD_NOW);
				if (!h) continue;
				sym = dlsym(h, "jbroot");
				if (sym) { jbroot_fn = (const char *(*)(const char *))sym; break; }
			}
		}
		if (!jbroot_fn) {
			NSArray *libs = @[@"/usr/lib/libroothide.dylib", @"libroothide.dylib",
				@"/var/jb/usr/lib/libroothide.dylib", @"/usr/lib/libroot.dylib"];
			for (NSString *lp in libs) {
				void *h = dlopen([lp fileSystemRepresentation], RTLD_NOW);
				if (!h) continue;
				sym = dlsym(h, "jbroot");
				if (sym) { jbroot_fn = (const char *(*)(const char *))sym; break; }
			}
		}
	}
	if (!jbroot_fn) return nil;
	const char *r = jbroot_fn([path fileSystemRepresentation]);
	if (!r || !*r) return nil;
	return [NSString stringWithUTF8String:r];
}

static NSString *WLBaseDir(void) {
	static NSString *base = nil;
	if (base) return base;
	NSMutableArray *candidates = [NSMutableArray array];

	// 1) RootHide / rootless 的 jbroot 路径转换
	WLAddCand(candidates, [WLJbrootTranslate(@"/Library/WallpaperLoader") fileSystemRepresentation]);
	// 2) 从自身 dylib 的加载路径反推 jbroot 根
	Dl_info info;
	if (dladdr((void *)WLBaseDir, &info) && info.dli_fname) {
		NSString *selfPath = [NSString stringWithUTF8String:info.dli_fname];
		NSArray *seps = @[@"/usr/lib/TweakInject/", @"/Library/MobileSubstrate/DynamicLibraries/"];
		for (NSString *sep in seps) {
			NSRange r = [selfPath rangeOfString:sep];
			if (r.location != NSNotFound) {
				NSString *root = [selfPath substringToIndex:r.location];
				NSString *cand = [root stringByAppendingString:@"/Library/WallpaperLoader"];
				WLAddCand(candidates, [cand fileSystemRepresentation]);
			}
		}
	}
	// 3) 扫描 .jbroot-* 目录
	NSFileManager *fm = [NSFileManager defaultManager];
	for (NSString *appDir in @[@"/var/containers/Bundle/Application", @"/private/var/containers/Bundle/Application"]) {
		NSArray *ents = [fm contentsOfDirectoryAtPath:appDir error:nil];
		if (ents.count == 0) {
			DIR *d = opendir([appDir fileSystemRepresentation]);
			if (d) {
				NSMutableArray *m = [NSMutableArray array];
				struct dirent *e;
				while ((e = readdir(d))) {
					if (strncmp(e->d_name, ".jbroot-", 8) == 0)
						[m addObject:[NSString stringWithUTF8String:e->d_name]];
				}
				closedir(d);
				ents = m;
			}
		}
		for (NSString *e in ents) {
			if (![e hasPrefix:@".jbroot-"]) continue;
			NSString *cand = [NSString stringWithFormat:@"%@/%@/Library/WallpaperLoader", appDir, e];
			WLAddCand(candidates, [cand fileSystemRepresentation]);
		}
	}
	// 4) 常规 rootless 路径
	WLAddCand(candidates, "/var/jb/Library/WallpaperLoader");
	WLAddCand(candidates, "/Library/WallpaperLoader");

	NSMutableString *log = [NSMutableString stringWithString:@"candidates:"];
	for (NSString *c in candidates) {
		NSArray *dirs = WLBundleDirs(c);
		[log appendFormat:@"\n  %@ -> %lu", c, (unsigned long)dirs.count];
		if (dirs.count > 0) {
			WLWriteDebug([log stringByAppendingFormat:@"\nPICK=%@", c]);
			base = [c copy]; // non-ARC: 静态缓存必须持有，否则 autorelease pool 释放后是野指针
			return base;
		}
	}
	WLWriteDebug([log stringByAppendingString:@"\nPICK=(none fallback)"]);
	base = [WLJbrootTranslate(@"/Library/WallpaperLoader") copy] ?: @"/Library/WallpaperLoader";
	return base;
}

// Determine logical size class based on screen size
static CGSize logicalSizeForScreenSize(CGSize screenSize) {
	NSInteger logicalHeight = 0;
	NSInteger logicalWidth = 0;
	NSInteger screenHeight = screenSize.height / 2;
	if (screenHeight <= 568) {
		logicalHeight = 568; logicalWidth = 320; // 1392x1392 SE
	} else if (screenHeight <= 667) {
		logicalHeight = 667; logicalWidth = 375; // 1634x1634 8
	} else if (screenHeight <= 896) {
		logicalHeight = 896; logicalWidth = 414; // 2290x2290 XR / 11
	} else if (screenHeight <= 960) {
		logicalHeight = 736; logicalWidth = 414; // 2706x2706 8+
	} else if (screenHeight <= 1218) {
		logicalHeight = 812; logicalWidth = 375; // 2934x2934 X / 11 Pro
	} else if (screenHeight <= 1344) {
		logicalHeight = 812; logicalWidth = 375; // 2934x2934 Xs Max / 11 Pro Max
	}
	return CGSizeMake(logicalWidth, logicalHeight);
}

// Wallpaper image size for the device screen size
static CGFloat wallpaperSizeForScreenSize(CGSize screenSize) {
	NSInteger screenHeight = screenSize.height / 2;
	if (screenHeight <= 568) {
		return 1392; // SE
	} else if (screenHeight <= 667) {
		return 1634; // 8
	} else if (screenHeight <= 896) {
		return 2290; // XR / 11
	} else if (screenHeight <= 960) {
		return 2706; // 8+
	} else if (screenHeight <= 1218) {
		return 2934; // X / 11 Pro
	} else if (screenHeight <= 1344) {
		return 2934; // Xs Max / 11 Pro Max
	}
	return 0; // Use original image
}

// Returns a WKStillWallpaper/WKLiveWallpaper
static id wallpaperForTypeStyleAndIndex(enum WKWallpaperType type, enum WKWallpaperStyle style, NSInteger idx) {
	NSDictionary *data = (type == Still) ? stillList[idx] : liveList[idx];
	NSString *name = data[@"name"];
	NSString *base = WLBaseDir();
	NSString *path = [NSString stringWithFormat:@"%@/%@", base, name];
	NSString *thumbPath = [NSString stringWithFormat:@"%@/%@", base, name];
	NSString *image = data[@"defaultImage"];
	if (style == Dark) {
		image = data[@"darkImage"];
	}
	CGSize logicalSize = logicalSizeForScreenSize([UIScreen mainScreen].nativeBounds.size);
	NSString *newFile = [NSString stringWithFormat:@"%@-%iw-%ih.%@", [image stringByDeletingPathExtension], (int)logicalSize.width, (int)logicalSize.height, image.pathExtension];
	// If bundle includes correctly sized image, use it.
	if ([[NSFileManager defaultManager] fileExistsAtPath:[NSString stringWithFormat:@"%@/%@", path, newFile]]) {
		image = newFile;
	} else if (![data[@"autoResize"] isEqual:@(NO)]) { // If it doesn't, attempt to create one at a temporary path
		if ([[NSFileManager defaultManager] fileExistsAtPath:[NSString stringWithFormat:@"/tmp/WallpaperLoader/%@/%@", name, newFile]]) {
			path = [NSString stringWithFormat:@"/tmp/WallpaperLoader/%@", name];
			image = newFile;
		} else {
			CGFloat size = wallpaperSizeForScreenSize([UIScreen mainScreen].nativeBounds.size);
			if (size) {
				UIImage *currentImage = [UIImage imageWithContentsOfFile:[NSString stringWithFormat:@"%@/%@", path, image]];
				path = [NSString stringWithFormat:@"/tmp/WallpaperLoader/%@", name];
				CGSize newSize = CGSizeMake(currentImage.size.width * (size / currentImage.size.height), size);
				UIGraphicsBeginImageContext(newSize);
				[currentImage drawInRect:CGRectMake(0, 0, newSize.width, newSize.height)];
				UIImage *newImage = UIGraphicsGetImageFromCurrentImageContext();
				UIGraphicsEndImageContext();
				[[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
				[UIImagePNGRepresentation(newImage) writeToFile:[NSString stringWithFormat:@"%@/%@", path, newFile] atomically:YES];
				image = newFile;
			}
		}
	}
	NSURL *thumbnailURL = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@", thumbPath, data[@"thumbnailImage"]]];
	NSURL *fullsizeURL = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@", path, image]];
	if (type == Still) {
		if ([[NSClassFromString(@"WKStillWallpaper") alloc] respondsToSelector:@selector(initWithIdentifier:name:thumbnailImageURL:fullsizeImageURL:renderedImageURL:)]) {
			id _sw = [[NSClassFromString(@"WKStillWallpaper") alloc] initWithIdentifier:1234 name:name thumbnailImageURL:thumbnailURL fullsizeImageURL:fullsizeURL renderedImageURL:nil];
			WLAppendLog([NSString stringWithFormat:@"makeStill name=%@ thumb=%@ full=%@ -> %@", name, thumbnailURL, fullsizeURL, _sw]);
			return _sw;
		}
		return [[NSClassFromString(@"WKStillWallpaper") alloc] initWithIdentifier:1234 name:name thumbnailImageURL:thumbnailURL fullsizeImageURL:fullsizeURL];
	} else if (type == Live) {
		// Live videos currently are not resized
		NSURL *videoURL = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@", thumbPath, (style == Dark) ? data[@"darkVideo"] : data[@"defaultVideo"]]];
		return [[NSClassFromString(@"WKLiveWallpaper") alloc] initWithIdentifier:1234 name:name thumbnailImageURL:thumbnailURL fullsizeImageURL:fullsizeURL videoAssetURL:videoURL stillTimeInVideo:0];
	}
	return nil;
}

// 自定义 bundle 使用独立 ID 段（不能和系统壁纸的 identifier 冲突：
// iOS 15 预览页是按 identifier 回查 bundle 的，冲突会拿到系统壁纸）
static const long long WLCustomIdentBase = 9000000;
static WKWallpaperBundle *WLCustomBundleForTag(long long tag, unsigned long long type) {
	NSArray *list = (type == 0) ? stillList : liveList;
	if (tag < 1 || tag > (long long)list.count) return nil;
	WKWallpaperBundle *bundle = [[NSClassFromString(@"WKWallpaperBundle") alloc] init];
	bundle.wallpaperType = @(type);
	bundle.loadTag = @(tag);
	return bundle;
}
static long long WLCustomIdentifier(unsigned long long type, long long tag) {
	return WLCustomIdentBase + (long long)type * 10000 + tag;
}
static WKWallpaperBundle *WLCustomBundleForIdentifier(long long identifier) {
	if (identifier <= WLCustomIdentBase) return nil;
	long long off = identifier - WLCustomIdentBase;
	long long type = off / 10000;
	long long tag = off % 10000;
	return WLCustomBundleForTag(tag, (unsigned long long)type);
}

// Load custom bundles
%hook WKWallpaperBundleCollection
- (long long)numberOfItems {
	long long _o = %orig;
	long long _r = _o;
	if (self.wallpaperType == 0) {
		_r = _o + [stillList count];
	} else if (self.wallpaperType == 1) {
		_r = _o + [liveList count];
	}
	WLAppendLog([NSString stringWithFormat:@"collection numberOfItems self=%p type=%llu orig=%lld ret=%lld", self, self.wallpaperType, _o, _r]);
	return _r;
}
- (NSMutableArray *)_wallpaperBundles {
	return %orig;
}
- (id)wallpaperBundleAtIndex:(unsigned long long)index {
	if (self.wallpaperType == 0) {
		for (int i = 1; i <= [stillList count]; i++) {
			if (index == [self numberOfItems] - [stillList count] + i - 1) {
				WLAppendLog([NSString stringWithFormat:@"collection bundleAtIndex idx=%llu -> CUSTOM tag=%d type=0", index, i]);
				return WLCustomBundleForTag(i, self.wallpaperType);
			}
		}
	} else if (self.wallpaperType == 1) {
		for (int i = 1; i <= [liveList count]; i++) {
			if (index == [self numberOfItems] - [liveList count] + i - 1) {
				WLAppendLog([NSString stringWithFormat:@"collection bundleAtIndex idx=%llu -> CUSTOM tag=%d type=1", index, i]);
				return WLCustomBundleForTag(i, self.wallpaperType);
			}
		}
	}
	WLAppendLog([NSString stringWithFormat:@"collection bundleAtIndex idx=%llu -> %orig type=%llu", index, self.wallpaperType]);
	return %orig;
}
- (id)wallpaperBundleWithIdentifier:(long long)identifier {
	WKWallpaperBundle *b = WLCustomBundleForIdentifier(identifier);
	WLAppendLog([NSString stringWithFormat:@"collection bundleWithIdentifier=%lld -> %@", identifier, b ? @"CUSTOM" : @"%orig"]);
	return b ?: %orig;
}
%end

// Make sure bundles return the correct values
%hook WKWallpaperBundle
%property (nonatomic, retain) NSNumber *wallpaperType;
%property (nonatomic, retain) NSNumber *loadTag;
- (NSString *)name {
	NSInteger idx = [self.loadTag intValue] - 1;
	if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@0]) {
		return stillList[idx][@"name"];
	} else if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@1]) {
		return liveList[idx][@"name"];
	}
	return %orig;
}
- (NSString *)family {
	if ([self.loadTag intValue] > 0) {
		return @"WallpaperLoader";
	}
	return %orig;
}
- (unsigned long long)version {
	if ([self.loadTag intValue] > 0) {
		return 1;
	}
	return %orig;
}
- (long long)identifier {
	if ([self.loadTag intValue] > 0) {
		return WLCustomIdentifier([self.wallpaperType unsignedLongLongValue], [self.loadTag longLongValue]);
	}
	return %orig;
}
- (NSString *)identifierString {
	if ([self.loadTag intValue] > 0) {
		return [NSString stringWithFormat:@"WallpaperLoader-%lld", WLCustomIdentifier([self.wallpaperType unsignedLongLongValue], [self.loadTag longLongValue])];
	}
	return %orig;
}
- (BOOL)hasDistinctWallpapersForLocations {
	if ([self.loadTag intValue] > 0) {
		return NO;
	}
	return %orig;
}
- (BOOL)isDynamicWallpaperBundle {
	if ([self.loadTag intValue] > 0) {
		return NO;
	}
	return %orig;
}
- (BOOL)isAppearanceAware {
	NSInteger idx = [self.loadTag intValue] - 1;
	if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@0]) {
		return stillList[idx][@"appearanceAware"];
	} else if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@1]) {
		return liveList[idx][@"appearanceAware"];
	}
	return %orig;
}
- (NSURL *)thumbnailImageURL {
	NSInteger idx = [self.loadTag intValue] - 1;
	if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@0]) {
		return [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@/%@", WLBaseDir(), stillList[idx][@"name"], stillList[idx][@"thumbnailImage"]]];
	} else if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@1]) {
		return [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@/%@", WLBaseDir(), liveList[idx][@"name"], liveList[idx][@"thumbnailImage"]]];
	}
	return %orig;
}
- (NSMutableDictionary *)_defaultAppearanceWallpapers {
	NSInteger idx = [self.loadTag intValue] - 1;
	if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@0]) {
		WLAppendLog([NSString stringWithFormat:@"bundle _defaultAppearanceWallpapers self=%p tag=%ld", self, (long)[self.loadTag integerValue]]);
		return [@{@"WKWallpaperLocationCoverSheet": wallpaperForTypeStyleAndIndex(Still, Default, idx)} mutableCopy];
	} else if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@1]) {
		WLAppendLog([NSString stringWithFormat:@"bundle _defaultAppearanceWallpapers self=%p tag=%ld", self, (long)[self.loadTag integerValue]]);
		return [@{@"WKWallpaperLocationCoverSheet": wallpaperForTypeStyleAndIndex(Live, Default, idx)} mutableCopy];
	}
	return %orig;
}
- (NSMutableDictionary *)_darkAppearanceWallpapers {
	NSInteger idx = [self.loadTag intValue] - 1;
	if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@0]) {
		WLAppendLog([NSString stringWithFormat:@"bundle _darkAppearanceWallpapers self=%p tag=%ld", self, (long)[self.loadTag integerValue]]);
		return [@{@"WKWallpaperLocationCoverSheet": wallpaperForTypeStyleAndIndex(Still, Dark, idx)} mutableCopy];
	} else if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@1]) {
		WLAppendLog([NSString stringWithFormat:@"bundle _darkAppearanceWallpapers self=%p tag=%ld", self, (long)[self.loadTag integerValue]]);
		return [@{@"WKWallpaperLocationCoverSheet": wallpaperForTypeStyleAndIndex(Live, Dark, idx)} mutableCopy];
	}
	return %orig;
}
- (id)fileBasedWallpaperForLocation:(id)location andAppearance:(id)appearance {
	NSInteger idx = [self.loadTag intValue] - 1;
	if ([self.loadTag intValue] > 0) WLAppendLog([NSString stringWithFormat:@"bundle fileBased loc=%@ appearance=%@ self=%p tag=%ld type=%@", location, appearance, self, (long)[self.loadTag integerValue], self.wallpaperType]);
	if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@0]) {
		return wallpaperForTypeStyleAndIndex(Still, [appearance isEqualToString:@"dark"] ? Dark : Default, idx);
	} else if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@1]) {
		return wallpaperForTypeStyleAndIndex(Live, [appearance isEqualToString:@"dark"] ? Dark : Default, idx);
	}
	return %orig;
}
- (id)valueBasedWallpaperForLocation:(id)location {
	if ([self.loadTag intValue] > 0) {
		return [self valueBasedWallpaperForLocation:location andAppearance:@"default"];
	}
	return %orig;
}
- (id)fileBasedWallpaperForLocation:(id)location {
	if ([self.loadTag intValue] > 0) {
		return [self fileBasedWallpaperForLocation:location andAppearance:@"default"];
	}
	return %orig;
}
- (id)valueBasedWallpaperForLocation:(id)location andAppearance:(id)appearance {
	if ([self.loadTag intValue] > 0)
		return [self fileBasedWallpaperForLocation:location andAppearance:appearance];
	return %orig;
}
%end

// Add live wallpaper section to unsupported devices
%hook WKWallpaperBundleImporter
- (NSInteger)numberOfWallpaperBundleCollections {
	if (%orig != 3 && [liveList count] > 0) {
		addLiveWallpapers = YES;
		return 3;
	}
	return %orig;
}
- (NSInteger)wallpaperTypeAtIndex:(NSInteger)index {
	if (index == 2 && addLiveWallpapers) {
		return 1; // live
	}
	return %orig;
}
- (WKWallpaperBundleCollection *)wallpaperBundleCollectionForWallpaperType:(NSUInteger)type {
	if (type == 1 && addLiveWallpapers) {
		WKWallpaperBundleCollection *collection = [[%c(WKWallpaperBundleCollection) alloc] initWithWallpaperType:1 previewBundle:nil];
		[collection setPreviewBundle:[collection wallpaperBundleAtIndex:0]];
		return collection;
	}
	return %orig;
}
- (id)wallpaperBundleWithIdentifier:(long long)identifier {
	WKWallpaperBundle *b = WLCustomBundleForIdentifier(identifier);
	return b ?: %orig;
}
%end

// Fixes stupid crashes
%hook WKStillWallpaper
- (id)initWithIdentifier:(unsigned long long)arg1 name:(id)arg2 thumbnailImageURL:(id)arg3 fullsizeImageURL:(id)arg4 renderedImageURL:(id)arg5 {
	id r = %orig;
	WLAppendLog([NSString stringWithFormat:@"WKStillWallpaper init id=%llu name=%@ thumb=%@ full=%@ rendered=%@ -> %@", arg1, arg2, arg3, arg4, arg5, r]);
	return r;
}
%new
- (id)thumbnailImage {
	return [[UIImage alloc] init];
}
%new
- (id)wallpaperValue {
	return nil;
}
%end
%hook WKLiveWallpaper
%new
- (id)thumbnailImage {
	return [[UIImage alloc] init];
}
%new
- (id)wallpaperValue {
	return nil;
}
%end

%ctor {
	@autoreleasepool {
		FILE *cf = fopen("/var/mobile/Library/Preferences/WL_calls.txt", "w");
		if (cf) { fputs("=== ctor ===\n", cf); fclose(cf); }
		stillList = [[NSMutableArray alloc] init];
		liveList = [[NSMutableArray alloc] init];
		NSString *base = WLBaseDir();
		NSArray *items = WLBundleDirs(base);
		NSMutableArray *ok = [NSMutableArray array];
		for (NSString *item in items) {
			NSMutableDictionary *plist = [[NSDictionary dictionaryWithContentsOfFile:[NSString stringWithFormat:@"%@/%@/Wallpaper.plist", base, item]] mutableCopy];
			if (plist) {
				if (!plist[@"defaultImage"] || (plist[@"appearanceAware"] && !plist[@"darkImage"])) {
					NSLog(@"[WallpaperLoader] Misconfigured bundle %@", plist[@"wallpaperType"]);
				} else {
					plist[@"name"] = item;
					if (!plist[@"thumbnailImage"]) plist[@"thumbnailImage"] = plist[@"defaultImage"];
					if ([plist[@"wallpaperType"] isEqual:@0]) {
						[stillList addObject:[plist copy]];
						[ok addObject:item];
					} else if ([plist[@"wallpaperType"] isEqual:@1]) {
						[liveList addObject:[plist copy]];
						[ok addObject:item];
					}
				}
			}
		}
		Dl_info selfInfo;
		NSString *selfPath = (dladdr((void *)WLBaseDir, &selfInfo) && selfInfo.dli_fname) ? [NSString stringWithUTF8String:selfInfo.dli_fname] : @"?";
		NSString *mark = [NSString stringWithFormat:@"loaded base=%@ still=%d live=%d bundles=[%@] self=%@ jbrootSym=%d", base, (int)stillList.count, (int)liveList.count, [ok componentsJoinedByString:@","], selfPath, dlsym(RTLD_DEFAULT, "jbroot") != NULL];
		WLWriteDebug(mark);
	}
}
