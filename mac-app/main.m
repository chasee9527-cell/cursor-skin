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

// --- Native macOS system cursor fallback builders (used when resetting to OS default) ---
static NSArray<NSString *> *coreGraphicsCursorNames(void) {
    return @[
        @"com.apple.coregraphics.ArrowS",
        @"com.apple.coregraphics.Arrow",
        @"com.apple.coregraphics.IBeamS",
        @"com.apple.coregraphics.IBeam",
        @"com.apple.coregraphics.IBeamXOR",
        @"com.apple.coregraphics.Move",
        @"com.apple.coregraphics.ArrowCtx",
        @"com.apple.coregraphics.Wait",
    ];
}

static BOOL looksLikeSystemDefaultSnapshot(NSString *name, NSDictionary *snap) {
    NSDictionary *key = [snap[@"key"] isKindOfClass:NSDictionary.class] ? snap[@"key"] : nil;
    if (!key) return NO;
    double w = [key[@"w"] doubleValue], h = [key[@"h"] doubleValue];
    NSUInteger fc = [key[@"fc"] unsignedIntegerValue];
    if ([name hasPrefix:@"com.apple.coregraphics.Arrow"] && ![name isEqualToString:@"com.apple.coregraphics.ArrowCtx"]) {
        return w > 0 && w <= 26 && h > 0 && h <= 26 && fc == 1;
    }
    if ([name hasPrefix:@"com.apple.coregraphics.IBeam"]) {
        return w > 0 && w <= 26 && h > 0 && h <= 26 && fc == 1;
    }
    if ([name isEqualToString:@"com.apple.coregraphics.Move"]) {
        return w > 0 && w <= 26 && h > 0 && h <= 26 && fc == 1;
    }
    if ([name isEqualToString:@"com.apple.coregraphics.ArrowCtx"]) {
        return w > 0 && w <= 32 && h > 0 && h <= 44 && fabs(w - h) >= 4 && fc == 1;
    }
    if ([name isEqualToString:@"com.apple.coregraphics.Wait"]) {
        return w > 0 && w <= 26 && h > 0 && h <= 26;
    }
    return NO;
}

static BOOL registerAppleSystemPDFCursor(CGSConnectionID cid, NSString *macId, NSString *folderName) {
    NSString *base = [@"/System/Library/Frameworks/ApplicationServices.framework/Frameworks/HIServices.framework/Resources/cursors"
                      stringByAppendingPathComponent:folderName];
    NSString *pdfPath = [base stringByAppendingPathComponent:@"cursor.pdf"];
    NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[base stringByAppendingPathComponent:@"info.plist"]];
    if (!info) return NO;
    NSURL *pdfURL = [NSURL fileURLWithPath:pdfPath];
    CGPDFDocumentRef doc = CGPDFDocumentCreateWithURL((__bridge CFURLRef)pdfURL);
    if (!doc) return NO;
    CGPDFPageRef page = CGPDFDocumentGetPage(doc, 1);
    if (!page) { CGPDFDocumentRelease(doc); return NO; }
    CGRect box = CGPDFPageGetBoxRect(page, kCGPDFMediaBox);
    NSUInteger frames = MAX(1UL, [info[@"frames"] unsignedIntegerValue]);
    CGFloat delay = [info[@"delay"] doubleValue];
    CGPoint hs = CGPointMake([info[@"hotx"] doubleValue], [info[@"hoty"] doubleValue]);
    CGFloat ptW = round(box.size.width), ptH = round(box.size.height / (CGFloat)frames);
    if (ptW <= 0 || ptH <= 0) { CGPDFDocumentRelease(doc); return NO; }

    CGImageRef imgs[2] = { NULL, NULL };
    for (int s = 1; s <= 2; s++) {
        size_t pxW = (size_t)round(ptW * s), pxH = (size_t)round(ptH * frames * s);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, pxW, pxH, 8, pxW * 4, cs,
            (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs);
        if (!ctx) continue;
        CGContextSetAllowsAntialiasing(ctx, true);
        CGContextSetShouldAntialias(ctx, true);
        CGContextClearRect(ctx, CGRectMake(0, 0, pxW, pxH));
        CGContextScaleCTM(ctx, (CGFloat)pxW / box.size.width, (CGFloat)pxH / box.size.height);
        CGContextDrawPDFPage(ctx, page);
        imgs[s - 1] = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);
    }
    CGPDFDocumentRelease(doc);
    if (!imgs[0] || !imgs[1]) {
        if (imgs[0]) CGImageRelease(imgs[0]);
        if (imgs[1]) CGImageRelease(imgs[1]);
        return NO;
    }
    const void *ptrs[2] = { imgs[0], imgs[1] };
    CFArrayRef arr = CFArrayCreate(NULL, ptrs, 2, &kCFTypeArrayCallBacks);
    int seed = 0;
    CGError err = pRegCursor(cid, macId.UTF8String, true, true, CGSizeMake(ptW, ptH), hs,
                             frames, frames > 1 ? delay : 0.0, arr, &seed);
    CFRelease(arr);
    CGImageRelease(imgs[0]);
    CGImageRelease(imgs[1]);
    return (err == kCGErrorSuccess);
}

static CGImageRef createNativeArrowImage(NSInteger pxSize) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, pxSize, pxSize, 8, pxSize * 4, cs,
        (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return NULL;
    CGContextSetAllowsAntialiasing(ctx, true);
    CGContextSetShouldAntialias(ctx, true);
    CGContextClearRect(ctx, CGRectMake(0, 0, pxSize, pxSize));
    CGFloat sc = (CGFloat)pxSize / 24.0;
    CGContextTranslateCTM(ctx, 0, pxSize);
    CGContextScaleCTM(ctx, sc, -sc);

    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, 4.0, 4.0);
    CGPathAddLineToPoint(path, NULL, 4.0, 20.0);
    CGPathAddLineToPoint(path, NULL, 8.2, 15.8);
    CGPathAddLineToPoint(path, NULL, 11.2, 21.8);
    CGPathAddLineToPoint(path, NULL, 13.7, 20.5);
    CGPathAddLineToPoint(path, NULL, 10.7, 14.7);
    CGPathAddLineToPoint(path, NULL, 16.0, 14.7);
    CGPathCloseSubpath(path);

    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, -0.7 * sc), 1.4 * sc,
        [NSColor colorWithWhite:0 alpha:0.35].CGColor);
    CGContextAddPath(ctx, path);
    CGContextSetRGBStrokeColor(ctx, 1, 1, 1, 1);
    CGContextSetLineWidth(ctx, 2.2);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);

    CGContextAddPath(ctx, path);
    CGContextSetRGBFillColor(ctx, 0.05, 0.05, 0.06, 1);
    CGContextFillPath(ctx);
    CGPathRelease(path);

    CGImageRef img = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return img;
}

