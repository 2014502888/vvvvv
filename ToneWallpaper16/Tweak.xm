#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <dirent.h>
#import <string.h>
#import <math.h>

// ToneWallpaper16（浅深壁纸 iOS 16.5 组件）- WallpaperKit 新版壁纸选择器（收藏）适配

@interface WKWallpaperBundle : NSObject
@end

@interface WKStillWallpaper : NSObject
- (id)initWithIdentifier:(long long)arg1 name:(id)arg2 type:(unsigned long long)arg3 thumbnailImageURL:(id)arg4 fullsizeImageURL:(id)arg5;
@end

@interface WKWallpaperRepresentingCollection : NSObject
- (id)initWithWallpaperCollectionIdentifier:(id)arg1 displayName:(id)arg2 previewWallpaperRepresenting:(id)arg3 wallpapersShareBaseAppearance:(BOOL)arg4 wallpaperRepresentingCollection:(id)arg5 downloadManager:(id)arg6;
- (long long)numberOfWallpapers;
- (id)wallpaperBundleAtIndex:(long long)arg1;
- (id)previewWallpaperRepresenting;
@end

@interface WKWallpaperRepresentingCollectionsManager : NSObject
+ (id)defaultManager;
+ (id)defaultLegacyManager;
- (long long)numberOfWallpaperCollections;
- (id)wallpaperCollectionAtIndex:(long long)arg1;
- (id)wallpaperCollectionWithIdentifier:(id)arg1;
- (BOOL)_loadLegacyContent;
- (id)_downloadManager;
@end

static char kWLTagKey;
static NSMutableArray *gItems = nil;
static NSMutableArray *gBundles = nil;
static NSMutableArray *gCollections = nil;
static NSMutableArray *gCollectionUUIDs = nil;
static NSMutableArray *gCollectionCids = nil;
static BOOL WLCollectionsBuilt = NO;

