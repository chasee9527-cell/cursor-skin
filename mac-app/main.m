#import <Cocoa/Cocoa.h>
#import <dlfcn.h>
#import <math.h>
#import <CommonCrypto/CommonDigest.h>
#import <sys/file.h>
#import <sys/sysctl.h>
#import <unistd.h>
#import <Security/AuthSession.h>

// --- CoreGraphics private cursor APIs (non-SIP, session-scoped) ---
typedef int CGSConnectionID;
typedef CGSConnectionID (*CGSMainConnectionIDFunc)(void);
typedef CGError (*CGSRegisterCursorWithImagesFunc)(
    CGSConnectionID cid, const char *cursorName, bool setGlobally, bool instantly,
    CGSize cursorSize, CGPoint hotspot, NSUInteger frameCount, CGFloat frameDuration,
    CFArrayRef imageArray, int *seed);
typedef CGError (*CGSRemoveRegisteredCursorFunc)(
    CGSConnectionID cid, const char *cursorName, bool setGlobally);
typedef CGError (*CGSCopyRegisteredCursorImagesFunc)(
    CGSConnectionID cid, const char *cursorName, CGSize *size, CGPoint *hotspot,
    NSUInteger *frameCount, CGFloat *frameDuration, CFArrayRef *imageArray);
// --- CoreSVG private in-process vector rendering ---
typedef void *CGSVGDocumentRef;
typedef CGSVGDocumentRef (*CGSVGDocumentCreateFromDataFunc)(CFDataRef data, CFDictionaryRef options);
typedef void (*CGSVGDocumentReleaseFunc)(CGSVGDocumentRef doc);
typedef CGSize (*CGSVGDocumentGetCanvasSizeFunc)(CGSVGDocumentRef doc);
typedef void (*CGContextDrawSVGDocumentFunc)(CGContextRef ctx, CGSVGDocumentRef doc);

static CGSMainConnectionIDFunc pMainCid;
static CGSRegisterCursorWithImagesFunc pRegCursor;
static CGSRemoveRegisteredCursorFunc pRemCursor;
static CGSCopyRegisteredCursorImagesFunc pCopyCursor;

static CGSVGDocumentCreateFromDataFunc pSVGCreate;
static CGSVGDocumentReleaseFunc pSVGRelease;
static CGSVGDocumentGetCanvasSizeFunc pSVGSize;
static CGContextDrawSVGDocumentFunc pSVGDraw;

static BOOL loadPrivateAPIs(void) {
    void *cg = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY);
    void *svg = dlopen("/System/Library/PrivateFrameworks/CoreSVG.framework/CoreSVG", RTLD_LAZY);
    if (!cg || !svg) return NO;
    pMainCid = dlsym(cg, "CGSMainConnectionID");
    pRegCursor = dlsym(cg, "CGSRegisterCursorWithImages");
    pRemCursor = dlsym(cg, "CGSRemoveRegisteredCursor");
    pCopyCursor = dlsym(cg, "CGSCopyRegisteredCursorImages");

    pSVGCreate = dlsym(svg, "CGSVGDocumentCreateFromData");
    pSVGRelease = dlsym(svg, "CGSVGDocumentRelease");
    pSVGSize = dlsym(svg, "CGSVGDocumentGetCanvasSize");
    pSVGDraw = dlsym(svg, "CGContextDrawSVGDocument");
    return (pMainCid && pRegCursor && pRemCursor && pCopyCursor && pSVGCreate && pSVGSize && pSVGRelease && pSVGDraw);
}

static NSColor *colorFromHex(NSString *hex, CGFloat alpha) {
    NSString *clean = [hex stringByReplacingOccurrencesOfString:@"#" withString:@""];
    unsigned rgb = 0;
    [[NSScanner scannerWithString:clean] scanHexInt:&rgb];
    return [NSColor colorWithSRGBRed:((rgb >> 16) & 0xFF) / 255.0
                               green:((rgb >> 8) & 0xFF) / 255.0
                                blue:(rgb & 0xFF) / 255.0
                               alpha:alpha];
}

// Render 1 or N SVG files into a vertical sprite-strip CGImageRef at exact pixel size (pxSize x pxSize*count)
static CGImageRef createSpriteStripCGImage(NSArray<NSString *> *svgPaths, NSInteger pxSize) {
    NSInteger count = (NSInteger)svgPaths.count;
    if (count <= 0) return NULL;
    NSInteger totalH = pxSize * count;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo bi = (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big;
    CGContextRef ctx = CGBitmapContextCreate(NULL, pxSize, totalH, 8, pxSize * 4, cs, bi);
    CGColorSpaceRelease(cs);
    if (!ctx) return NULL;

    CGContextSetAllowsAntialiasing(ctx, true);
    CGContextSetShouldAntialias(ctx, true);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextClearRect(ctx, CGRectMake(0, 0, pxSize, totalH));

    for (NSInteger i = 0; i < count; i++) {
        NSData *data = [NSData dataWithContentsOfFile:svgPaths[i]];
        if (!data) { CGContextRelease(ctx); return NULL; }
        CGSVGDocumentRef doc = pSVGCreate((__bridge CFDataRef)data, NULL);
        if (!doc) { CGContextRelease(ctx); return NULL; }
        CGSize sz = pSVGSize(doc);
        if (sz.width <= 0 || sz.height <= 0) sz = CGSizeMake(256, 256);

        // Frame 0 at top of vertical strip (highest Y in CG bottom-up coordinates)
        CGFloat yOffset = (CGFloat)(count - 1 - i) * (CGFloat)pxSize;
        CGContextSaveGState(ctx);
        CGContextTranslateCTM(ctx, 0, yOffset);
        CGContextScaleCTM(ctx, (CGFloat)pxSize / sz.width, (CGFloat)pxSize / sz.height);
        pSVGDraw(ctx, doc);
        CGContextRestoreGState(ctx);
        pSVGRelease(doc);
    }
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return img;
}

static NSImage *renderSVGToNSImage(NSString *svgPath, CGFloat ptSize) {
    CGImageRef cgImg = createSpriteStripCGImage(@[svgPath], (NSInteger)round(ptSize * 2.0));
    if (!cgImg) return nil;
    NSImage *img = [[NSImage alloc] initWithCGImage:cgImg size:NSMakeSize(ptSize, ptSize)];
    CGImageRelease(cgImg);
    return img;
}

// Snapshots include every resolution. Compare rendered pixels and metadata, rather
// than PNG bytes, since the server can return a different CGImage representation.
static NSDictionary *cursorSnapshot(CGSize size, CGPoint hot, NSUInteger frames, CGFloat delay,
                                    NSArray *images, BOOL saveImages) {
    if (!images.count || !frames || size.width <= 0 || size.height <= 0 ||
        !isfinite(delay) || delay < 0) return nil;
    NSMutableArray *hashes = [NSMutableArray array], *pngs = [NSMutableArray array];
    for (id object in images) {
        CGImageRef img = (__bridge CGImageRef)object;
        size_t w = CGImageGetWidth(img), h = CGImageGetHeight(img);
        if (!w || !h || w > 4096 || h > 16384 || w*h > 8*1024*1024) return nil;
        NSMutableData *pixels = [NSMutableData dataWithLength:w*h*4];
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(pixels.mutableBytes, w, h, 8, w*4, cs,
            kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs);
        if (!ctx) return nil;
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), img);
        CGContextRelease(ctx);
        unsigned char hash[CC_SHA256_DIGEST_LENGTH];
        CC_SHA256(pixels.bytes, (CC_LONG)pixels.length, hash);
        [hashes addObject:@[@(w), @(h), [NSData dataWithBytes:hash length:sizeof(hash)]]];
        if (saveImages) {
            NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:img];
            NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            NSBitmapImageRep *decoded = png ? [NSBitmapImageRep imageRepWithData:png] : nil;
            if (!decoded.CGImage) return nil;
            NSArray *roundTrip = @[(__bridge id)decoded.CGImage];
            NSDictionary *check = cursorSnapshot(size, hot, frames, delay, roundTrip, NO);
            if (![hashes.lastObject isEqual:[check[@"key"][@"reps"] firstObject]]) return nil;
            [pngs addObject:png];
        }
    }
    NSDictionary *key = @{@"w":@(size.width), @"h":@(size.height), @"x":@(hot.x),
        @"y":@(hot.y), @"fc":@(frames), @"fd":@((float)delay), @"reps":hashes};
    return saveImages ? @{@"key":key, @"pngs":pngs} : @{@"key":key};
}

