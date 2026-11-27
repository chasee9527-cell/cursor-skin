#import <Cocoa/Cocoa.h>
#import <dlfcn.h>

typedef void *CGSVGDocumentRef;
typedef CGSVGDocumentRef (*CGSVGDocumentCreateFromDataFunc)(CFDataRef data, CFDictionaryRef options);
typedef void (*CGSVGDocumentReleaseFunc)(CGSVGDocumentRef doc);
typedef CGSize (*CGSVGDocumentGetCanvasSizeFunc)(CGSVGDocumentRef doc);
typedef void (*CGContextDrawSVGDocumentFunc)(CGContextRef ctx, CGSVGDocumentRef doc);

static CGSVGDocumentCreateFromDataFunc pCreateDoc;
static CGSVGDocumentReleaseFunc pReleaseDoc;
static CGSVGDocumentGetCanvasSizeFunc pGetSize;
static CGContextDrawSVGDocumentFunc pDrawDoc;

static BOOL renderSVG(NSString *svgPath, NSString *outPath, NSInteger width, NSInteger height, NSColor *bgColor) {
    NSData *data = [NSData dataWithContentsOfFile:svgPath];
    if (!data) {
        fprintf(stderr, "Cannot read SVG: %s\n", svgPath.UTF8String);
        return NO;
    }
    CGSVGDocumentRef doc = pCreateDoc((__bridge CFDataRef)data, NULL);
    if (!doc) {
        fprintf(stderr, "CoreSVG failed to parse: %s\n", svgPath.UTF8String);
        return NO;
    }
    CGSize sz = pGetSize(doc);
    if (sz.width <= 0 || sz.height <= 0) sz = CGSizeMake(256, 256);

    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
        initWithBitmapDataPlanes:NULL
                      pixelsWide:width
                      pixelsHigh:height
                   bitsPerSample:8
                 samplesPerPixel:4
                        hasAlpha:YES
                        isPlanar:NO
                  colorSpaceName:NSCalibratedRGBColorSpace
                     bytesPerRow:width * 4
                    bitsPerPixel:32];
    rep.size = NSMakeSize(width, height);

    NSGraphicsContext *ngc = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    CGContextRef ctx = ngc.CGContext;
    CGContextSetAllowsAntialiasing(ctx, true);
    CGContextSetShouldAntialias(ctx, true);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);

    if (bgColor) {
        CGContextSetFillColorWithColor(ctx, bgColor.CGColor);
        CGContextFillRect(ctx, CGRectMake(0, 0, width, height));
    } else {
        CGContextClearRect(ctx, CGRectMake(0, 0, width, height));
    }

    // CoreGraphics bitmap context has origin at bottom-left, CoreSVG draws with origin at bottom-left (upright in CG)
    CGContextSaveGState(ctx);
    CGContextScaleCTM(ctx, (CGFloat)width / sz.width, (CGFloat)height / sz.height);
    pDrawDoc(ctx, doc);
    CGContextRestoreGState(ctx);
    pReleaseDoc(doc);

    NSString *dir = [outPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    if (![png writeToFile:outPath atomically:YES]) {
        fprintf(stderr, "Failed to write PNG: %s\n", outPath.UTF8String);
        return NO;
    }
    return YES;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        void *h = dlopen("/System/Library/PrivateFrameworks/CoreSVG.framework/CoreSVG", RTLD_LAZY);
        if (!h) { fprintf(stderr, "Failed to load CoreSVG\n"); return 1; }
        pCreateDoc = dlsym(h, "CGSVGDocumentCreateFromData");
        pReleaseDoc = dlsym(h, "CGSVGDocumentRelease");
        pGetSize = dlsym(h, "CGSVGDocumentGetCanvasSize");
        pDrawDoc = dlsym(h, "CGContextDrawSVGDocument");

        if (argc < 2) {
            fprintf(stderr, "Usage: svg2png <jobs.json> OR svg2png <in.svg> <out.png> [size]\n");
            return 1;
        }
        if (argc >= 3) {
            NSInteger sz = argc >= 4 ? atoi(argv[3]) : 256;
            return renderSVG([NSString stringWithUTF8String:argv[1]],
                             [NSString stringWithUTF8String:argv[2]], sz, sz, nil) ? 0 : 1;
        }

        NSData *jdata = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        NSArray *jobs = [NSJSONSerialization JSONObjectWithData:jdata options:0 error:nil];
        if (![jobs isKindOfClass:[NSArray class]]) {
            fprintf(stderr, "Invalid jobs JSON\n");
            return 1;
        }
        for (NSDictionary *job in jobs) {
            NSInteger sz = job[@"size"] ? [job[@"size"] integerValue] : 256;
            NSInteger w = job[@"width"] ? [job[@"width"] integerValue] : sz;
            NSInteger h = job[@"height"] ? [job[@"height"] integerValue] : sz;
            NSColor *bg = nil;
            if (job[@"bg"]) {
                NSString *hex = [job[@"bg"] stringByReplacingOccurrencesOfString:@"#" withString:@""];
                unsigned rgb = 0;
                [[NSScanner scannerWithString:hex] scanHexInt:&rgb];
                bg = [NSColor colorWithCalibratedRed:((rgb >> 16) & 0xFF) / 255.0
                                               green:((rgb >> 8) & 0xFF) / 255.0
                                                blue:(rgb & 0xFF) / 255.0
                                               alpha:1.0];
            }
            if (!renderSVG(job[@"svg"], job[@"out"], w, h, bg)) return 1;
        }
        return 0;
    }
}
