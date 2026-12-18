// WallpaperLoader - iOS 15 rootless 适配版
// 基于 Skittyblock/WallpaperLoader（GPL-3.0），适配 RootHide rootless / iOS 15.0.2
#import <UIKit/UIKit.h>
#import <dlfcn.h>
#import <dirent.h>
#import <string.h>
#import <mach-o/dyld.h>
#import <objc/runtime.h>
#import "Tweak.h"

static BOOL addLiveWallpapers = NO;
static NSMutableArray *stillList;
static NSMutableArray *liveList;

// 自定义 bundle 使用独立 ID 段（不能和系统壁纸的 identifier 冲突：
// iOS 15 预览页是按 identifier 回查 bundle 的，冲突会拿到系统壁纸）
static const long long WLCustomIdentBase = 9000000;

static long long WLCustomIdentifier(unsigned long long type, long long tag) {
	return WLCustomIdentBase + (long long)type * 10000 + tag;
}

static WKWallpaperBundle *WLCustomBundleForTag(long long tag, unsigned long long type) {
	NSArray *list = (type == 0) ? stillList : ((type == 1) ? liveList : nil);
	if (!list || tag < 1 || tag > (long long)list.count) return nil;
	WKWallpaperBundle *bundle = [[NSClassFromString(@"WKWallpaperBundle") alloc] init];
	bundle.wallpaperType = @(type);
	bundle.loadTag = @(tag);
	return [bundle autorelease];
}

static WKWallpaperBundle *WLCustomBundleForIdentifier(long long identifier) {
	if (identifier <= WLCustomIdentBase) return nil;
	long long off = identifier - WLCustomIdentBase;
	long long type = off / 10000;
	long long tag = off % 10000;
	if (type != 0 && type != 1) return nil;
	return WLCustomBundleForTag(tag, (unsigned long long)type);
}

static void WLAddCand(NSMutableArray *arr, const char *p) {
	if (!p || !*p) return;
	NSString *s = [NSString stringWithUTF8String:p];
	if (s.length && ![arr containsObject:s]) [arr addObject:s];
}

// 列出 base 下含 Wallpaper.plist 的子目录名
static NSArray *WLBundleDirs(NSString *base) {
	if (!base.length) return @[];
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
	NSString *translated = WLJbrootTranslate(@"/Library/WallpaperLoader");
	if (translated) WLAddCand(candidates, [translated fileSystemRepresentation]);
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

	for (NSString *c in candidates) {
		if (WLBundleDirs(c).count > 0) {
			base = [c copy]; // non-ARC: 静态缓存必须持有，否则 autorelease pool 释放后是野指针
			return base;
		}
	}
	base = [translated copy] ?: @"/Library/WallpaperLoader";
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
	NSArray *list = (type == Still) ? stillList : liveList;
	if (idx < 0 || idx >= (NSInteger)list.count) return nil;
	NSDictionary *data = list[idx];
	NSString *name = data[@"name"];
	if (!name.length) return nil;
	NSString *base = WLBaseDir();
	NSString *path = [NSString stringWithFormat:@"%@/%@", base, name];
	NSString *thumbPath = path;
	NSString *image = data[@"defaultImage"];
	if (style == Dark) {
		image = data[@"darkImage"] ?: image;
	}
	if (!image.length) return nil;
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
				if (currentImage.size.height > 0) {
					path = [NSString stringWithFormat:@"/tmp/WallpaperLoader/%@", name];
					CGSize newSize = CGSizeMake(currentImage.size.width * (size / currentImage.size.height), size);
					UIGraphicsBeginImageContext(newSize);
					[currentImage drawInRect:CGRectMake(0, 0, newSize.width, newSize.height)];
					UIImage *newImage = UIGraphicsGetImageFromCurrentImageContext();
					UIGraphicsEndImageContext();
					if (newImage) {
						[[NSFileManager defaultManager] createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
						[UIImagePNGRepresentation(newImage) writeToFile:[NSString stringWithFormat:@"%@/%@", path, newFile] atomically:YES];
						image = newFile;
					}
				}
			}
		}
	}
	NSURL *thumbnailURL = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@", thumbPath, data[@"thumbnailImage"]]];
	NSURL *fullsizeURL = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@", path, image]];
	long long wallpaperID = WLCustomIdentifier((unsigned long long)type, idx + 1);
	Class stillClass = NSClassFromString(@"WKStillWallpaper");
	if (type == Still && stillClass) {
		id wallpaper;
		if ([stillClass instancesRespondToSelector:@selector(initWithIdentifier:name:thumbnailImageURL:fullsizeImageURL:renderedImageURL:)]) {
			wallpaper = [[stillClass alloc] initWithIdentifier:(unsigned long long)wallpaperID name:name thumbnailImageURL:thumbnailURL fullsizeImageURL:fullsizeURL renderedImageURL:nil];
		} else {
			wallpaper = [[stillClass alloc] initWithIdentifier:(unsigned long long)wallpaperID name:name thumbnailImageURL:thumbnailURL fullsizeImageURL:fullsizeURL];
		}
		return [wallpaper autorelease];
	} else if (type == Live) {
		Class liveClass = NSClassFromString(@"WKLiveWallpaper");
		if (!liveClass) return nil;
		// Live videos currently are not resized
		NSURL *videoURL = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@", thumbPath, (style == Dark) ? (data[@"darkVideo"] ?: data[@"defaultVideo"]) : data[@"defaultVideo"]]];
		id wallpaper = [[liveClass alloc] initWithIdentifier:(unsigned long long)wallpaperID name:name thumbnailImageURL:thumbnailURL fullsizeImageURL:fullsizeURL videoAssetURL:videoURL stillTimeInVideo:0];
		return [wallpaper autorelease];
	}
	return nil;
}