static NSDictionary *readCursor(CGSConnectionID cid, NSString *name, BOOL saveImages) {
    CGSize size = CGSizeZero; CGPoint hot = CGPointZero;
    NSUInteger frames = 0; CGFloat delay = 0; CFArrayRef raw = NULL;
    CGError err = pCopyCursor(cid, name.UTF8String, &size, &hot, &frames, &delay, &raw);
    NSArray *images = CFBridgingRelease(raw);
    // On 25G83, a missing name leaves all output arguments empty (1007).
    if (err == kCGErrorRangeCheck && !images && !frames && CGSizeEqualToSize(size, CGSizeZero)) return @{@"key":@"absent"};
    if (err) {
        fprintf(stderr, "%s copy=%d\n", name.UTF8String, err);
        return nil;
    }
    return cursorSnapshot(size, hot, frames, delay, images, saveImages);
}

// The regression harness switches this off and uses UUID-scoped cursor names.
static BOOL cursorWritesAreGlobal = YES;
static NSInteger failWriteAfter = -1;
static BOOL writeCursor(CGSConnectionID cid, NSString *name, NSDictionary *snapshot, NSArray *images) {
    if (failWriteAfter == 0) { failWriteAfter = -1; return NO; }
    if (failWriteAfter > 0) failWriteAfter--;
    id key = snapshot[@"key"];
    CGError err;
    if ([key isEqual:@"absent"]) {
        err = pRemCursor(cid, name.UTF8String, cursorWritesAreGlobal);
    } else {
        if (!images) {
            NSMutableArray *decoded = [NSMutableArray array];
            for (NSData *png in snapshot[@"pngs"]) {
                NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:png];
                if (!rep.CGImage) return NO;
                [decoded addObject:(__bridge id)rep.CGImage];
            }
            images = decoded;
        }
        CGSize size = CGSizeMake([key[@"w"] doubleValue], [key[@"h"] doubleValue]);
        CGPoint hot = CGPointMake([key[@"x"] doubleValue], [key[@"y"] doubleValue]);
        NSUInteger fc = [key[@"fc"] unsignedIntegerValue];
        CGFloat fd = [key[@"fd"] doubleValue];
        if (!images.count || !fc) return NO;
        if (![cursorSnapshot(size, hot, fc, fd, images, NO)[@"key"] isEqual:key]) return NO;
        int seed = 0;
        err = pRegCursor(cid, name.UTF8String, cursorWritesAreGlobal, cursorWritesAreGlobal, size, hot, fc, fd,
                         (__bridge CFArrayRef)images, &seed);
        fprintf(stderr, "%s register=%d fc=%lu fd=%.3f\n", name.UTF8String, err, (unsigned long)fc, fd);
    }
    if (err) fprintf(stderr, "%s write=%d\n", name.UTF8String, err);
    return err == kCGErrorSuccess;
}

static BOOL validCursorKey(id key) {
    if ([key isEqual:@"absent"]) return YES;
    if (![key isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *field in @[@"w",@"h",@"x",@"y",@"fc",@"fd"]) if (![key[field] isKindOfClass:NSNumber.class] || !isfinite([key[field] doubleValue])) return NO;
    if ([key[@"w"] doubleValue] <= 0 || [key[@"h"] doubleValue] <= 0 || [key[@"fc"] integerValue] < 1 || [key[@"fd"] doubleValue] < 0 || ![key[@"reps"] isKindOfClass:NSArray.class] || ![key[@"reps"] count]) return NO;
    for (id rep in key[@"reps"]) {
        if (![rep isKindOfClass:NSArray.class] || [rep count] != 3 || ![rep[0] isKindOfClass:NSNumber.class] || ![rep[1] isKindOfClass:NSNumber.class] || ![rep[2] isKindOfClass:NSData.class] || [rep[2] length] != CC_SHA256_DIGEST_LENGTH) return NO;
    }
    return YES;
}
static BOOL validJournal(NSDictionary *state, NSString *skinID) {
    if (![state isKindOfClass:NSDictionary.class] || ![state[@"version"] isEqual:@1] ||
        ![state[@"skinId"] isKindOfClass:NSString.class] || ![state[@"active"] isKindOfClass:NSNumber.class] ||
        ![state[@"size"] isKindOfClass:NSNumber.class] || ![state[@"session"] isKindOfClass:NSString.class] ||
        ![state[@"entries"] isKindOfClass:NSDictionary.class]) return NO;
    for (id name in state[@"entries"]) {
        if (![name isKindOfClass:NSString.class] || ![name length]) return NO;
        id entry = state[@"entries"][name];
        if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"base"] isKindOfClass:NSDictionary.class] ||
            !validCursorKey(entry[@"owned"]) || (entry[@"pending"] && !validCursorKey(entry[@"pending"]))) return NO;
        NSDictionary *base = entry[@"base"];
        if (!validCursorKey(base[@"key"])) return NO;
        if ([base[@"key"] isEqual:@"absent"]) continue;
        if (![base[@"pngs"] isKindOfClass:NSArray.class] || [base[@"pngs"] count] != [base[@"key"][@"reps"] count]) return NO;
        for (id png in base[@"pngs"]) if (![png isKindOfClass:NSData.class]) return NO;
    }
    return YES;
}

static NSString *loginSession(void) {
    SecuritySessionId session = 0;
    char boot[64] = {0};
    size_t len = sizeof(boot);
    if (SessionGetInfo(callerSecuritySession, &session, NULL) != errSecSuccess ||
        sysctlbyname("kern.bootsessionuuid", boot, &len, NULL, 0) != 0) return nil;
    return [NSString stringWithFormat:@"%s/%u", boot, (unsigned)session];
}

@interface SkinManager : NSObject
@property (nonatomic, strong) NSDictionary *skin;
@property (nonatomic, copy) NSString *skinDir;
@property (nonatomic, assign) BOOL isEnabled;
@property (nonatomic, copy) NSString *lastStatus;
@end

@implementation SkinManager

- (instancetype)initWithSkinDir:(NSString *)dir {
    if ((self = [super init])) {
        _skinDir = [dir copy];
        NSData *data = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"skin.json"]];
        if (data) _skin = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSDictionary *st = [self readSavedState];
        _isEnabled = [st[@"active"] boolValue] && [st[@"skinId"] isEqual:_skin[@"id"]];
    }
    return self;
}

- (NSString *)appSupportDir {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/CursorSkinManager"];
}

- (NSString *)journalPath {
    return [[self appSupportDir] stringByAppendingPathComponent:@"slots-state.plist"];
}

- (NSDictionary *)legacyState {
    return [NSDictionary dictionaryWithContentsOfFile:[[self appSupportDir] stringByAppendingPathComponent:@"state.plist"]];
}