static CGImageRef createNativeWaitStripImage(NSInteger pxSize) {
    NSInteger frames = 8;
    NSInteger totalH = pxSize * frames;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, pxSize, totalH, 8, pxSize * 4, cs,
        (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return NULL;
    CGContextSetAllowsAntialiasing(ctx, true);
    CGContextSetShouldAntialias(ctx, true);
    CGContextClearRect(ctx, CGRectMake(0, 0, pxSize, totalH));
    CGFloat sc = (CGFloat)pxSize / 24.0;
    const CGFloat colors[6][3] = {
        {0.25, 0.68, 0.98}, {0.36, 0.84, 0.45}, {0.99, 0.84, 0.24},
        {0.99, 0.56, 0.24}, {0.95, 0.34, 0.42}, {0.68, 0.44, 0.96},
    };
    for (NSInteger f = 0; f < frames; f++) {
        CGFloat yOff = (CGFloat)(frames - 1 - f) * (CGFloat)pxSize;
        CGFloat cx = 12.0 * sc, cy = yOff + 12.0 * sc, r = 8.2 * sc;
        CGFloat rot = (CGFloat)f * (M_PI * 2.0 / frames);
        for (int s = 0; s < 6; s++) {
            CGFloat a0 = rot + s * (M_PI / 3.0), a1 = a0 + (M_PI / 3.0) + 0.02;
            CGContextBeginPath(ctx);
            CGContextMoveToPoint(ctx, cx, cy);
            CGContextAddArc(ctx, cx, cy, r, a0, a1, 0);
            CGContextClosePath(ctx);
            CGContextSetRGBFillColor(ctx, colors[s][0], colors[s][1], colors[s][2], 0.95);
            CGContextFillPath(ctx);
        }
        CGContextSetRGBStrokeColor(ctx, 1, 1, 1, 0.92);
        CGContextSetLineWidth(ctx, 1.2 * sc);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - r, cy - r, r * 2, r * 2));
    }
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return img;
}

static BOOL registerNativeFallbackCursor(CGSConnectionID cid, NSString *macId) {
    if ([macId hasPrefix:@"com.apple.coregraphics.IBeam"]) return registerAppleSystemPDFCursor(cid, macId, @"ibeamvertical");
    if ([macId isEqualToString:@"com.apple.coregraphics.Move"]) return registerAppleSystemPDFCursor(cid, macId, @"move");
    if ([macId isEqualToString:@"com.apple.coregraphics.ArrowCtx"]) return registerAppleSystemPDFCursor(cid, macId, @"contextualmenu");
    if ([macId hasPrefix:@"com.apple.coregraphics.Arrow"]) {
        CGImageRef i1 = createNativeArrowImage(24), i2 = createNativeArrowImage(48);
        if (!i1 || !i2) { if (i1) CGImageRelease(i1); if (i2) CGImageRelease(i2); return NO; }
        const void *ptrs[2] = { i1, i2 };
        CFArrayRef arr = CFArrayCreate(NULL, ptrs, 2, &kCFTypeArrayCallBacks);
        int seed = 0;
        CGError err = pRegCursor(cid, macId.UTF8String, true, true, CGSizeMake(24, 24), CGPointMake(4, 4), 1, 0.0, arr, &seed);
        CFRelease(arr); CGImageRelease(i1); CGImageRelease(i2);
        return (err == kCGErrorSuccess);
    }
    if ([macId isEqualToString:@"com.apple.coregraphics.Wait"]) {
        CGImageRef i1 = createNativeWaitStripImage(24), i2 = createNativeWaitStripImage(48);
        if (!i1 || !i2) { if (i1) CGImageRelease(i1); if (i2) CGImageRelease(i2); return NO; }
        const void *ptrs[2] = { i1, i2 };
        CFArrayRef arr = CFArrayCreate(NULL, ptrs, 2, &kCFTypeArrayCallBacks);
        int seed = 0;
        CGError err = pRegCursor(cid, macId.UTF8String, true, true, CGSizeMake(24, 24), CGPointMake(12, 12), 8, 0.06, arr, &seed);
        CFRelease(arr); CGImageRelease(i1); CGImageRelease(i2);
        return (err == kCGErrorSuccess);
    }
    return NO;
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

- (NSString *)systemDefaultsPath {
    return [[self appSupportDir] stringByAppendingPathComponent:@"system-defaults.plist"];
}

- (void)captureSystemDefaultsIfNeeded:(CGSConnectionID)cid {
    NSString *path = [self systemDefaultsPath];
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) return;
    NSDictionary *arrow = readCursor(cid, @"com.apple.coregraphics.Arrow", YES);
    if (!looksLikeSystemDefaultSnapshot(@"com.apple.coregraphics.Arrow", arrow)) return;
    NSMutableDictionary *defaults = [NSMutableDictionary dictionary];
    for (NSString *name in coreGraphicsCursorNames()) {
        NSDictionary *snap = [name isEqualToString:@"com.apple.coregraphics.Arrow"] ? arrow : readCursor(cid, name, YES);
        if (snap && looksLikeSystemDefaultSnapshot(name, snap)) defaults[name] = snap;
    }
    if (defaults.count > 0) {
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:defaults
            format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
        [data writeToFile:path options:NSDataWritingAtomic error:nil];
    }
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
    [self captureSystemDefaultsIfNeeded:cid];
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

- (BOOL)resetToSystemDefaults:(NSArray<NSDictionary *> *)allSkins {
    self.lastStatus = @"无法连接图形会话";
    CGSConnectionID cid = pMainCid();
    if (!cid) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:self.appSupportDir withIntermediateDirectories:YES attributes:nil error:nil]) return NO;
    NSString *lock = [self.appSupportDir stringByAppendingPathComponent:@"cursor.lock"];
    int fd = open(lock.fileSystemRepresentation, O_CREAT|O_RDWR|O_CLOEXEC, 0600);
    if (fd < 0) return NO;
    BOOL ok = NO;
    if (flock(fd, LOCK_EX) == 0) {
        NSDictionary *savedJournal = [NSDictionary dictionaryWithContentsOfFile:self.journalPath];
        NSDictionary *journalEntries = ([savedJournal[@"session"] isEqual:loginSession()] && [savedJournal[@"entries"] isKindOfClass:NSDictionary.class])
            ? savedJournal[@"entries"] : @{};
        NSDictionary *sysDefaults = [NSDictionary dictionaryWithContentsOfFile:self.systemDefaultsPath];

        // 1. Unregister numeric com.apple.cursor.* slots so WindowServer immediately falls back to built-in macOS cursors
        NSMutableSet<NSString *> *numericSlots = [NSMutableSet set];
        for (int i = 0; i <= 45; i++) [numericSlots addObject:[NSString stringWithFormat:@"com.apple.cursor.%d", i]];
        for (NSDictionary *item in allSkins) {
            for (NSDictionary *cur in item[@"skin"][@"cursors"]) {
                for (NSString *mid in cur[@"macIds"]) {
                    if (![mid hasPrefix:@"com.apple.coregraphics."]) [numericSlots addObject:mid];
                }
            }
        }
        for (NSString *name in numericSlots) {
            pRemCursor(cid, name.UTF8String, true);
        }

        // 2. Restore the 8 com.apple.coregraphics.* slots (*S before legacy Arrow/IBeam aliases)
        NSInteger coreOK = 0;
        for (NSString *name in coreGraphicsCursorNames()) {
            NSDictionary *snap = sysDefaults[name];
            if (!looksLikeSystemDefaultSnapshot(name, snap)) {
                NSDictionary *jBase = journalEntries[name][@"base"];
                snap = looksLikeSystemDefaultSnapshot(name, jBase) ? jBase : nil;
            }
            BOOL restoredOne = NO;
            if (snap) restoredOne = writeCursor(cid, name, snap, nil);
            if (!restoredOne) restoredOne = registerNativeFallbackCursor(cid, name);
            if (restoredOne) coreOK++;
        }

        BOOL agentRemoved = [self setLaunchAtLogin:NO logicalSize:0];
        [self persistEntries:@{} size:0 legacy:NO];
        self.isEnabled = NO;
        if (!agentRemoved || [self isLaunchAgentInstalled]) {
            self.lastStatus = @"已还原默认指针，但登录启动项移除失败，请重试";
            ok = NO;
        } else if (coreOK == (NSInteger)coreGraphicsCursorNames().count) {
            self.lastStatus = @"已还原为 macOS 默认指针";
            ok = YES;
        } else {
            self.lastStatus = [NSString stringWithFormat:@"已还原默认指针（核心槽 %ld/8）", (long)coreOK];
            ok = (coreOK > 0);
        }
    }
    close(fd);
    return ok;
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