static NSString *WLJbrootTranslate(NSString *path) {
    static const char *(*jbroot_fn)(const char *) = NULL;
    static BOOL tried = NO;
    if (!tried) {
        tried = YES;
        void *sym = dlsym(RTLD_DEFAULT, "jbroot");
        if (sym) jbroot_fn = (const char *(*)(const char *))sym;
        if (!jbroot_fn) {
            NSArray *libs = @[@"/usr/lib/libroothide.dylib", @"libroothide.dylib", @"/usr/lib/libroot.dylib"];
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

static NSArray *WLBundleDirs(NSString *base) {
    if (!base.length) return @[];
    NSMutableArray *res = [NSMutableArray array];
    NSFileManager *fm = [NSFileManager defaultManager];
    DIR *d = opendir([base fileSystemRepresentation]);
    if (d) {
        struct dirent *e;
        while ((e = readdir(d))) {
            const char *n = e->d_name;
            if (!n || n[0] == '.') continue;
            NSString *name = [NSString stringWithUTF8String:n];
            if (!name) continue;
            NSString *pl = [NSString stringWithFormat:@"%@/%@/ToneWallpaper.plist", base, name];
            if ([fm fileExistsAtPath:pl]) [res addObject:name];
        }
        closedir(d);
    }
    return [res sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

static NSString *WLBaseDir(void) {
    NSMutableArray *cands = [NSMutableArray array];
    NSString *tr = WLJbrootTranslate(@"/Library/ToneWallpaper");
    if (tr) [cands addObject:tr];
    Dl_info info;
    if (dladdr((void *)WLBaseDir, &info) && info.dli_fname) {
        NSString *selfPath = [NSString stringWithUTF8String:info.dli_fname];
        for (NSString *sep in @[@"/usr/lib/TweakInject/", @"/Library/MobileSubstrate/DynamicLibraries/"]) {
            NSRange r = [selfPath rangeOfString:sep];
            if (r.location != NSNotFound) {
                NSString *root = [selfPath substringToIndex:r.location];
                [cands addObject:[root stringByAppendingString:@"/Library/ToneWallpaper"]];
            }
        }
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *appDir in @[@"/var/containers/Bundle/Application", @"/private/var/containers/Bundle/Application"]) {
        NSArray *ents = [fm contentsOfDirectoryAtPath:appDir error:nil];
        for (NSString *e in ents) {
            if (![e hasPrefix:@".jbroot-"]) continue;
            [cands addObject:[NSString stringWithFormat:@"%@/%@/Library/ToneWallpaper", appDir, e]];
        }
    }
    [cands addObject:@"/var/jb/Library/ToneWallpaper"];
    [cands addObject:@"/Library/ToneWallpaper"];
    for (NSString *c in cands) {
        if (WLBundleDirs(c).count > 0) return c;
    }
    return tr ?: @"/Library/ToneWallpaper";
}

static void WLSetupItems(void) {
    if (gItems) return;
    gItems = [[NSMutableArray alloc] init];
    gBundles = [[NSMutableArray alloc] init];
    NSString *base = WLBaseDir();
    NSArray *dirs = WLBundleDirs(base);
    for (NSString *name in dirs) {
        NSString *dir = [NSString stringWithFormat:@"%@/%@", base, name];
        NSDictionary *pl = [NSDictionary dictionaryWithContentsOfFile:[NSString stringWithFormat:@"%@/ToneWallpaper.plist", dir]];
        if (![pl isKindOfClass:[NSDictionary class]]) continue;
        if (![pl[@"wallpaperType"] isEqual:@0]) continue;
        NSString *def = pl[@"defaultImage"];
        if (!def.length) continue;
        NSString *thumb = pl[@"thumbnailImage"] ?: def;
        NSString *dark = pl[@"darkImage"] ?: def;
        NSDictionary *it = @{
            @"name": name,
            @"dir": [NSURL fileURLWithPath:dir],
            @"thumb": [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@", dir, thumb]],
            @"light": [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@", dir, def]],
            @"dark": [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@", dir, dark]],
            @"appearanceAware": @([pl[@"appearanceAware"] boolValue]),
            @"thumbPath": [NSString stringWithFormat:@"%@/%@", dir, thumb],
        };
        [gItems addObject:it];
    }
}

static NSInteger WLTagOf(id obj) {
    NSNumber *n = objc_getAssociatedObject(obj, &kWLTagKey);
    return n ? [n integerValue] : -1;
}

static WKWallpaperBundle *WLCreateBundle(NSInteger idx) {
    if (idx < 0 || idx >= (NSInteger)gItems.count) return nil;
    WKWallpaperBundle *b = [[NSClassFromString(@"WKWallpaperBundle") alloc] init];
    objc_setAssociatedObject(b, &kWLTagKey, @(idx), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return b;
}

static id WLStillForTag(NSInteger idx, BOOL dark) {
    if (idx < 0 || idx >= (NSInteger)gItems.count) return nil;
    NSDictionary *it = gItems[idx];
    NSURL *full = dark ? it[@"dark"] : it[@"light"];
    Class stillCls = NSClassFromString(@"WKStillWallpaper");
    if (!stillCls) return nil;
    return [[[stillCls alloc] initWithIdentifier:(long long)(9100001 + idx)
                                           name:it[@"name"]
                                           type:0
                              thumbnailImageURL:it[@"thumb"]
                              fullsizeImageURL:full] autorelease];
}

static BOOL WLShouldAddToManager(id mgr) {
    return (gItems.count > 0 && mgr != nil);
}

static NSArray *WLCollections(id mgr);

static BOOL WLIsCustomCollection(id c) {
    return c && [gCollections containsObject:c];
}

static void WLRegisterCollections(id mgr) {
    if (!mgr || !gCollections.count) return;
    id tbl = nil;
    @try { tbl = [mgr valueForKey:@"_wallpaperCollectionLookupTable"]; } @catch (NSException *e) { tbl = nil; }
    if (tbl && [tbl respondsToSelector:@selector(setObject:forKey:)]) {
        for (NSUInteger i = 0; i < gCollections.count && i < gCollectionUUIDs.count; i++) {
            id col = gCollections[i];
            @try { [tbl setObject:col forKey:gCollectionUUIDs[i]]; } @catch (NSException *e) {}
            @try { [tbl setObject:col forKey:gCollectionCids[i]]; } @catch (NSException *e) {}
        }
    }
}

static void WLAttachCollections(id mgr) {
    if (!mgr) return;
    NSArray *cols = WLCollections(mgr);
    if (!cols.count) return;
    NSMutableArray *arr = nil;
    @try { arr = [mgr valueForKey:@"_wallpaperCollections"]; } @catch (NSException *e) { arr = nil; }
    if ([arr isKindOfClass:[NSMutableArray class]]) {
        for (id col in cols)
            if (![arr containsObject:col]) [arr addObject:col];
    }
    WLRegisterCollections(mgr);
}

static NSArray *WLCollections(id mgr) {
    Class colCls = NSClassFromString(@"WKWallpaperRepresentingCollection");
    @synchronized(colCls) {
        if (WLCollectionsBuilt) return gCollections;
        if (!gItems.count || !colCls) return nil;

        NSMutableArray *cols = [[NSMutableArray alloc] init];
        NSMutableArray *uuids = [[NSMutableArray alloc] init];
        NSMutableArray *cids = [[NSMutableArray alloc] init];
        id dm = nil;
        if (mgr) {
            @try { dm = ((id(*)(id,SEL))objc_msgSend)(mgr, sel_registerName("_downloadManager")); } @catch (NSException *e) { dm = nil; }
        }
        for (NSInteger i = 0; i < (NSInteger)gItems.count; i++) {
            WKWallpaperBundle *b = WLCreateBundle(i);
            if (!b) continue;
            [gBundles addObject:b];
            NSArray *arr = @[b];
            NSDictionary *it = gItems[i];
            NSString *cid = [NSString stringWithFormat:@"TW16-CUSTOM-%lld", (long long)(9100001 + i)];
            id col = ((id(*)(id,SEL,id,id,id,BOOL,id,id))objc_msgSend)(
                [colCls alloc],
                sel_registerName("initWithWallpaperCollectionIdentifier:displayName:previewWallpaperRepresenting:wallpapersShareBaseAppearance:wallpaperRepresentingCollection:downloadManager:"),
                cid, it[@"name"], b, NO, arr, dm);
            if (!col) continue;
            NSUUID *uuid = [NSUUID UUID];
            @try { [col setValue:uuid forKey:@"identifier"]; }
            @catch (NSException *e) {
                Ivar iv = class_getInstanceVariable(colCls, "_identifier");
                if (iv) object_setIvar(col, iv, uuid);
            }
            [cols addObject:col];
            [uuids addObject:uuid];
            [cids addObject:cid];
        }
        gCollections = cols;
        gCollectionUUIDs = uuids;
        gCollectionCids = cids;
        WLCollectionsBuilt = YES;
        return gCollections;
    }
}

static void WLResizeFill165(NSString *path, CGFloat w, CGFloat h) {
    UIImage *img = [UIImage imageWithContentsOfFile:path];
    if (!img) return;
    CGSize isz = img.size;
    if (isz.width <= 0 || isz.height <= 0) return;
    if (fabs(isz.width - w) < 0.5 && fabs(isz.height - h) < 0.5) return;
    CGFloat sc = MAX(w / isz.width, h / isz.height);
    CGFloat dw = isz.width * sc, dh = isz.height * sc;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(w, h), YES, 1.0);
    [img drawInRect:CGRectMake((w - dw) / 2.0, (h - dh) / 2.0, dw, dh)];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    NSData *data = UIImageJPEGRepresentation(out, 0.92);
    if (data.length) [data writeToFile:path atomically:YES];
}

static NSDictionary *WLMake165Asset(NSInteger t, NSString *fullFile) {
    NSDictionary *it = gItems[t];
    return @{
        @"type": @"Still",
        @"identifier": @(9100001 + t),
        @"name": it[@"name"],
        @"fullSizeImageFileName": fullFile,
        @"thumbnailImageFileName": [it[@"thumb"] lastPathComponent],
    };
}

static NSDictionary *WLMake165Plist(NSInteger t) {
    if (t < 0 || t >= (NSInteger)gItems.count) return nil;
    NSDictionary *it = gItems[t];
    BOOL aa = [it[@"appearanceAware"] boolValue];
    NSMutableDictionary *lh = [NSMutableDictionary dictionary];
    lh[@"default"] = WLMake165Asset(t, [it[@"light"] lastPathComponent]);
    lh[@"dark"] = WLMake165Asset(t, [it[@"dark"] lastPathComponent]);
    NSDictionary *assets = @{ @"lockAndHome": lh };
    return @{
        @"version": @1,
        @"identifier": @(9100001 + t),
        @"name": it[@"name"],
        @"family": @"ToneWallpaper",
        @"logicalScreenClass": @"430w-932h@3x~iphone",
        @"appearanceAware": @(aa),
        @"assets": assets,
    };
}

%hook WKWallpaperBundle
- (long long)identifier {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return (long long)(9100001 + t);
    return %orig;
}
- (NSString *)identifierString {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return [NSString stringWithFormat:@"%lld", (long long)(9100001 + t)];
    return %orig;
}
- (NSString *)name {
    NSInteger t = WLTagOf(self);
    if (t >= 0 && t < (NSInteger)gItems.count) return gItems[t][@"name"];
    return %orig;
}
- (NSString *)family {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return @"ToneWallpaper";
    return %orig;
}
- (long long)version {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return 1;
    return %orig;
}
- (NSURL *)thumbnailImageURL {
    NSInteger t = WLTagOf(self);
    if (t >= 0 && t < (NSInteger)gItems.count) return gItems[t][@"thumb"];
    return %orig;
}
- (NSURL *)_bundleURL {
    NSInteger t = WLTagOf(self);
    if (t >= 0 && t < (NSInteger)gItems.count) return gItems[t][@"dir"];
    return %orig;
}
- (BOOL)isAppearanceAware {
    NSInteger t = WLTagOf(self);
    if (t >= 0 && t < (NSInteger)gItems.count) return [gItems[t][@"appearanceAware"] boolValue];
    return %orig;
}
- (BOOL)hasDistinctWallpapersForLocations {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return NO;
    return %orig;
}
- (BOOL)isDynamicWallpaperBundle {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return NO;
    return %orig;
}
- (BOOL)isOffloaded {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return NO;
    return %orig;
}
- (BOOL)disableParallax {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return NO;
    return %orig;
}
- (BOOL)disableModifyingLegibilityBlur {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return NO;
    return %orig;
}
- (NSString *)logicalScreenClass {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return @"430w-932h@3x~iphone";
    return %orig;
}
- (unsigned long long)contentSource {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return 0;
    return %orig;
}
- (id)thumbnailRepresentableForLocation:(id)loc {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return WLStillForTag(t, NO);
    return %orig;
}
- (id)thumbnailRepresentableForLocation:(id)loc andAppearance:(id)app {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return WLStillForTag(t, [app isEqualToString:@"dark"]);
    return %orig;
}
- (id)fileBasedWallpaperForLocation:(id)loc {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return WLStillForTag(t, NO);
    return %orig;
}
- (id)fileBasedWallpaperForLocation:(id)loc andAppearance:(id)app {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return WLStillForTag(t, [app isEqualToString:@"dark"]);
    return %orig;
}
- (id)valueBasedWallpaperForLocation:(id)loc {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return WLStillForTag(t, NO);
    return %orig;
}
- (id)valueBasedWallpaperForLocation:(id)loc andAppearance:(id)app {
    NSInteger t = WLTagOf(self);
    if (t >= 0) return WLStillForTag(t, [app isEqualToString:@"dark"]);
    return %orig;
}
- (UIImage *)thumbnailImage {
    NSInteger t = WLTagOf(self);
    if (t >= 0 && t < (NSInteger)gItems.count) return [UIImage imageWithContentsOfFile:gItems[t][@"thumbPath"]];
    return %orig;
}
- (NSURL *)copyWallpaperRepresentingToDestinationDirectoryURL:(NSURL *)dst error:(NSError **)err {
    NSInteger t = WLTagOf(self);
    if (t >= 0 && t < (NSInteger)gItems.count) {
        NSString *src = [gItems[t][@"dir"] path];
        NSString *dpath = [dst path];
        NSString *subName = [NSString stringWithFormat:@"%lld.ToneWallpaper-430w-932h@3x~iphone.wallpaper", (long long)(9100001 + t)];
        NSString *sub = [dpath stringByAppendingPathComponent:subName];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:sub withIntermediateDirectories:YES attributes:nil error:NULL];
        NSArray *ents = [fm contentsOfDirectoryAtPath:src error:NULL];
        BOOL ok = YES;
        for (NSString *e in ents) {
            if ([e isEqualToString:@"ToneWallpaper.plist"]) continue;
            NSString *sp = [src stringByAppendingPathComponent:e];
            NSString *dp = [sub stringByAppendingPathComponent:e];
            [fm removeItemAtPath:dp error:NULL];
            if (![fm copyItemAtPath:sp toPath:dp error:err]) ok = NO;
        }
        if (!ok) return nil;
        NSDictionary *it = gItems[t];
        WLResizeFill165([sub stringByAppendingPathComponent:[it[@"light"] lastPathComponent]], 1290, 2796);
        WLResizeFill165([sub stringByAppendingPathComponent:[it[@"dark"] lastPathComponent]], 1290, 2796);
        NSDictionary *pl = WLMake165Plist(t);
        if (pl) [pl writeToFile:[sub stringByAppendingPathComponent:@"Wallpaper.plist"] atomically:YES];
        return [NSURL fileURLWithPath:sub isDirectory:YES];
    }
    return %orig;
}
%end

%hook WKWallpaperRepresentingCollectionsManager
- (NSMutableArray *)_wallpaperCollections {
    NSMutableArray *arr = %orig;
    if (WLShouldAddToManager(self) && [arr isKindOfClass:[NSMutableArray class]]) {
        NSArray *cols = WLCollections(self);
        for (id col in cols)
            if (![arr containsObject:col]) [arr addObject:col];
        WLRegisterCollections(self);
    }
    return arr;
}
- (long long)numberOfWallpaperCollections {
    long long orig = %orig;
    if (WLShouldAddToManager(self)) {
        NSArray *cols = WLCollections(self);
        if (cols.count) {
            WLAttachCollections(self);
            NSMutableArray *arr = nil;
            @try { arr = [self valueForKey:@"_wallpaperCollections"]; } @catch (NSException *e) { arr = nil; }
            if ([arr isKindOfClass:[NSArray class]]) return (long long)arr.count;
        }
    }
    return orig;
}
- (id)wallpaperCollectionAtIndex:(long long)index {
    if (WLShouldAddToManager(self)) {
        WLAttachCollections(self);
        NSArray *arr = nil;
        @try { arr = [self valueForKey:@"_wallpaperCollections"]; } @catch (NSException *e) { arr = nil; }
        if ([arr isKindOfClass:[NSArray class]] && index >= 0 && index < (long long)arr.count) {
            id o = arr[(NSUInteger)index];
            if (WLIsCustomCollection(o)) return o;
        }
    }
    return %orig;
}
- (id)wallpaperCollectionWithIdentifier:(id)ident {
    if (WLShouldAddToManager(self) && gCollections.count) {
        for (id col in gCollections) {
            id cid = [col valueForKey:@"identifier"];
            id wcid = [col valueForKey:@"wallpaperCollectionIdentifier"];
            if ((cid && [ident isEqual:cid]) || (wcid && [ident isEqual:wcid])) return col;
        }
    }
    return %orig;
}
%end

%ctor {
    @autoreleasepool {
        WLSetupItems();
    }
}