- (NSDictionary *)readSavedState {
    if ([[NSFileManager defaultManager] fileExistsAtPath:[self journalPath]]) {
        NSDictionary *journal = [NSDictionary dictionaryWithContentsOfFile:[self journalPath]];
        return validJournal(journal, nil) && [journal[@"session"] isEqual:loginSession()] ? journal : nil;
    }
    return nil;
}

- (BOOL)persistEntries:(NSDictionary *)entries size:(NSInteger)size legacy:(BOOL)legacy {
    NSString *session = loginSession();
    if (!session) return NO;
    NSDictionary *state = @{@"session":session, @"version":@1, @"entries":entries, @"size":@(size), @"legacy":@(legacy),
                            @"active":@(entries.count > 0), @"skinId":self.skin[@"id"]};
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:state
        format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    BOOL ok = [data writeToFile:[self journalPath] options:NSDataWritingAtomic error:&error];
    if (!ok) NSLog(@"Cannot save cursor recovery data: %@", error);
    return ok;
}

- (NSArray *)imagesForCursor:(NSDictionary *)cur size:(NSInteger)size {
    NSMutableArray *paths = [NSMutableArray array];
    NSArray *files = cur[@"frames"] ?: @[cur[@"file"]];
    for (NSString *file in files) {
        NSString *svg = [[self.skinDir stringByAppendingPathComponent:@"svg"] stringByAppendingPathComponent:file];
        [paths addObject:[svg stringByAppendingPathExtension:@"svg"]];
    }
    NSMutableArray *images = [NSMutableArray array];
    for (int scale = 1; scale <= 2; scale++) {
        CGImageRef img = createSpriteStripCGImage(paths, size * scale);
        if (!img) return nil;
        [images addObject:CFBridgingRelease(img)];
    }
    return images;
}

- (NSInteger)slotCount {
    NSInteger n = 0;
    for (NSDictionary *cur in self.skin[@"cursors"]) n += [cur[@"macIds"] count];
    return n;
}

- (NSInteger)applySize:(NSInteger)size cid:(CGSConnectionID)cid state:(NSDictionary *)state {
    NSDictionary *previous = state[@"entries"] ?: @{};
    NSMutableDictionary *prepared = [previous mutableCopy], *before = [NSMutableDictionary dictionary];
    NSMutableDictionary *targets = [NSMutableDictionary dictionary];
    NSMutableArray *names = [NSMutableArray array];
    BOOL legacy = [state[@"legacy"] boolValue] || (!state && [[[self legacyState] objectForKey:@"active"] boolValue]);
    self.lastStatus = @"本次启用未完成：无法准备素材或恢复记录";
    // Stage every image and baseline before mutating any registration.
    for (NSDictionary *cur in self.skin[@"cursors"]) {
        if (![cur[@"macIds"] count]) continue;
        NSArray *images = [self imagesForCursor:cur size:size];
        NSUInteger fc = MAX(1UL, [cur[@"frames"] count]);
        CGFloat fd = [cur[@"frameDurationMs"] doubleValue] / 1000.0;
        CGPoint hot = CGPointMake(round([cur[@"hotspot"][0] doubleValue]*size/256),
                                  round([cur[@"hotspot"][1] doubleValue]*size/256));
        hot.x = MIN(MAX(0, hot.x), size-1); hot.y = MIN(MAX(0, hot.y), size-1);
        NSDictionary *target = cursorSnapshot(CGSizeMake(size,size), hot, fc, fd, images, NO);
        if (!target || (fc > 1 && fd <= 0)) return 0;
        for (NSString *name in cur[@"macIds"]) {
            NSDictionary *current = readCursor(cid, name, YES);
            if (!current || before[name]) return 0;
            NSDictionary *old = previous[name];
            BOOL owned = [current[@"key"] isEqual:old[@"owned"]] || [current[@"key"] isEqual:old[@"pending"]];
            if (old && !owned) {
                self.lastStatus = [NSString stringWithFormat:@"已保留外部更改：%@", name];
                return 0;
            }
            NSDictionary *base = old ? old[@"base"] : current;
            if (!base) return 0;
            before[name] = current;
            prepared[name] = @{@"base":base, @"owned":current[@"key"], @"pending":target[@"key"]};
            targets[name] = @{@"snapshot":target, @"images":images};
            [names addObject:name];
        }
    }
    NSUInteger targetCount = names.count;
    // Include retired slots in the same transaction, restoring their original base.
    for (NSString *name in previous) {
        if (targets[name]) continue;
        NSDictionary *old = previous[name], *current = readCursor(cid, name, YES);
        if (!current || (![current[@"key"] isEqual:old[@"owned"]] &&
                         ![current[@"key"] isEqual:old[@"pending"]])) {
            self.lastStatus = [NSString stringWithFormat:@"已保留外部更改：%@", name];
            return 0;
        }
        before[name] = current;
        prepared[name] = @{@"base":old[@"base"], @"owned":current[@"key"], @"pending":old[@"base"][@"key"]};
        targets[name] = @{@"snapshot":old[@"base"], @"retired":@YES};
        [names addObject:name];
    }
    if (!targetCount || ![self persistEntries:prepared size:size legacy:legacy]) return 0;
    NSMutableArray *written = [NSMutableArray array];
    NSMutableDictionary *committed = [previous mutableCopy];
    NSUInteger verified = 0;
    for (NSString *name in names) {
        NSDictionary *target = targets[name][@"snapshot"];
        NSDictionary *current = readCursor(cid, name, NO);
        if (!current) break;
        if (![current[@"key"] isEqual:target[@"key"]]) {
            if (![current[@"key"] isEqual:before[name][@"key"]]) break;
            [written addObject:name];
            if (!writeCursor(cid, name, target, targets[name][@"images"])) break;
            if (![[readCursor(cid,name,NO) objectForKey:@"key"] isEqual:target[@"key"]]) {
                fprintf(stderr, "%s registration readback mismatch\n",name.UTF8String);
                break;
            }
        }
        if ([targets[name][@"retired"] boolValue]) [committed removeObjectForKey:name];
        else committed[name] = @{@"base":prepared[name][@"base"], @"owned":target[@"key"]};
        verified++;
    }
    if (verified == names.count && [self persistEntries:committed size:size legacy:legacy]) {
        self.isEnabled = YES;
        self.lastStatus = [NSString stringWithFormat:@"已启用 · %lu 个槽位 · %ld pt", (unsigned long)verified, (long)size];
        return targetCount;
    }
    NSMutableDictionary *remaining = [previous mutableCopy];
    for (NSString *name in written.reverseObjectEnumerator) {
        id key = [readCursor(cid,name,NO) objectForKey:@"key"];
        if ([key isEqual:before[name][@"key"]]) continue;
        if ([key isEqual:prepared[name][@"pending"]] && writeCursor(cid,name,before[name],nil) &&
            [[readCursor(cid,name,NO) objectForKey:@"key"] isEqual:before[name][@"key"]]) continue;
        remaining[name] = prepared[name];
    }
    BOOL saved;
    if ([remaining isEqual:previous] && state) {
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:state format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
        saved = data && [data writeToFile:self.journalPath options:NSDataWritingAtomic error:nil];
    } else saved = [self persistEntries:remaining size:[state[@"size"] integerValue] legacy:legacy];
    self.isEnabled = saved && [remaining isEqual:previous] && [state[@"skinId"] isEqual:self.skin[@"id"]] && [state[@"active"] boolValue];
    self.lastStatus = saved && [remaining isEqual:previous] ? @"启用未完成，已撤回本次更改" : @"启用未完成，已保留恢复记录";
    return 0;
}