// --- Helper: find Arrow cursor SVG path from manifest ---
static NSString *arrowSVGPathForSkin(NSDictionary *skin, NSString *skinDir) {
    NSArray *cursors = skin[@"cursors"];
    NSDictionary *arrow = nil;
    for (NSDictionary *c in cursors) {
        if ([c[@"winSlot"] isEqualToString:@"Arrow"]) { arrow = c; break; }
    }
    if (!arrow && cursors.count > 0) arrow = cursors[0];
    NSString *stem = arrow[@"file"] ?: @"01_arrow";
    return [[skinDir stringByAppendingPathComponent:@"svg"] stringByAppendingPathComponent:[stem stringByAppendingPathExtension:@"svg"]];
}

// --- Custom rounded card view ---
@interface CardView : NSView
@property (nonatomic, strong) NSColor *fillColor;
@property (nonatomic, strong) NSColor *borderColor;
@property (nonatomic, assign) CGFloat borderWidth;
@property (nonatomic, assign) CGFloat radius;
@end

@implementation CardView
- (instancetype)initWithFrame:(NSRect)frameRect {
    if ((self = [super initWithFrame:frameRect])) {
        _borderWidth = 1.0;
    }
    return self;
}
- (void)drawRect:(NSRect)dirtyRect {
    CGFloat inset = MAX(0.5, self.borderWidth * 0.5);
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, inset, inset)
                                                      xRadius:self.radius yRadius:self.radius];
    if (self.fillColor) {
        [self.fillColor setFill];
        [p fill];
    }
    if (self.borderColor && self.borderWidth > 0) {
        [self.borderColor setStroke];
        p.lineWidth = self.borderWidth;
        [p stroke];
    }
}
@end

// --- Flat rounded button with smooth hover & press feedback ---
@interface PillButton : NSControl
@property (nonatomic, copy) NSString *label;
@property (nonatomic, strong) NSFont *labelFont;
@property (nonatomic, strong) NSColor *fillColor;
@property (nonatomic, strong) NSColor *hoverFillColor;
@property (nonatomic, strong) NSColor *textColor;
@property (nonatomic, strong) NSColor *borderColor;
@property (nonatomic, assign) CGFloat radius;
@property (nonatomic, assign) BOOL hovered;
@property (nonatomic, assign) BOOL pressed;
@property (nonatomic, strong) NSTrackingArea *tracking;
@end

@implementation PillButton
- (instancetype)initWithFrame:(NSRect)frameRect {
    if ((self = [super initWithFrame:frameRect])) {
        _radius = 10.0;
        _labelFont = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
        self.enabled = YES;
    }
    return self;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.tracking) [self removeTrackingArea:self.tracking];
    self.tracking = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                 options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect)
                                                   owner:self userInfo:nil];
    [self addTrackingArea:self.tracking];
}
- (void)mouseEntered:(NSEvent *)event { self.hovered = YES; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)event  { self.hovered = NO; self.pressed = NO; [self setNeedsDisplay:YES]; }
- (void)mouseDown:(NSEvent *)event {
    if (!self.enabled) return;
    self.pressed = YES;
    [self setNeedsDisplay:YES];
}
- (void)mouseUp:(NSEvent *)event {
    if (!self.enabled) return;
    BOOL inside = NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds);
    self.pressed = NO;
    [self setNeedsDisplay:YES];
    if (inside && self.target && self.action) {
        [self sendAction:self.action to:self.target];
    }
}
- (void)drawRect:(NSRect)dirtyRect {
    CGFloat alpha = self.enabled ? 1.0 : 0.42;
    NSColor *bg = self.fillColor ?: [NSColor clearColor];
    if (self.enabled) {
        if (self.pressed) bg = [bg blendedColorWithFraction:0.14 ofColor:[NSColor blackColor]] ?: bg;
        else if (self.hovered) bg = self.hoverFillColor ?: ([bg blendedColorWithFraction:0.08 ofColor:[NSColor blackColor]] ?: bg);
    }
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.75, 0.75)
                                                      xRadius:self.radius yRadius:self.radius];
    [[bg colorWithAlphaComponent:bg.alphaComponent * alpha] setFill];
    [p fill];
    if (self.borderColor) {
        [[self.borderColor colorWithAlphaComponent:self.borderColor.alphaComponent * alpha] setStroke];
        p.lineWidth = 1.0;
        [p stroke];
    }
    if (self.label.length) {
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.alignment = NSTextAlignmentCenter;
        ps.lineBreakMode = NSLineBreakByTruncatingTail;
        NSColor *fg = [(self.textColor ?: [NSColor labelColor]) colorWithAlphaComponent:alpha];
        NSDictionary *attrs = @{
            NSFontAttributeName: self.labelFont ?: [NSFont systemFontOfSize:13 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: fg,
            NSParagraphStyleAttributeName: ps
        };
        NSSize sz = [self.label sizeWithAttributes:attrs];
        NSRect r = NSMakeRect(6, floor((self.bounds.size.height - sz.height) * 0.5) - 0.5, self.bounds.size.width - 12, sz.height + 2);
        [self.label drawInRect:r withAttributes:attrs];
    }
}
@end