// Load custom bundles
%hook WKWallpaperBundleCollection
- (long long)numberOfItems {
	long long orig = %orig;
	if (self.wallpaperType == 0) {
		return orig + (long long)stillList.count;
	} else if (self.wallpaperType == 1) {
		return orig + (long long)liveList.count;
	}
	return orig;
}
- (id)wallpaperBundleAtIndex:(unsigned long long)index {
	unsigned long long type = self.wallpaperType;
	NSArray *list = (type == 0) ? stillList : ((type == 1) ? liveList : nil);
	if (list.count > 0) {
		long long origCount = [self numberOfItems] - (long long)list.count;
		long long tag = (long long)index - origCount + 1;
		if (tag >= 1 && tag <= (long long)list.count) {
			return WLCustomBundleForTag(tag, type);
		}
	}
	return %orig;
}
- (id)wallpaperBundleWithIdentifier:(long long)identifier {
	WKWallpaperBundle *bundle = WLCustomBundleForIdentifier(identifier);
	return bundle ?: %orig;
}
%end

// Make sure bundles return the correct values
%hook WKWallpaperBundle
%property (nonatomic, retain) NSNumber *wallpaperType;
%property (nonatomic, retain) NSNumber *loadTag;
- (NSString *)name {
	NSInteger tag = [self.loadTag integerValue];
	NSArray *list = ([self.wallpaperType isEqual:@0]) ? stillList : (([self.wallpaperType isEqual:@1]) ? liveList : nil);
	if (tag > 0 && tag <= (NSInteger)list.count) {
		return list[tag - 1][@"name"];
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
	NSInteger tag = [self.loadTag integerValue];
	NSArray *list = ([self.wallpaperType isEqual:@0]) ? stillList : (([self.wallpaperType isEqual:@1]) ? liveList : nil);
	if (tag > 0 && tag <= (NSInteger)list.count) {
		return [list[tag - 1][@"appearanceAware"] boolValue];
	}
	return %orig;
}
- (NSURL *)thumbnailImageURL {
	NSInteger tag = [self.loadTag integerValue];
	NSArray *list = ([self.wallpaperType isEqual:@0]) ? stillList : (([self.wallpaperType isEqual:@1]) ? liveList : nil);
	if (tag > 0 && tag <= (NSInteger)list.count) {
		NSDictionary *data = list[tag - 1];
		return [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@/%@", WLBaseDir(), data[@"name"], data[@"thumbnailImage"]]];
	}
	return %orig;
}
- (NSMutableDictionary *)_defaultAppearanceWallpapers {
	NSInteger idx = [self.loadTag integerValue] - 1;
	if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@0]) {
		id wp = wallpaperForTypeStyleAndIndex(Still, Default, idx);
		if (wp) return [@{@"WKWallpaperLocationCoverSheet": wp} mutableCopy];
	} else if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@1]) {
		id wp = wallpaperForTypeStyleAndIndex(Live, Default, idx);
		if (wp) return [@{@"WKWallpaperLocationCoverSheet": wp} mutableCopy];
	}
	return %orig;
}
- (NSMutableDictionary *)_darkAppearanceWallpapers {
	NSInteger idx = [self.loadTag integerValue] - 1;
	if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@0]) {
		id wp = wallpaperForTypeStyleAndIndex(Still, Dark, idx);
		if (wp) return [@{@"WKWallpaperLocationCoverSheet": wp} mutableCopy];
	} else if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@1]) {
		id wp = wallpaperForTypeStyleAndIndex(Live, Dark, idx);
		if (wp) return [@{@"WKWallpaperLocationCoverSheet": wp} mutableCopy];
	}
	return %orig;
}
- (id)fileBasedWallpaperForLocation:(id)location andAppearance:(id)appearance {
	NSInteger idx = [self.loadTag integerValue] - 1;
	BOOL dark = [appearance isEqualToString:@"dark"];
	if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@0]) {
		return wallpaperForTypeStyleAndIndex(Still, dark ? Dark : Default, idx);
	} else if ([self.loadTag intValue] > 0 && [self.wallpaperType isEqual:@1]) {
		return wallpaperForTypeStyleAndIndex(Live, dark ? Dark : Default, idx);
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
		return [collection autorelease];
	}
	return %orig;
}
- (id)wallpaperBundleWithIdentifier:(long long)identifier {
	WKWallpaperBundle *bundle = WLCustomBundleForIdentifier(identifier);
	return bundle ?: %orig;
}
%end