- (NSInteger)restoreState:(NSDictionary *)state cid:(CGSConnectionID)cid {
    NSDictionary *entries = state[@"entries"] ?: @{};
    NSMutableDictionary *remaining = [entries mutableCopy];
    NSInteger restored = 0, external = 0;
    // Restore *S / primary slots before legacy Arrow/IBeam aliases (on macOS 26, Arrow/IBeam mirror ArrowS/IBeamS).
    NSArray<NSString *> *orderedNames = [entries.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        BOOL aAlias = [a isEqualToString:@"com.apple.coregraphics.Arrow"] || [a isEqualToString:@"com.apple.coregraphics.IBeam"];
        BOOL bAlias = [b isEqualToString:@"com.apple.coregraphics.Arrow"] || [b isEqualToString:@"com.apple.coregraphics.IBeam"];
        if (aAlias != bAlias) return aAlias ? NSOrderedDescending : NSOrderedAscending;
        return [a compare:b];
    }];
    for (NSString *name in orderedNames) {
        NSDictionary *entry = entries[name], *base = entry[@"base"];
        id key = [readCursor(cid,name,NO) objectForKey:@"key"];
        if (!key || !base[@"key"]) continue;
        if ([key isEqual:base[@"key"]]) {
            [remaining removeObjectForKey:name];
            continue;
        }
        if (![key isEqual:entry[@"owned"]] && ![key isEqual:entry[@"pending"]]) {
            external++;
            [remaining removeObjectForKey:name];
            continue;
        }
        if (writeCursor(cid,name,base,nil) &&
            [[readCursor(cid,name,NO) objectForKey:@"key"] isEqual:base[@"key"]]) {
            restored++;
            [remaining removeObjectForKey:name];
        }
    }
    [self setLaunchAtLogin:NO logicalSize:0];
    BOOL legacy = [state[@"legacy"] boolValue] || (!state && [[[self legacyState] objectForKey:@"active"] boolValue]);
    BOOL saved = !state || [self persistEntries:remaining size:[state[@"size"] integerValue] legacy:legacy];
    self.isEnabled = remaining.count > 0 || !saved;
    if ([self isLaunchAgentInstalled]) {
        self.lastStatus = @"指针已检查，登录启动项移除失败，可重试";
        return -1;
    }
    if (self.isEnabled) self.lastStatus = @"部分槽位待恢复，已保留记录，可重试";
    else if (legacy) self.lastStatus = @"已保留启用前的状态；如需系统指针，可注销再登录";
    else self.lastStatus = [NSString stringWithFormat:@"已还原 %ld 项，保留 %ld 项外部更改", (long)restored, (long)external];
    return (self.isEnabled || (legacy && !state)) ? -1 : restored;
}

- (NSInteger)changeCursorsAtSize:(NSInteger)size restore:(BOOL)restore {
    self.lastStatus = @"无法连接图形会话或读取恢复记录";
    CGSConnectionID cid = pMainCid();
    if (!cid || (!restore && (size < 28 || size > 64))) return -1;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:self.appSupportDir withIntermediateDirectories:YES attributes:nil error:nil]) return -1;
    NSString *lock = [self.appSupportDir stringByAppendingPathComponent:@"cursor.lock"];
    int fd = open(lock.fileSystemRepresentation, O_CREAT|O_RDWR|O_CLOEXEC, 0600);
    if (fd < 0) return -1;
    NSInteger result = -1;
    if (flock(fd, LOCK_EX) == 0) {
        NSString *path = self.journalPath;
        NSDictionary *state = [NSDictionary dictionaryWithContentsOfFile:path];
        if (![fm fileExistsAtPath:path] || validJournal(state, self.skin[@"id"])) {
            NSString *session = loginSession();
            if (state && ![state[@"session"] isEqual:session]) state = @{};
            if (session) result = restore ? [self restoreState:state cid:cid] : [self applySize:size cid:cid state:state];
        }
    }
    close(fd);
    return result;
}

- (NSString *)launchAgentsDir {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents"];
}

- (NSString *)launchAgentPath {
    return [[self launchAgentsDir] stringByAppendingPathComponent:@"com.cursorskin.manager.plist"];
}

- (BOOL)isLaunchAgentInstalled {
    return [[NSFileManager defaultManager] fileExistsAtPath:[self launchAgentPath]];
}

- (BOOL)setLaunchAtLogin:(BOOL)enable logicalSize:(NSInteger)ptSize {
    NSString *plistPath = [self launchAgentPath];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (!enable) {
        if (![fm fileExistsAtPath:plistPath]) return YES;
        return [fm removeItemAtPath:plistPath error:nil];
    }
    if (![fm createDirectoryAtPath:[plistPath stringByDeletingLastPathComponent]
       withIntermediateDirectories:YES attributes:nil error:nil]) {
        return NO;
    }

    NSString *execPath = [[NSBundle mainBundle] executablePath];
    NSString *skinId = self.skin[@"id"] ?: @"cursor-skin";
    NSDictionary *plist = @{
        @"Label": @"com.cursorskin.manager",
        @"ProgramArguments": @[execPath, @"--apply-and-exit", @"--skin", skinId, @"--size", [NSString stringWithFormat:@"%ld", (long)ptSize]],
        @"RunAtLoad": @YES,
    };
    return [plist writeToFile:plistPath atomically:YES];
}

@end