// --- Refined sidebar skin row card ---
@interface SkinRowView : NSControl
@property (nonatomic, copy) NSString *skinName;
@property (nonatomic, copy) NSString *sourceText;
@property (nonatomic, strong) NSImage *iconImage;
@property (nonatomic, strong) NSColor *accentColor;
@property (nonatomic, assign) BOOL isSelected;
@property (nonatomic, assign) BOOL isActiveSkin;
@property (nonatomic, assign) BOOL hovered;
@property (nonatomic, strong) NSTrackingArea *tracking;
@end

@implementation SkinRowView
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.tracking) [self removeTrackingArea:self.tracking];
    self.tracking = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                 options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect)
                                                   owner:self userInfo:nil];
    [self addTrackingArea:self.tracking];
}
- (void)mouseEntered:(NSEvent *)event { self.hovered = YES; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)event  { self.hovered = NO; [self setNeedsDisplay:YES]; }
- (void)mouseUp:(NSEvent *)event {
    if (NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds) && self.target && self.action) {
        [self sendAction:self.action to:self.target];
    }
}
- (void)drawRect:(NSRect)dirtyRect {
    NSRect card = NSInsetRect(self.bounds, 1.0, 1.0);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:card xRadius:12 yRadius:12];
    NSColor *accent = self.accentColor ?: colorFromHex(@"#30AFEC", 1.0);
    if (self.isSelected) {
        [[NSColor whiteColor] setFill];
        [path fill];
        [[accent colorWithAlphaComponent:0.85] setStroke];
        path.lineWidth = 1.5;
        [path stroke];
    } else if (self.hovered) {
        [[NSColor colorWithWhite:0.0 alpha:0.045] setFill];
        [path fill];
    }

    // Soft icon badge
    NSRect iconBox = NSMakeRect(10, floor((self.bounds.size.height - 42) * 0.5), 42, 42);
    NSBezierPath *ib = [NSBezierPath bezierPathWithRoundedRect:iconBox xRadius:10 yRadius:10];
    [(self.isSelected ? [accent colorWithAlphaComponent:0.10] : [NSColor colorWithWhite:1.0 alpha:0.85]) setFill];
    [ib fill];
    [[NSColor colorWithWhite:0.0 alpha:0.06] setStroke];
    ib.lineWidth = 0.8;
    [ib stroke];
    if (self.iconImage) {
        [self.iconImage drawInRect:NSInsetRect(iconBox, 4, 4) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
    }

    // Name + source label
    CGFloat textX = 60;
    CGFloat textW = self.bounds.size.width - textX - 10;
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineBreakMode = NSLineBreakByTruncatingTail;

    NSDictionary *nameAttrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:13.5 weight:(self.isSelected ? NSFontWeightSemibold : NSFontWeightMedium)],
        NSForegroundColorAttributeName: colorFromHex(@"#1F2329", 1.0),
        NSParagraphStyleAttributeName: ps
    };
    [self.skinName drawInRect:NSMakeRect(textX, 33, textW, 19) withAttributes:nameAttrs];

    if (self.isActiveSkin) {
        NSColor *green = colorFromHex(@"#1C8A57", 1.0);
        NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(textX, 16, 7, 7)];
        [green setFill];
        [dot fill];
        NSDictionary *subAttrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:11 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: green,
            NSParagraphStyleAttributeName: ps
        };
        NSString *sub = [NSString stringWithFormat:@"%@ · 使用中", self.sourceText ?: @"内置"];
        [sub drawInRect:NSMakeRect(textX + 11, 12, textW - 11, 15) withAttributes:subAttrs];
    } else {
        NSDictionary *subAttrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:11 weight:NSFontWeightRegular],
            NSForegroundColorAttributeName: colorFromHex(@"#7B838E", 1.0),
            NSParagraphStyleAttributeName: ps
        };
        [(self.sourceText ?: @"内置") drawInRect:NSMakeRect(textX, 12, textW, 15) withAttributes:subAttrs];
    }
}
@end

// --- Main App Controller ---
@interface AppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) SkinManager *manager;
@property (nonatomic, strong) NSView *sidebarView;
@property (nonatomic, strong) NSView *detailView;
@property (nonatomic, strong) NSTextField *statusLabel;
@property (nonatomic, strong) NSTextField *sizeValueLabel;
@property (nonatomic, strong) NSSlider *sizeSlider;
@property (nonatomic, strong) NSArray<PillButton *> *presetButtons;
@property (nonatomic, strong) PillButton *enableBtn;
@property (nonatomic, strong) NSButton *restoreBtn;
@property (nonatomic, strong) NSButton *loginCheck;
@property (nonatomic, strong) NSColor *mutedColor;
@property (nonatomic, strong) NSColor *accentColor;
@property (nonatomic, strong) NSColor *cardBgColor;
@property (nonatomic, strong) NSColor *borderColor;
@property (nonatomic, strong) NSColor *inkColor;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSImage *> *imageCache;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSImageView *> *animViews;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<NSImage *> *> *animFrames;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *animDurations;
@property (nonatomic, strong) NSArray<NSDictionary *> *skins;
@property (nonatomic, assign) NSInteger selectedSkin;
@property (nonatomic, assign) NSTimeInterval animStart;
@property (nonatomic, assign) NSInteger currentSize;
@end

@implementation AppDelegate