// Fixes stupid crashes
%hook WKStillWallpaper
%new
- (id)thumbnailImage {
	return [[[UIImage alloc] init] autorelease];
}
%new
- (id)wallpaperValue {
	return nil;
}
%end
%hook WKLiveWallpaper
%new
- (id)thumbnailImage {
	return [[[UIImage alloc] init] autorelease];
}
%new
- (id)wallpaperValue {
	return nil;
}
%end

%ctor {
	@autoreleasepool {
		stillList = [[NSMutableArray alloc] init];
		liveList = [[NSMutableArray alloc] init];
		NSString *base = WLBaseDir();
		NSArray *items = WLBundleDirs(base);
		for (NSString *item in items) {
			NSDictionary *raw = [NSDictionary dictionaryWithContentsOfFile:[NSString stringWithFormat:@"%@/%@/Wallpaper.plist", base, item]];
			if (!raw) continue;
			NSMutableDictionary *plist = [raw mutableCopy];
			if (!plist) continue;
			if (!plist[@"defaultImage"] || (plist[@"appearanceAware"] && !plist[@"darkImage"])) {
				[plist release];
				continue;
			}
			plist[@"name"] = item;
			if (!plist[@"thumbnailImage"]) plist[@"thumbnailImage"] = plist[@"defaultImage"];
			if ([plist[@"wallpaperType"] isEqual:@0]) {
				[stillList addObject:plist];
			} else if ([plist[@"wallpaperType"] isEqual:@1]) {
				[liveList addObject:plist];
			}
			[plist release];
		}
	}
}