// Validate imported and bundled resources before the UI or cursor engine consumes them.
static BOOL safeStem(NSString *s) {
    return [s isKindOfClass:NSString.class] && s.length && ![s isEqual:@"."] && ![s isEqual:@".."] && [s.lastPathComponent isEqual:s] && ![s containsString:@"/"];
}
static NSDictionary *loadSkinAtPath(NSString *dir) {
    NSData *data = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"skin.json"]];
    id skin = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![skin isKindOfClass:NSDictionary.class]) return nil;
    NSString *sid = skin[@"id"];
    NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:@"^[a-z0-9]+(?:-[a-z0-9]+)*$" options:0 error:nil];
    if (![sid isKindOfClass:NSString.class] || ![pattern firstMatchInString:sid options:0 range:NSMakeRange(0,sid.length)] ||
        ![skin[@"name"] isKindOfClass:NSString.class] || ![skin[@"subtitle"] isKindOfClass:NSString.class] ||
        ![skin[@"tagline"] isKindOfClass:NSString.class] || ![skin[@"version"] isKindOfClass:NSString.class] ||
        ![skin[@"defaultLogicalSize"] isKindOfClass:NSNumber.class] || [skin[@"defaultLogicalSize"] integerValue] < 28 || [skin[@"defaultLogicalSize"] integerValue] > 64 ||
        ![skin[@"palette"] isKindOfClass:NSDictionary.class] || ![skin[@"cursors"] isKindOfClass:NSArray.class] || [skin[@"cursors"] count] != 15) return nil;
    for (NSString *key in @[@"ink",@"accent",@"cream",@"stickerBg",@"canvasBg",@"cardBg"]) {
        id color = skin[@"palette"][key];
        if (![color isKindOfClass:NSString.class] || [color length] != 7 || ![color hasPrefix:@"#"]) return nil;
    }
    NSMutableSet *slots = [NSMutableSet set], *ids = [NSMutableSet set], *cursorIDs = [NSMutableSet set];
    NSSet *required = [NSSet setWithArray:@[@"Arrow",@"IBeam",@"Hand",@"Wait",@"No",@"SizeWE",@"SizeNS",@"SizeNWSE",@"SizeNESW",@"SizeAll",@"Crosshair",@"NWPen",@"Help",@"AppStarting",@"UpArrow"]];
    for (id c in skin[@"cursors"]) {
        if (![c isKindOfClass:NSDictionary.class] || !safeStem(c[@"file"]) || !safeStem(c[@"id"]) ||
            ![c[@"label"] isKindOfClass:NSString.class] || ![c[@"winSlot"] isKindOfClass:NSString.class] || [slots containsObject:c[@"winSlot"]] || [cursorIDs containsObject:c[@"id"]] ||
            ![c[@"hotspot"] isKindOfClass:NSArray.class] || [c[@"hotspot"] count] != 2 ||
            ![c[@"macIds"] isKindOfClass:NSArray.class]) return nil;
        [slots addObject:c[@"winSlot"]]; [cursorIDs addObject:c[@"id"]];
        for (id coord in c[@"hotspot"]) if (![coord isKindOfClass:NSNumber.class] || [coord doubleValue] < 0 || [coord doubleValue] > 255) return nil;
        for (id mid in c[@"macIds"]) {
            if (![mid isKindOfClass:NSString.class] || ![mid length] || [ids containsObject:mid]) return nil;
            [ids addObject:mid];
        }
        if (![c[@"winSlot"] isEqual:@"NWPen"] && ![c[@"macIds"] count]) return nil;
        id frames = c[@"frames"];
        if (frames && (![frames isKindOfClass:NSArray.class] || [frames count] < 2 || ![c[@"frameDurationMs"] isKindOfClass:NSNumber.class] || [c[@"frameDurationMs"] doubleValue] <= 0)) return nil;
        NSArray *files = [@[c[@"file"]] arrayByAddingObjectsFromArray:frames ?: @[]];
        for (id file in files) {
            if (!safeStem(file)) return nil;
            NSString *path = [[dir stringByAppendingPathComponent:@"svg"] stringByAppendingPathComponent:[file stringByAppendingPathExtension:@"svg"]];
            NSXMLDocument *xml = [[NSXMLDocument alloc] initWithContentsOfURL:[NSURL fileURLWithPath:path] options:0 error:nil];
            NSXMLElement *root = xml.rootElement;
            NSString *viewBox = [[root attributeForName:@"viewBox"] stringValue];
            NSArray *raw = [viewBox componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ,\t\r\n"]];
            NSMutableArray *parts = [NSMutableArray array]; for (NSString *part in raw) if (part.length) [parts addObject:part];
            if (![root.localName ?: root.name isEqualToString:@"svg"] || ![parts isEqual:@[@"0",@"0",@"256",@"256"]]) return nil;
        }
    }
    return [slots isEqual:required] ? skin : nil;
}
static NSString *bundledSkinsDir(void) { return [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:@"skins"]; }
static NSString *importedSkinsDir(void) { return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/CursorSkinManager/imported-skins"]; }
static NSArray<NSDictionary *> *discoverSkins(BOOL includeImported) {
    NSMutableArray *found = [NSMutableArray array];
    NSMutableSet *ids = [NSMutableSet set];
    NSArray *roots = includeImported ? @[bundledSkinsDir(), importedSkinsDir()] : @[bundledSkinsDir()];
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *root in roots) {
        for (NSString *name in [[fm contentsOfDirectoryAtPath:root error:nil] sortedArrayUsingSelector:@selector(compare:)]) {
            if ([name hasPrefix:@"_"]) continue;
            NSString *dir = [root stringByAppendingPathComponent:name];
            NSDictionary *skin = loadSkinAtPath(dir);
            if (!skin || ![skin[@"id"] isEqual:name] || [ids containsObject:name]) continue;
            [ids addObject:name];
            [found addObject:@{@"skin":skin, @"path":dir, @"imported":@([root isEqual:importedSkinsDir()])}];
        }
    }
    return found;
}

// --- Custom rounded card view ---
@interface CardView : NSView
@property (nonatomic, strong) NSColor *fillColor;
@property (nonatomic, strong) NSColor *borderColor;
@property (nonatomic, assign) CGFloat radius;
@end

@implementation CardView
- (void)drawRect:(NSRect)dirtyRect {
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.75, 0.75)
                                                      xRadius:self.radius yRadius:self.radius];
    [self.fillColor setFill];
    [p fill];
    if (self.borderColor) {
        [self.borderColor setStroke];
        p.lineWidth = 1.2;
        [p stroke];
    }
}
@end

// --- Main App Controller ---
@interface AppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) SkinManager *manager;
@property (nonatomic, strong) NSTextField *statusLabel;
@property (nonatomic, strong) NSTextField *sizeLabel;
@property (nonatomic, strong) NSSlider *sizeSlider;
@property (nonatomic, strong) NSButton *enableBtn;
@property (nonatomic, strong) NSButton *restoreBtn;
@property (nonatomic, strong) NSButton *loginCheck;
@property (nonatomic, strong) NSColor *mutedColor;
@property (nonatomic, strong) NSColor *accentColor;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSImageView *> *animViews;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<NSImage *> *> *animFrames;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *animDurations;
@property (nonatomic, strong) NSArray<NSDictionary *> *skins;
@property (nonatomic, assign) NSInteger selectedSkin;
@property (nonatomic, strong) NSView *sidebar;
@property (nonatomic, assign) NSTimeInterval animStart;
@property (nonatomic, assign) NSInteger currentSize;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.skins = discoverSkins(YES);
    if (!self.skins.count) {
        NSAlert *a = [[NSAlert alloc] init]; a.messageText = @"未找到有效皮肤"; [a runModal]; [NSApp terminate:nil]; return;
    }
    self.selectedSkin = 0;
    self.manager = [[SkinManager alloc] initWithSkinDir:self.skins[0][@"path"]];
    NSString *activeID = [self.manager readSavedState][@"skinId"];
    for (NSUInteger i = 0; i < self.skins.count; i++) if ([self.skins[i][@"skin"][@"id"] isEqual:activeID]) { self.selectedSkin = i; self.manager = [[SkinManager alloc] initWithSkinDir:self.skins[i][@"path"]]; break; }

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSInteger savedSz = [ud integerForKey:@"cursorLogicalSize"];
    if (self.manager.isEnabled) {
        NSInteger activeSize = [[self.manager readSavedState][@"size"] integerValue];
        if (activeSize >= 28 && activeSize <= 64) savedSz = activeSize;
    }
    self.currentSize = (savedSz >= 28 && savedSz <= 64) ? savedSz : ([self.manager.skin[@"defaultLogicalSize"] integerValue] ?: 40);
    self.animViews = [NSMutableDictionary dictionary];
    self.animFrames = [NSMutableDictionary dictionary];
    self.animDurations = [NSMutableDictionary dictionary];
    self.animStart = NSProcessInfo.processInfo.systemUptime;

    [self buildWindow];

    // Gentle live preview timer for all animated cursor cards
    [NSTimer scheduledTimerWithTimeInterval:0.04 repeats:YES block:^(NSTimer * _Nonnull timer) {
        for (NSString *cid in self.animViews) {
            NSArray<NSImage *> *frames = self.animFrames[cid];
            if (frames.count > 0) {
                self.animViews[cid].image = frames[(NSUInteger)((NSProcessInfo.processInfo.systemUptime - self.animStart) / self.animDurations[cid].doubleValue) % frames.count];
            }
        }
    }];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}