- (NSImage *)cachedSVGImage:(NSString *)svgPath size:(CGFloat)ptSize {
    if (!svgPath.length) return nil;
    NSString *key = [NSString stringWithFormat:@"%@@%.0f", svgPath, ptSize];
    NSImage *img = self.imageCache[key];
    if (!img) {
        img = renderSVGToNSImage(svgPath, ptSize);
        if (img) self.imageCache[key] = img;
    }
    return img;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.skins = discoverSkins(YES);
    if (!self.skins.count) {
        NSAlert *a = [[NSAlert alloc] init];
        a.messageText = @"未找到有效皮肤";
        [a runModal];
        [NSApp terminate:nil];
        return;
    }
    self.selectedSkin = 0;
    self.manager = [[SkinManager alloc] initWithSkinDir:self.skins[0][@"path"]];
    NSDictionary *saved = [self.manager readSavedState];
    NSString *activeID = [saved[@"active"] boolValue] ? saved[@"skinId"] : nil;
    for (NSUInteger i = 0; i < self.skins.count; i++) {
        if ([self.skins[i][@"skin"][@"id"] isEqual:activeID]) {
            self.selectedSkin = i;
            self.manager = [[SkinManager alloc] initWithSkinDir:self.skins[i][@"path"]];
            break;
        }
    }

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSInteger savedSz = [ud integerForKey:@"cursorLogicalSize"];
    if (self.manager.isEnabled) {
        NSInteger activeSize = [[self.manager readSavedState][@"size"] integerValue];
        if (activeSize >= 28 && activeSize <= 64) savedSz = activeSize;
    }
    self.currentSize = (savedSz >= 28 && savedSz <= 64) ? savedSz : ([self.manager.skin[@"defaultLogicalSize"] integerValue] ?: 40);
    self.imageCache = [NSMutableDictionary dictionary];
    self.animViews = [NSMutableDictionary dictionary];
    self.animFrames = [NSMutableDictionary dictionary];
    self.animDurations = [NSMutableDictionary dictionary];
    self.animStart = NSProcessInfo.processInfo.systemUptime;

    [self setupWindowOnce];
    [self refreshAll];

    // Smooth per-cursor live preview timer
    [NSTimer scheduledTimerWithTimeInterval:0.04 repeats:YES block:^(NSTimer * _Nonnull timer) {
        NSTimeInterval elapsed = NSProcessInfo.processInfo.systemUptime - self.animStart;
        for (NSString *cid in self.animViews) {
            NSArray<NSImage *> *frames = self.animFrames[cid];
            double dur = self.animDurations[cid].doubleValue;
            if (frames.count > 0 && dur > 0) {
                self.animViews[cid].image = frames[(NSUInteger)(elapsed / dur) % frames.count];
            }
        }
    }];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}

- (void)setupWindowOnce {
    CGFloat sideW = 220, mainW = 560, H = 648;
    NSRect frame = NSMakeRect(0, 0, sideW + mainW, H);
    self.window = [[NSWindow alloc] initWithContentRect:frame
                                              styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskFullSizeContentView)
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    self.window.title = @"CursorSkin · 指针皮肤中心";
    self.window.titleVisibility = NSWindowTitleHidden;
    self.window.titlebarAppearsTransparent = YES;
    self.window.movableByWindowBackground = YES;
    self.window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    [self.window center];

    NSView *container = self.window.contentView;
    container.wantsLayer = YES;

    self.sidebarView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, sideW, H)];
    self.sidebarView.wantsLayer = YES;
    self.sidebarView.layer.backgroundColor = colorFromHex(@"#F5F6F8", 1.0).CGColor;
    [container addSubview:self.sidebarView];

    NSView *divider = [[NSView alloc] initWithFrame:NSMakeRect(sideW, 0, 1, H)];
    divider.wantsLayer = YES;
    divider.layer.backgroundColor = [NSColor colorWithWhite:0.0 alpha:0.075].CGColor;
    [container addSubview:divider];

    self.detailView = [[NSView alloc] initWithFrame:NSMakeRect(sideW + 1, 0, mainW - 1, H)];
    self.detailView.wantsLayer = YES;
    [container addSubview:self.detailView];

    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)refreshAll {
    [self refreshSidebar];
    [self refreshDetailPanel];
}

- (void)refreshSidebar {
    for (NSView *view in [self.sidebarView.subviews copy]) [view removeFromSuperview];

    CGFloat sideW = self.sidebarView.bounds.size.width;
    CGFloat H = self.sidebarView.bounds.size.height;

    // Header below traffic lights
    NSTextField *brand = [NSTextField labelWithString:@"CursorSkin"];
    brand.frame = NSMakeRect(16, H - 64, 130, 22);
    brand.font = [NSFont systemFontOfSize:16 weight:NSFontWeightBold];
    brand.textColor = colorFromHex(@"#1F2329", 1.0);
    [self.sidebarView addSubview:brand];

    NSTextField *countLbl = [NSTextField labelWithString:[NSString stringWithFormat:@"%lu 套皮肤", (unsigned long)self.skins.count]];
    countLbl.frame = NSMakeRect(16, H - 82, 160, 16);
    countLbl.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightRegular];
    countLbl.textColor = colorFromHex(@"#7B838E", 1.0);
    [self.sidebarView addSubview:countLbl];

    // Skin list scroll area
    CGFloat listTop = H - 96;
    CGFloat listBottom = 94;
    CGFloat listH = listTop - listBottom;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, listBottom, sideW, listH)];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;

    CGFloat rowH = 62, gap = 6, padTop = 4;
    CGFloat contentH = MAX(listH, padTop + self.skins.count * (rowH + gap) + 8);
    NSView *listDoc = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, sideW, contentH)];

    NSDictionary *saved = [self.manager readSavedState];
    NSString *activeID = [saved[@"active"] boolValue] ? saved[@"skinId"] : nil;

    for (NSUInteger i = 0; i < self.skins.count; i++) {
        NSDictionary *item = self.skins[i];
        NSDictionary *skin = item[@"skin"];
        CGFloat y = contentH - padTop - (i + 1) * rowH - i * gap;
        SkinRowView *row = [[SkinRowView alloc] initWithFrame:NSMakeRect(10, y, sideW - 20, rowH)];
        row.tag = (NSInteger)i;
        row.target = self;
        row.action = @selector(selectSkin:);
        row.skinName = skin[@"name"] ?: skin[@"id"];
        row.sourceText = [item[@"imported"] boolValue] ? @"已导入" : @"内置";
        row.iconImage = [self cachedSVGImage:arrowSVGPathForSkin(skin, item[@"path"]) size:36];
        row.accentColor = colorFromHex(skin[@"palette"][@"accent"] ?: @"#30AFEC", 1.0);
        row.isSelected = ((NSInteger)i == self.selectedSkin);
        row.isActiveSkin = [skin[@"id"] isEqualToString:activeID];
        [listDoc addSubview:row];
    }
    scroll.documentView = listDoc;
    [listDoc scrollPoint:NSMakePoint(0, contentH)];
    [self.sidebarView addSubview:scroll];

    // Bottom footer actions with subtle divider
    NSView *sep = [[NSView alloc] initWithFrame:NSMakeRect(14, 86, sideW - 28, 1)];
    sep.wantsLayer = YES;
    sep.layer.backgroundColor = [NSColor colorWithWhite:0.0 alpha:0.06].CGColor;
    [self.sidebarView addSubview:sep];

    PillButton *addBtn = [[PillButton alloc] initWithFrame:NSMakeRect(14, 46, sideW - 28, 32)];
    addBtn.label = @"+ 导入皮肤文件夹…";
    addBtn.labelFont = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    addBtn.fillColor = [NSColor whiteColor];
    addBtn.hoverFillColor = colorFromHex(@"#EDF1F5", 1.0);
    addBtn.textColor = colorFromHex(@"#262B33", 1.0);
    addBtn.borderColor = [NSColor colorWithWhite:0.0 alpha:0.10];
    addBtn.radius = 9;
    addBtn.target = self;
    addBtn.action = @selector(importSkin:);
    [self.sidebarView addSubview:addBtn];

    BOOL canRemove = [self.skins[self.selectedSkin][@"imported"] boolValue];
    PillButton *remBtn = [[PillButton alloc] initWithFrame:NSMakeRect(14, 14, sideW - 28, 26)];
    remBtn.label = @"移除选中皮肤";
    remBtn.labelFont = [NSFont systemFontOfSize:11.5 weight:NSFontWeightRegular];
    remBtn.fillColor = [NSColor clearColor];
    remBtn.hoverFillColor = [NSColor colorWithSRGBRed:0.88 green:0.35 blue:0.30 alpha:0.10];
    remBtn.textColor = canRemove ? colorFromHex(@"#D04A3E", 1.0) : colorFromHex(@"#9AA1AC", 1.0);
    remBtn.radius = 8;
    remBtn.enabled = canRemove;
    remBtn.target = self;
    remBtn.action = @selector(removeSkin:);
    [self.sidebarView addSubview:remBtn];
}

- (void)refreshPresetStyles {
    for (PillButton *pb in self.presetButtons) {
        BOOL active = (pb.tag == self.currentSize);
        pb.fillColor = active ? self.accentColor : [NSColor whiteColor];
        pb.hoverFillColor = active ? nil : [self.cardBgColor blendedColorWithFraction:0.35 ofColor:[NSColor whiteColor]];
        pb.textColor = active ? [NSColor whiteColor] : self.inkColor;
        pb.borderColor = active ? nil : self.borderColor;
        [pb setNeedsDisplay:YES];
    }
}

- (void)refreshDetailPanel {
    for (NSView *view in [self.detailView.subviews copy]) [view removeFromSuperview];
    [self.animViews removeAllObjects];
    [self.animFrames removeAllObjects];
    [self.animDurations removeAllObjects];

    NSDictionary *skin = self.manager.skin;
    NSDictionary *pal = skin[@"palette"];
    NSColor *canvasBg = colorFromHex(pal[@"canvasBg"] ?: @"#FEFAF1", 1.0);
    NSColor *cardBg   = colorFromHex(pal[@"cardBg"]   ?: @"#F3E9DA", 1.0);
    NSColor *ink      = colorFromHex(pal[@"ink"]      ?: @"#252221", 1.0);
    NSColor *accent   = colorFromHex(pal[@"accent"]   ?: @"#E87C6A", 1.0);
    NSColor *border   = [cardBg blendedColorWithFraction:0.13 ofColor:ink] ?: colorFromHex(@"#D4DFEA", 1.0);
    NSColor *muted    = [ink blendedColorWithFraction:0.46 ofColor:canvasBg] ?: colorFromHex(@"#6B7785", 1.0);
    self.mutedColor = muted;
    self.accentColor = accent;
    self.cardBgColor = cardBg;
    self.borderColor = border;
    self.inkColor = ink;

    self.window.backgroundColor = canvasBg;
    self.detailView.layer.backgroundColor = canvasBg.CGColor;

    CGFloat W = self.detailView.bounds.size.width;
    CGFloat H = self.detailView.bounds.size.height;
    CGFloat pad = 26;
    NSString *svgDir = [self.manager.skinDir stringByAppendingPathComponent:@"svg"];

    // 1. Hero Header
    CardView *heroCard = [[CardView alloc] initWithFrame:NSMakeRect(pad, H - 116, 78, 78)];
    heroCard.fillColor = [NSColor whiteColor];
    heroCard.borderColor = border;
    heroCard.radius = 18;
    [self.detailView addSubview:heroCard];

    NSImageView *hero = [[NSImageView alloc] initWithFrame:NSMakeRect(8, 8, 62, 62)];
    hero.image = [self cachedSVGImage:arrowSVGPathForSkin(skin, self.manager.skinDir) size:62];
    hero.imageScaling = NSImageScaleProportionallyUpOrDown;
    [heroCard addSubview:hero];

    CGFloat infoX = pad + 94;
    CGFloat infoW = W - infoX - pad;

    NSTextField *title = [NSTextField labelWithString:skin[@"name"] ?: @""];
    title.frame = NSMakeRect(infoX, H - 68, infoW, 30);
    title.font = [NSFont systemFontOfSize:22 weight:NSFontWeightBold];
    title.textColor = ink;
    [self.detailView addSubview:title];

    NSTextField *sub = [NSTextField labelWithString:skin[@"subtitle"] ?: @""];
    sub.frame = NSMakeRect(infoX, H - 90, infoW, 18);
    sub.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightRegular];
    sub.textColor = accent;
    sub.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.detailView addSubview:sub];

    NSString *initialStatus = @"未启用 · 点击下方按钮一键应用到全系统";
    NSColor *initialColor = muted;
    NSDictionary *st = [self.manager readSavedState];
    if ([st[@"active"] boolValue]) {
        if ([st[@"skinId"] isEqualToString:skin[@"id"]]) {
            initialStatus = [NSString stringWithFormat:@"已启用 ✓  当前尺寸 %ld pt", (long)[st[@"size"] integerValue]];
            initialColor = colorFromHex(@"#1C8A57", 1.0);
        } else {
            NSString *otherName = st[@"skinId"];
            for (NSDictionary *item in self.skins) {
                if ([item[@"skin"][@"id"] isEqualToString:st[@"skinId"]]) { otherName = item[@"skin"][@"name"]; break; }
            }
            initialStatus = [NSString stringWithFormat:@"当前桌面正在使用「%@」· 点击启用即可无缝切换", otherName];
        }
    }
    self.statusLabel = [NSTextField labelWithString:initialStatus];
    self.statusLabel.frame = NSMakeRect(infoX, H - 112, infoW, 18);
    self.statusLabel.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    self.statusLabel.textColor = initialColor;
    self.statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.detailView addSubview:self.statusLabel];

    // 2. 15-Cursor Preview Grid Card
    CGFloat gridY = 212;
    CGFloat gridH = 304;
    CardView *gridCard = [[CardView alloc] initWithFrame:NSMakeRect(pad, gridY, W - pad * 2, gridH)];
    gridCard.fillColor = cardBg;
    gridCard.borderColor = border;
    gridCard.radius = 16;
    [self.detailView addSubview:gridCard];

    NSArray *cursors = skin[@"cursors"];
    NSInteger cols = 5, rows = 3;
    CGFloat gPadX = 14, gPadY = 12;
    CGFloat cellW = (gridCard.bounds.size.width - gPadX * 2) / cols;
    CGFloat cellH = (gridCard.bounds.size.height - gPadY * 2) / rows;

    for (NSInteger i = 0; i < (NSInteger)cursors.count && i < 15; i++) {
        NSDictionary *c = cursors[i];
        NSInteger r = i / cols;
        NSInteger col = i % cols;
        CGFloat cx = gPadX + col * cellW;
        CGFloat cy = gridCard.bounds.size.height - gPadY - (r + 1) * cellH;

        // Subtle inner tile for clean alignment
        CardView *tile = [[CardView alloc] initWithFrame:NSMakeRect(cx + 3, cy + 4, cellW - 6, cellH - 8)];
        tile.fillColor = [[NSColor whiteColor] colorWithAlphaComponent:0.55];
        tile.borderColor = [border colorWithAlphaComponent:0.45];
        tile.borderWidth = 0.7;
        tile.radius = 10;
        [gridCard addSubview:tile];

        NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(floor((tile.bounds.size.width - 50) * 0.5), 24, 50, 50)];
        NSString *svgPath = [svgDir stringByAppendingPathComponent:[c[@"file"] stringByAppendingString:@".svg"]];
        iv.image = [self cachedSVGImage:svgPath size:50];
        iv.imageScaling = NSImageScaleProportionallyUpOrDown;
        [tile addSubview:iv];

        NSArray *frames = c[@"frames"];
        if (frames.count > 1) {
            NSMutableArray *imgs = [NSMutableArray array];
            for (NSString *fr in frames) {
                NSImage *fi = [self cachedSVGImage:[svgDir stringByAppendingPathComponent:[fr stringByAppendingString:@".svg"]] size:50];
                if (fi) [imgs addObject:fi];
            }
            self.animViews[c[@"id"]] = iv;
            self.animFrames[c[@"id"]] = imgs;
            self.animDurations[c[@"id"]] = @([c[@"frameDurationMs"] doubleValue] / 1000.0);

            // Subtle animated indicator dot at top-right of tile
            CardView *dot = [[CardView alloc] initWithFrame:NSMakeRect(tile.bounds.size.width - 12, tile.bounds.size.height - 12, 6, 6)];
            dot.fillColor = accent;
            dot.borderWidth = 0;
            dot.radius = 3;
            [tile addSubview:dot];
        }

        NSTextField *lbl = [NSTextField labelWithString:c[@"label"] ?: @""];
        lbl.frame = NSMakeRect(2, 5, tile.bounds.size.width - 4, 15);
        lbl.alignment = NSTextAlignmentCenter;
        lbl.font = [NSFont systemFontOfSize:10.5 weight:NSFontWeightMedium];
        lbl.textColor = ink;
        lbl.lineBreakMode = NSLineBreakByTruncatingTail;
        [tile addSubview:lbl];
    }

    // 3. Size Adjustment Card
    CardView *sizeCard = [[CardView alloc] initWithFrame:NSMakeRect(pad, 122, W - pad * 2, 74)];
    sizeCard.fillColor = cardBg;
    sizeCard.borderColor = border;
    sizeCard.radius = 14;
    [self.detailView addSubview:sizeCard];

    NSTextField *sizeTitle = [NSTextField labelWithString:@"指针尺寸"];
    sizeTitle.frame = NSMakeRect(16, 44, 70, 18);
    sizeTitle.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightSemibold];
    sizeTitle.textColor = ink;
    [sizeCard addSubview:sizeTitle];

    self.sizeValueLabel = [NSTextField labelWithString:[NSString stringWithFormat:@"%ld pt · 实时无损缩放", (long)self.currentSize]];
    self.sizeValueLabel.frame = NSMakeRect(82, 44, 200, 18);
    self.sizeValueLabel.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    self.sizeValueLabel.textColor = accent;
    [sizeCard addSubview:self.sizeValueLabel];

    self.sizeSlider = [NSSlider sliderWithValue:self.currentSize minValue:28 maxValue:64 target:self action:@selector(onSizeChanged:)];
    self.sizeSlider.frame = NSMakeRect(14, 14, 232, 22);
    self.sizeSlider.continuous = YES;
    [sizeCard addSubview:self.sizeSlider];

    NSArray *presets = @[@{@"t": @"小", @"v": @32}, @{@"t": @"标准", @"v": @40}, @{@"t": @"略大", @"v": @48}, @{@"t": @"大", @"v": @56}];
    NSMutableArray<PillButton *> *pBtns = [NSMutableArray array];
    CGFloat pStartX = sizeCard.bounds.size.width - 16 - 4 * 52 - 3 * 6;
    for (NSInteger p = 0; p < (NSInteger)presets.count; p++) {
        PillButton *pb = [[PillButton alloc] initWithFrame:NSMakeRect(pStartX + p * 58, 12, 52, 26)];
        pb.label = presets[p][@"t"];
        pb.labelFont = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
        pb.tag = [presets[p][@"v"] integerValue];
        pb.radius = 8;
        pb.target = self;
        pb.action = @selector(onPresetClicked:);
        [sizeCard addSubview:pb];
        [pBtns addObject:pb];
    }
    self.presetButtons = pBtns;
    [self refreshPresetStyles];

    // 4. Primary Action Buttons
    CGFloat btnW = floor((W - pad * 2 - 14) * 0.5);
    self.enableBtn = [[PillButton alloc] initWithFrame:NSMakeRect(pad, 62, btnW, 40)];
    self.enableBtn.label = self.manager.isEnabled ? @"更新当前皮肤" : @"启用皮肤";
    self.enableBtn.labelFont = [NSFont systemFontOfSize:14 weight:NSFontWeightBold];
    self.enableBtn.fillColor = accent;
    self.enableBtn.textColor = [NSColor whiteColor];
    self.enableBtn.radius = 10;
    self.enableBtn.target = self;
    self.enableBtn.action = @selector(onEnableClicked:);
    [self.detailView addSubview:self.enableBtn];

    self.restoreBtn = [NSButton buttonWithTitle:@"还原默认皮肤" target:self action:@selector(onRestoreClicked:)];
    self.restoreBtn.bezelStyle = NSBezelStyleRounded;
    self.restoreBtn.controlSize = NSControlSizeLarge;
    self.restoreBtn.font = [NSFont systemFontOfSize:13.5 weight:NSFontWeightMedium];
    self.restoreBtn.frame = NSMakeRect(pad + btnW + 14, 62, W - pad * 2 - btnW - 14, 40);
    [self.detailView addSubview:self.restoreBtn];

    // 5. Footer
    self.loginCheck = [NSButton checkboxWithTitle:@"开机自动保持当前皮肤" target:self action:@selector(onLoginToggle:)];
    self.loginCheck.frame = NSMakeRect(pad, 20, 175, 20);
    self.loginCheck.font = [NSFont systemFontOfSize:11.5];
    self.loginCheck.state = [self.manager isLaunchAgentInstalled] ? NSControlStateValueOn : NSControlStateValueOff;
    [self.detailView addSubview:self.loginCheck];

    NSTextField *tip = [NSTextField labelWithString:@"请在 系统设置 → 辅助功能 → 指针 中保持默认外观"];
    tip.frame = NSMakeRect(pad + 180, 21, W - pad * 2 - 180, 17);
    tip.alignment = NSTextAlignmentRight;
    tip.font = [NSFont systemFontOfSize:11];
    tip.textColor = muted;
    [self.detailView addSubview:tip];
}