- (void)buildWindow {
    NSDictionary *skin = self.manager.skin;
    NSDictionary *pal = skin[@"palette"];
    NSColor *canvasBg = colorFromHex(pal[@"canvasBg"] ?: @"#FEFAF1", 1.0);
    NSColor *cardBg   = colorFromHex(pal[@"cardBg"]   ?: @"#F3E9DA", 1.0);
    NSColor *ink      = colorFromHex(pal[@"ink"]      ?: @"#252221", 1.0);
    NSColor *accent   = colorFromHex(pal[@"accent"]   ?: @"#E87C6A", 1.0);
    // Palette-adaptive border & muted colors (harmonious for both warm beige and cool sky-blue themes!)
    NSColor *border   = [cardBg blendedColorWithFraction:0.14 ofColor:ink] ?: colorFromHex(@"#D4DFEA", 1.0);
    NSColor *muted    = [ink blendedColorWithFraction:0.42 ofColor:canvasBg] ?: colorFromHex(@"#6B7785", 1.0);
    self.mutedColor = muted;
    self.accentColor = accent;

    CGFloat W = 540, H = 640;
    if (self.window) { [self.window orderOut:nil]; self.window = nil; }
    [self.animViews removeAllObjects]; [self.animFrames removeAllObjects]; [self.animDurations removeAllObjects];
    NSRect frame = NSMakeRect(0, 0, W + 190, H);
    self.window = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable)
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = [NSString stringWithFormat:@"%@ · 鼠标指针皮肤", skin[@"name"]];
    self.window.backgroundColor = canvasBg;
    [self.window center];

    NSView *container = self.window.contentView;
    self.sidebar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 190, H)];
    [container addSubview:self.sidebar];
    [self buildSidebar];
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(190, 0, W, H)];
    [container addSubview:root];
    root.wantsLayer = YES;
    root.layer.backgroundColor = canvasBg.CGColor;

    NSString *svgDir = [self.manager.skinDir stringByAppendingPathComponent:@"svg"];

    // 1. Header hero section (top)
    NSImageView *hero = [[NSImageView alloc] initWithFrame:NSMakeRect(26, H - 118, 92, 92)];
    hero.image = renderSVGToNSImage([svgDir stringByAppendingPathComponent:@"01_arrow.svg"], 92);
    hero.imageScaling = NSImageScaleProportionallyUpOrDown;
    [root addSubview:hero];

    NSTextField *title = [NSTextField labelWithString:skin[@"name"]];
    title.frame = NSMakeRect(132, H - 64, 240, 32);
    title.font = [NSFont systemFontOfSize:24 weight:NSFontWeightBold];
    title.textColor = ink;
    [root addSubview:title];

    NSTextField *sub = [NSTextField labelWithString:skin[@"subtitle"] ?: @""];
    sub.frame = NSMakeRect(132, H - 88, 384, 20);
    sub.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightRegular];
    sub.textColor = accent;
    [root addSubview:sub];

    NSString *initialStatus = @"状态：未启用（点击下方按钮一键切换）";
    NSColor *initialColor = muted;
    NSDictionary *st = [self.manager readSavedState];
    if ([st[@"active"] boolValue]) {
        if ([st[@"skinId"] isEqualToString:skin[@"id"]]) {
            initialStatus = [NSString stringWithFormat:@"状态：已启用 ✓（%@ · %ld pt）", skin[@"name"], (long)[st[@"size"] integerValue]];
            initialColor = [NSColor colorWithSRGBRed:0.15 green:0.56 blue:0.34 alpha:1.0];
        } else if ([st[@"skinName"] length] > 0) {
            initialStatus = [NSString stringWithFormat:@"状态：此前启用「%@」", st[@"skinName"]];
        }
    }
    self.statusLabel = [NSTextField labelWithString:initialStatus];
    self.statusLabel.frame = NSMakeRect(132, H - 112, 388, 18);
    self.statusLabel.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    self.statusLabel.textColor = initialColor;
    [root addSubview:self.statusLabel];

    // 2. 15-Cursor Preview Grid Card
    CardView *gridCard = [[CardView alloc] initWithFrame:NSMakeRect(24, 202, W - 48, 304)];
    gridCard.fillColor = cardBg;
    gridCard.borderColor = border;
    gridCard.radius = 16;
    [root addSubview:gridCard];

    NSArray *cursors = skin[@"cursors"];
    NSInteger cols = 5, rows = 3;
    CGFloat padX = 12, padY = 12;
    CGFloat cellW = (gridCard.bounds.size.width - padX * 2) / cols;
    CGFloat cellH = (gridCard.bounds.size.height - padY * 2) / rows;

    for (NSInteger i = 0; i < (NSInteger)cursors.count && i < 15; i++) {
        NSDictionary *c = cursors[i];
        NSInteger r = i / cols;
        NSInteger col = i % cols;
        CGFloat cx = padX + col * cellW;
        CGFloat cy = gridCard.bounds.size.height - padY - (r + 1) * cellH;

        NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(cx + (cellW - 56) / 2, cy + 28, 56, 56)];
        NSString *svgPath = [svgDir stringByAppendingPathComponent:[c[@"file"] stringByAppendingString:@".svg"]];
        iv.image = renderSVGToNSImage(svgPath, 56);
        iv.imageScaling = NSImageScaleProportionallyUpOrDown;
        [gridCard addSubview:iv];

        NSArray *frames = c[@"frames"];
        if (frames.count > 1) {
            NSMutableArray *imgs = [NSMutableArray array];
            for (NSString *fr in frames) {
                NSImage *fi = renderSVGToNSImage([svgDir stringByAppendingPathComponent:[fr stringByAppendingString:@".svg"]], 56);
                if (fi) [imgs addObject:fi];
            }
            self.animViews[c[@"id"]] = iv;
            self.animFrames[c[@"id"]] = imgs;
            self.animDurations[c[@"id"]] = @([c[@"frameDurationMs"] doubleValue] / 1000.0);
        }

        NSTextField *lbl = [NSTextField labelWithString:c[@"label"]];
        lbl.frame = NSMakeRect(cx, cy + 8, cellW, 16);
        lbl.alignment = NSTextAlignmentCenter;
        lbl.font = [NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
        lbl.textColor = ink;
        [gridCard addSubview:lbl];
    }

    // 3. Size Adjustment Card
    CardView *sizeCard = [[CardView alloc] initWithFrame:NSMakeRect(24, 114, W - 48, 76)];
    sizeCard.fillColor = cardBg;
    sizeCard.borderColor = border;
    sizeCard.radius = 14;
    [root addSubview:sizeCard];

    self.sizeLabel = [NSTextField labelWithString:[NSString stringWithFormat:@"指针尺寸：%ld pt（支持实时无损缩放）", (long)self.currentSize]];
    self.sizeLabel.frame = NSMakeRect(16, 44, 300, 18);
    self.sizeLabel.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightSemibold];
    self.sizeLabel.textColor = ink;
    [sizeCard addSubview:self.sizeLabel];

    self.sizeSlider = [NSSlider sliderWithValue:self.currentSize minValue:28 maxValue:64 target:self action:@selector(onSizeChanged:)];
    self.sizeSlider.frame = NSMakeRect(14, 14, 240, 24);
    self.sizeSlider.continuous = YES;
    [sizeCard addSubview:self.sizeSlider];

    NSArray *presets = @[@{@"t": @"32", @"v": @32}, @{@"t": @"40", @"v": @40}, @{@"t": @"48", @"v": @48}, @{@"t": @"56", @"v": @56}];
    for (NSInteger p = 0; p < (NSInteger)presets.count; p++) {
        NSButton *pb = [NSButton buttonWithTitle:presets[p][@"t"] target:self action:@selector(onPresetClicked:)];
        pb.tag = [presets[p][@"v"] integerValue];
        pb.bezelStyle = NSBezelStyleRounded;
        pb.frame = NSMakeRect(268 + p * 54, 13, 50, 26);
        [sizeCard addSubview:pb];
    }

    // 4. Primary Action Buttons
    self.enableBtn = [NSButton buttonWithTitle:@"启用皮肤" target:self action:@selector(onEnableClicked:)];
    self.enableBtn.frame = NSMakeRect(24, 52, 236, 46);
    self.enableBtn.bezelStyle = NSBezelStyleRounded;
    self.enableBtn.wantsLayer = YES;
    self.enableBtn.layer.backgroundColor = accent.CGColor;
    self.enableBtn.layer.cornerRadius = 12;
    self.enableBtn.bordered = NO;
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = NSTextAlignmentCenter;
    self.enableBtn.attributedTitle = [[NSAttributedString alloc] initWithString:@"启用皮肤"
        attributes:@{
            NSForegroundColorAttributeName: [NSColor whiteColor],
            NSFontAttributeName: [NSFont systemFontOfSize:15 weight:NSFontWeightBold],
            NSParagraphStyleAttributeName: ps
        }];
    [root addSubview:self.enableBtn];

    self.restoreBtn = [NSButton buttonWithTitle:@"还原启用前的指针" target:self action:@selector(onRestoreClicked:)];
    self.restoreBtn.frame = NSMakeRect(274, 52, 242, 46);
    self.restoreBtn.bezelStyle = NSBezelStyleRounded;
    self.restoreBtn.wantsLayer = YES;
    self.restoreBtn.layer.backgroundColor = cardBg.CGColor;
    self.restoreBtn.layer.borderColor = border.CGColor;
    self.restoreBtn.layer.borderWidth = 1.2;
    self.restoreBtn.layer.cornerRadius = 12;
    self.restoreBtn.bordered = NO;
    self.restoreBtn.attributedTitle = [[NSAttributedString alloc] initWithString:@"还原启用前的指针"
        attributes:@{
            NSForegroundColorAttributeName: ink,
            NSFontAttributeName: [NSFont systemFontOfSize:14 weight:NSFontWeightSemibold],
            NSParagraphStyleAttributeName: ps
        }];
    [root addSubview:self.restoreBtn];

    // 5. Footer: Launch at login + friendly note
    self.loginCheck = [NSButton checkboxWithTitle:@"开机自动保持此皮肤" target:self action:@selector(onLoginToggle:)];
    self.loginCheck.frame = NSMakeRect(26, 18, 175, 22);
    self.loginCheck.state = [self.manager isLaunchAgentInstalled] ? NSControlStateValueOn : NSControlStateValueOff;
    [root addSubview:self.loginCheck];

    NSTextField *tip = [NSTextField labelWithString:@"提示：请在 系统设置→辅助功能→指针 中保持默认外观"];
    tip.frame = NSMakeRect(204, 20, 314, 18);
    tip.alignment = NSTextAlignmentRight;
    tip.font = [NSFont systemFontOfSize:11];
    tip.textColor = muted;
    [root addSubview:tip];

    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)buildSidebar {
    for (NSView *view in [self.sidebar.subviews copy]) [view removeFromSuperview];
    self.sidebar.wantsLayer = YES;
    self.sidebar.layer.backgroundColor = [NSColor colorWithWhite:0.94 alpha:1].CGColor;
    NSTextField *heading = [NSTextField labelWithString:@"皮肤"];
    heading.frame = NSMakeRect(14, 600, 160, 24); heading.font = [NSFont boldSystemFontOfSize:17]; [self.sidebar addSubview:heading];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 100, 190, 490)];
    scroll.hasVerticalScroller = YES; scroll.drawsBackground = NO;
    CGFloat height = MAX(490, self.skins.count * 68);
    NSView *list = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 180, height)];
    NSString *activeID = [self.manager readSavedState][@"skinId"];
    for (NSUInteger i = 0; i < self.skins.count; i++) {
        NSDictionary *item = self.skins[i], *skin = item[@"skin"];
        CGFloat y = height - (i + 1) * 68;
        NSString *badge = [skin[@"id"] isEqual:activeID] ? @" · 已启用" : @"";
        NSString *title = [NSString stringWithFormat:@"%@\n%@%@%@", skin[@"name"], [item[@"imported"] boolValue] ? @"已导入" : @"内置", badge, i == self.selectedSkin ? @" · 选中" : @""];
        NSButton *button = [NSButton buttonWithTitle:title target:self action:@selector(selectSkin:)];
        button.frame = NSMakeRect(6,y,174,64); button.tag = i; button.bezelStyle = NSBezelStyleRounded;
        button.image = renderSVGToNSImage([item[@"path"] stringByAppendingPathComponent:@"svg/01_arrow.svg"],40);
        button.imagePosition = NSImageLeft; button.font = [NSFont systemFontOfSize:11];
        [list addSubview:button];
    }
    scroll.documentView = list; [self.sidebar addSubview:scroll];
    NSButton *add = [NSButton buttonWithTitle:@"+ 导入皮肤文件夹…" target:self action:@selector(importSkin:)]; add.frame = NSMakeRect(8,52,174,32); [self.sidebar addSubview:add];
    NSButton *remove = [NSButton buttonWithTitle:@"移除已导入皮肤" target:self action:@selector(removeSkin:)]; remove.frame = NSMakeRect(8,16,174,30); remove.enabled = [self.skins[self.selectedSkin][@"imported"] boolValue]; [self.sidebar addSubview:remove];
}
- (void)selectSkin:(NSButton *)sender {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyNow) object:nil];
    self.selectedSkin = sender.tag;
    self.manager = [[SkinManager alloc] initWithSkinDir:self.skins[self.selectedSkin][@"path"]];
    [self buildWindow];
}
- (void)importSkin:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel]; panel.canChooseDirectories = YES; panel.canChooseFiles = NO; panel.allowsMultipleSelection = NO;
    if ([panel runModal] != NSModalResponseOK) return;
    NSString *source = panel.URL.path; NSDictionary *skin = loadSkinAtPath(source);
    NSString *sid = skin[@"id"];
    BOOL duplicate = NO; for (NSDictionary *item in self.skins) if ([item[@"skin"][@"id"] isEqual:sid]) duplicate = YES;
    if (!skin || duplicate) { NSAlert *a = [[NSAlert alloc] init]; a.messageText = duplicate ? @"皮肤 ID 已存在" : @"皮肤配置或 SVG 无效"; [a runModal]; return; }
    NSFileManager *fm = NSFileManager.defaultManager; NSError *error = nil;
    [fm createDirectoryAtPath:importedSkinsDir() withIntermediateDirectories:YES attributes:nil error:&error];
    NSString *destination = [importedSkinsDir() stringByAppendingPathComponent:sid];
    if (error || ![fm copyItemAtPath:source toPath:destination error:&error]) { NSAlert *a = [[NSAlert alloc] init]; a.messageText = @"导入失败"; a.informativeText = error.localizedDescription ?: @""; [a runModal]; return; }
    self.skins = discoverSkins(YES);
    for (NSUInteger i = 0; i < self.skins.count; i++) if ([self.skins[i][@"skin"][@"id"] isEqual:sid]) { self.selectedSkin = i; break; }
    self.manager = [[SkinManager alloc] initWithSkinDir:self.skins[self.selectedSkin][@"path"]]; [self buildWindow];
}
- (void)removeSkin:(id)sender {
    NSDictionary *item = self.skins[self.selectedSkin];
    if (![item[@"imported"] boolValue]) return;
    if (self.manager.isEnabled) { NSAlert *a = [[NSAlert alloc] init]; a.messageText = @"请先还原正在使用的皮肤"; [a runModal]; return; }
    NSError *error = nil;
    if (![NSFileManager.defaultManager removeItemAtPath:item[@"path"] error:&error]) { NSAlert *a = [[NSAlert alloc] init]; a.messageText = @"移除失败"; a.informativeText = error.localizedDescription ?: @""; [a runModal]; return; }
    self.skins = discoverSkins(YES); self.selectedSkin = 0;
    self.manager = [[SkinManager alloc] initWithSkinDir:self.skins[0][@"path"]]; [self buildWindow];
}