- (void)selectSkin:(SkinRowView *)sender {
    if (sender.tag == self.selectedSkin) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyNow) object:nil];
    self.selectedSkin = sender.tag;
    self.manager = [[SkinManager alloc] initWithSkinDir:self.skins[self.selectedSkin][@"path"]];
    [self refreshAll];
}

- (void)importSkin:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = NO;
    panel.allowsMultipleSelection = NO;
    panel.prompt = @"导入皮肤";
    if ([panel runModal] != NSModalResponseOK) return;
    NSString *source = panel.URL.path;
    NSDictionary *skin = loadSkinAtPath(source);
    NSString *sid = skin[@"id"];
    BOOL duplicate = NO;
    for (NSDictionary *item in self.skins) {
        if ([item[@"skin"][@"id"] isEqual:sid]) duplicate = YES;
    }
    if (!skin || duplicate) {
        NSAlert *a = [[NSAlert alloc] init];
        a.messageText = duplicate ? @"皮肤 ID 已存在" : @"皮肤配置或 SVG 无效";
        a.informativeText = duplicate ? @"请先移除同名已导入皮肤或修改 skin.json 中的 id。" : @"请确保文件夹内包含合法的 skin.json 与全部 15 态 256×256 SVG。";
        [a runModal];
        return;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *error = nil;
    [fm createDirectoryAtPath:importedSkinsDir() withIntermediateDirectories:YES attributes:nil error:&error];
    NSString *destination = [importedSkinsDir() stringByAppendingPathComponent:sid];
    if (error || ![fm copyItemAtPath:source toPath:destination error:&error]) {
        NSAlert *a = [[NSAlert alloc] init];
        a.messageText = @"导入失败";
        a.informativeText = error.localizedDescription ?: @"";
        [a runModal];
        return;
    }
    self.skins = discoverSkins(YES);
    for (NSUInteger i = 0; i < self.skins.count; i++) {
        if ([self.skins[i][@"skin"][@"id"] isEqual:sid]) { self.selectedSkin = i; break; }
    }
    self.manager = [[SkinManager alloc] initWithSkinDir:self.skins[self.selectedSkin][@"path"]];
    [self refreshAll];
}

- (void)removeSkin:(id)sender {
    NSDictionary *item = self.skins[self.selectedSkin];
    if (![item[@"imported"] boolValue]) return;
    if (self.manager.isEnabled) {
        NSAlert *a = [[NSAlert alloc] init];
        a.messageText = @"请先还原正在使用的皮肤";
        [a runModal];
        return;
    }
    NSString *removedPrefix = item[@"path"];
    NSError *error = nil;
    if (![NSFileManager.defaultManager removeItemAtPath:removedPrefix error:&error]) {
        NSAlert *a = [[NSAlert alloc] init];
        a.messageText = @"移除失败";
        a.informativeText = error.localizedDescription ?: @"";
        [a runModal];
        return;
    }
    for (NSString *k in [self.imageCache.allKeys copy]) {
        if ([k hasPrefix:removedPrefix]) [self.imageCache removeObjectForKey:k];
    }
    self.skins = discoverSkins(YES);
    self.selectedSkin = 0;
    self.manager = [[SkinManager alloc] initWithSkinDir:self.skins[0][@"path"]];
    [self refreshAll];
}

- (void)applyNow {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyNow) object:nil];
    NSInteger n = [self.manager changeCursorsAtSize:self.currentSize restore:NO];
    if (n > 0) {
        [[NSUserDefaults standardUserDefaults] setInteger:self.currentSize forKey:@"cursorLogicalSize"];
        if (self.loginCheck.state == NSControlStateValueOn) {
            if (![self.manager setLaunchAtLogin:YES logicalSize:self.currentSize]) {
                self.loginCheck.state = [self.manager isLaunchAgentInstalled] ? NSControlStateValueOn : NSControlStateValueOff;
                self.manager.lastStatus = @"皮肤已启用，但开机自启配置更新失败";
            }
        }
        [[NSCursor arrowCursor] set];
    }
    self.enableBtn.label = self.manager.isEnabled ? @"更新当前皮肤" : @"启用皮肤";
    [self.enableBtn setNeedsDisplay:YES];
    self.statusLabel.stringValue = self.manager.lastStatus;
    self.statusLabel.textColor = n > 0 ? colorFromHex(@"#1C8A57", 1.0) : colorFromHex(@"#E05A4E", 1.0);
    [self refreshSidebar];
}

- (void)onEnableClicked:(id)sender {
    [self applyNow];
}

- (void)onRestoreClicked:(id)sender {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyNow) object:nil];
    BOOL ok = [self.manager resetToSystemDefaults:self.skins];
    if (ok) [[NSCursor arrowCursor] set];
    self.loginCheck.state = [self.manager isLaunchAgentInstalled] ? NSControlStateValueOn : NSControlStateValueOff;
    self.enableBtn.label = self.manager.isEnabled ? @"更新当前皮肤" : @"启用皮肤";
    [self.enableBtn setNeedsDisplay:YES];
    self.statusLabel.stringValue = self.manager.lastStatus;
    self.statusLabel.textColor = ok ? self.mutedColor : colorFromHex(@"#E05A4E", 1.0);
    [self refreshSidebar];
}

- (void)onSizeChanged:(NSSlider *)slider {
    self.currentSize = (NSInteger)round(slider.doubleValue);
    self.sizeValueLabel.stringValue = [NSString stringWithFormat:@"%ld pt · 实时无损缩放", (long)self.currentSize];
    [self refreshPresetStyles];
    if (self.manager.isEnabled) {
        // Debounce live SVG re-rendering to 120ms so slider drag stays silky smooth
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(applyNow) object:nil];
        [self performSelector:@selector(applyNow) withObject:nil afterDelay:0.12];
    }
}

- (void)onPresetClicked:(PillButton *)btn {
    self.currentSize = btn.tag;
    self.sizeSlider.doubleValue = (double)self.currentSize;
    self.sizeValueLabel.stringValue = [NSString stringWithFormat:@"%ld pt · 实时无损缩放", (long)self.currentSize];
    [self refreshPresetStyles];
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