- (void)applyNow {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyNow) object:nil];
    NSInteger n = [self.manager changeCursorsAtSize:self.currentSize restore:NO];
    if (n > 0) {
        [[NSUserDefaults standardUserDefaults] setInteger:self.currentSize forKey:@"cursorLogicalSize"];
        if (self.loginCheck.state == NSControlStateValueOn)
            [self.manager setLaunchAtLogin:YES logicalSize:self.currentSize];
        [[NSCursor arrowCursor] set];
    }
    self.statusLabel.stringValue = self.manager.lastStatus;
    self.statusLabel.textColor = n > 0 ? self.accentColor : colorFromHex(@"#E05A4E", 1.0);
    [self buildSidebar];
}

- (void)onEnableClicked:(id)sender {
    [self applyNow];
}

- (void)onRestoreClicked:(id)sender {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyNow) object:nil];
    NSInteger n = [self.manager changeCursorsAtSize:0 restore:YES];
    if (n >= 0) [[NSCursor arrowCursor] set];
    self.loginCheck.state = [self.manager isLaunchAgentInstalled] ? NSControlStateValueOn : NSControlStateValueOff;
    self.statusLabel.stringValue = self.manager.lastStatus;
    self.statusLabel.textColor = n >= 0 ? self.mutedColor : colorFromHex(@"#E05A4E", 1.0);
    [self buildSidebar];
}

- (void)onSizeChanged:(NSSlider *)slider {
    self.currentSize = (NSInteger)round(slider.doubleValue);
    self.sizeLabel.stringValue = [NSString stringWithFormat:@"指针尺寸：%ld pt（支持实时无损缩放）", (long)self.currentSize];
    if (self.manager.isEnabled) {
        // Debounce live SVG re-rendering to 120ms so slider drag stays silky smooth
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyNow) object:nil];
        [self performSelector:@selector(applyNow) withObject:nil afterDelay:0.12];
    }
}

- (void)onPresetClicked:(NSButton *)btn {
    self.currentSize = btn.tag;
    self.sizeSlider.doubleValue = (double)self.currentSize;
    self.sizeLabel.stringValue = [NSString stringWithFormat:@"指针尺寸：%ld pt（支持实时无损缩放）", (long)self.currentSize];
    if (self.manager.isEnabled) {
        [self applyNow];
    }
}

- (void)onLoginToggle:(NSButton *)chk {
    BOOL enable = (chk.state == NSControlStateValueOn);
    if (enable && !self.manager.isEnabled) {
        chk.state = NSControlStateValueOff;
        self.statusLabel.stringValue = @"请先启用选中的皮肤";
        self.statusLabel.textColor = colorFromHex(@"#E05A4E", 1.0);
        return;
    }
    BOOL ok = [self.manager setLaunchAtLogin:enable logicalSize:self.currentSize];
    chk.state = [self.manager isLaunchAgentInstalled] ? NSControlStateValueOn : NSControlStateValueOff;
    if (!ok) {
        self.statusLabel.stringValue = enable ? @"开机自启配置写入失败，请检查权限后重试" : @"开机自启配置移除失败，请重试";
        self.statusLabel.textColor = colorFromHex(@"#E05A4E", 1.0);
    }
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (!loadPrivateAPIs()) {
            fprintf(stderr, "Failed to load CoreGraphics / CoreSVG APIs.\n");
            return 1;
        }
        // Headless CLI mode for LaunchAgent / scripting / self-test
        BOOL applyAndExit = NO;
        BOOL restoreAndExit = NO;
        BOOL selfTest = NO;
        NSInteger cliSize = 40;
        NSString *requestedSkin = nil; BOOL all = NO;
        for (int i = 1; i < argc; i++) {
            if (strcmp(argv[i], "--apply-and-exit") == 0) applyAndExit = YES;
            else if (strcmp(argv[i], "--restore-and-exit") == 0) restoreAndExit = YES;
            else if (strcmp(argv[i], "--self-test") == 0) selfTest = YES;
            else if (strcmp(argv[i], "--size") == 0 && i + 1 < argc) cliSize = atoi(argv[++i]);
            else if (strcmp(argv[i], "--skin") == 0 && i + 1 < argc) requestedSkin = [NSString stringWithUTF8String:argv[++i]];
            else if (strcmp(argv[i], "--all") == 0) all = YES;
            else { fprintf(stderr, "Unknown or incomplete argument: %s\n", argv[i]); return 2; }
        }
        if (applyAndExit + restoreAndExit + selfTest > 1 || cliSize < 28 || cliSize > 64 || (all && requestedSkin) || (all && !selfTest) || (applyAndExit && !requestedSkin)) {
            fprintf(stderr, "Choose one operation and a size between 28 and 64 pt.\n");
            return 2;
        }
        if (applyAndExit || restoreAndExit || selfTest) {
            NSArray *skins = discoverSkins(!selfTest);
            if (!skins.count) { fprintf(stderr, "No valid skins found\n"); return 2; }
            NSDictionary *selected = nil;
            if (requestedSkin) for (NSDictionary *item in skins) if ([item[@"skin"][@"id"] isEqual:requestedSkin]) { selected = item; break; }
            if (requestedSkin && !selected) { fprintf(stderr, "Skin not found: %s\n", requestedSkin.UTF8String); return 2; }
            if (selfTest) {
                NSArray *toTest = selected ? @[selected] : skins;
                for (NSDictionary *item in toTest) {
                SkinManager *mgr = [[SkinManager alloc] initWithSkinDir:item[@"path"]];
                NSInteger ok = 0;
                for (NSDictionary *cur in mgr.skin[@"cursors"]) {
                    NSArray *images = [mgr imagesForCursor:cur size:cliSize];
                    NSUInteger frames = MAX(1UL, [cur[@"frames"] count]);
                    if (images.count != 2) return 3;
                    for (int scale = 1; scale <= 2; scale++) {
                        CGImageRef img = (__bridge CGImageRef)images[scale-1];
                        size_t px = cliSize*scale;
                        if (CGImageGetWidth(img) != px || CGImageGetHeight(img) != px*frames) return 3;
                        NSData *data = CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(img)));
                        size_t stride = CGImageGetBytesPerRow(img);
                        if (data.length < stride*px*frames || CGImageGetBitsPerPixel(img) != 32) return 3;
                        NSMutableSet *distinct = [NSMutableSet set];
                        for (NSUInteger f = 0; f < frames; f++) {
                            NSData *frame = [data subdataWithRange:NSMakeRange(f*stride*px, stride*px)];
                            const uint8_t *pixels = frame.bytes;
                            BOOL visible = NO;
                            for (size_t y = 0; y < px && !visible; y++)
                                for (size_t x = 0; x < px; x++)
                                    if (pixels[y*stride + x*4 + 3]) { visible = YES; break; }
                            if (!visible) return 3;
                            [distinct addObject:frame];
                        }
                        if (frames > 1 && distinct.count < 2) return 3;
                    }
                    ok++;
                }
                printf("SELF-TEST OK: cursors=%ld slots=%ld size=%ldpt\n", (long)ok, (long)mgr.slotCount, (long)cliSize);
                if (ok != 15) return 3;
                }
                return 0;
            }
            SkinManager *mgr = [[SkinManager alloc] initWithSkinDir:(selected ?: skins[0])[@"path"]];
            NSInteger n = [mgr changeCursorsAtSize:cliSize restore:restoreAndExit];
            fprintf(stderr, "%s\n", mgr.lastStatus.UTF8String);
            return (restoreAndExit ? n >= 0 : n > 0 && n == mgr.slotCount) ? 0 : 4;
        }

        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        AppDelegate *del = [[AppDelegate alloc] init];
        [NSApp setDelegate:del];
        [NSApp run];
    }
    return 0;
}
