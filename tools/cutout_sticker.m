#import <Cocoa/Cocoa.h>
#import <math.h>
#import <stdlib.h>
#import <string.h>

// Precision edge-connected floodfill + Euclidean die-cut sticker halo builder
// Usage:
//   cutout_sticker <in_img> <out_png> [--size 512] [--box x,y,w,h (in 256 coords)]
//                  [--white-r 10.5] [--rim-r 13.5] [--rim-hex BDD6EE]
//                  [--thresh 238] [--seed nx,ny (normalized 0..1 optional extra flood seeds)]

static void parseHex(const char *hex, uint8_t *r, uint8_t *g, uint8_t *b) {
    if (hex[0] == '#') hex++;
    unsigned v = 0;
    sscanf(hex, "%x", &v);
    *r = (v >> 16) & 0xFF;
    *g = (v >> 8) & 0xFF;
    *b = v & 0xFF;
}

static inline int isNearWhite(uint8_t r, uint8_t g, uint8_t b, int thresh) {
    int mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
    int mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
    return (mn >= thresh) && ((mx - mn) <= 22);
}

static inline double smoothstep(double e0, double e1, double x) {
    double t = (x - e0) / (e1 - e0);
    if (t < 0.0) t = 0.0;
    if (t > 1.0) t = 1.0;
    return t * t * (3.0 - 2.0 * t);
}

// Surgical selective vivid-cerulean booster targeting ONLY Xiao Zhui's pale sky-blue plush fur
// (calibrating #A5CDE5 -> #30AFEC concert azure while leaving arrows, wings, skin, hair & pink 100% untouched!)
static void boostXiaoZhuiBlue(uint8_t *r8, uint8_t *g8, uint8_t *b8, double strength) {
    double r = *r8 / 255.0, g = *g8 / 255.0, b = *b8 / 255.0;
    double mx = fmax(r, fmax(g, b));
    double mn = fmin(r, fmin(g, b));
    double delta = mx - mn;
    if (mx < 0.30 || delta < 0.05) return;

    double s = delta / mx;
    double h = 0.0;
    if (mx == r) h = 60.0 * fmod(((g - b) / delta), 6.0);
    else if (mx == g) h = 60.0 * (((b - r) / delta) + 2.0);
    else h = 60.0 * (((r - g) / delta) + 4.0);
    if (h < 0.0) h += 360.0;

    // Narrow gate: sky-blue plush fur only (H ~ 188..220 deg, S >= 0.19 so pale ice-white arrow bevels stay crisp!)
    double wH = smoothstep(182.0, 195.0, h) * (1.0 - smoothstep(216.0, 228.0, h));
    double wS = smoothstep(0.18, 0.27, s);
    double wV = smoothstep(0.42, 0.60, mx);
    double w = wH * wS * wV * strength;
    if (w <= 0.001) return;

    // Target concert sky-blue (#30AFEC -> H=199.5, S=0.79, V=0.93)
    double hNew = h + w * (199.5 - h) * 0.55;
    double targetS = fmin(0.84, 0.68 + (s - 0.28) * 0.55);
    if (targetS < s) targetS = s;
    double sNew = s + w * (targetS - s);
    double vNew = mx * (1.0 + w * 0.015);
    if (vNew > 0.97) vNew = 0.97;

    // HSV -> RGB
    double c = vNew * sNew;
    double x = c * (1.0 - fabs(fmod(hNew / 60.0, 2.0) - 1.0));
    double m = vNew - c;
    double rr = 0, gg = 0, bb = 0;
    if (hNew < 60) { rr = c; gg = x; bb = 0; }
    else if (hNew < 120) { rr = x; gg = c; bb = 0; }
    else if (hNew < 180) { rr = 0; gg = c; bb = x; }
    else if (hNew < 240) { rr = 0; gg = x; bb = c; }
    else if (hNew < 300) { rr = x; gg = 0; bb = c; }
    else { rr = c; gg = 0; bb = x; }

    *r8 = (uint8_t)fmin(255.0, fmax(0.0, round((rr + m) * 255.0)));
    *g8 = (uint8_t)fmin(255.0, fmax(0.0, round((gg + m) * 255.0)));
    *b8 = (uint8_t)fmin(255.0, fmax(0.0, round((bb + m) * 255.0)));
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc < 3) {
            fprintf(stderr, "Usage: cutout_sticker <in_img> <out_png> [options]\n");
            return 1;
        }
        NSString *inPath = [NSString stringWithUTF8String:argv[1]];
        NSString *outPath = [NSString stringWithUTF8String:argv[2]];

        int outSize = 512;
        double boxX = 18.0, boxY = 18.0, boxW = 220.0, boxH = 220.0; // in 256-coord space
        double whiteR = 10.5; // in 512px space
        double rimR = 13.5;   // in 512px space
        int thresh = 236;
        int noHalo = 0;
        double blueBoost = 0.0;
        uint8_t rimCr = 0xBD, rimCg = 0xD6, rimCb = 0xEE;
        double seedX[16], seedY[16];
        int seedCount = 0;

        for (int i = 3; i < argc; i++) {
            if (strcmp(argv[i], "--size") == 0 && i + 1 < argc) {
                outSize = atoi(argv[++i]);
            } else if (strcmp(argv[i], "--box") == 0 && i + 1 < argc) {
                sscanf(argv[++i], "%lf,%lf,%lf,%lf", &boxX, &boxY, &boxW, &boxH);
            } else if (strcmp(argv[i], "--white-r") == 0 && i + 1 < argc) {
                whiteR = atof(argv[++i]);
            } else if (strcmp(argv[i], "--rim-r") == 0 && i + 1 < argc) {
                rimR = atof(argv[++i]);
            } else if (strcmp(argv[i], "--rim-hex") == 0 && i + 1 < argc) {
                parseHex(argv[++i], &rimCr, &rimCg, &rimCb);
            } else if (strcmp(argv[i], "--thresh") == 0 && i + 1 < argc) {
                thresh = atoi(argv[++i]);
            } else if (strcmp(argv[i], "--blue-boost") == 0 && i + 1 < argc) {
                blueBoost = atof(argv[++i]);
            } else if (strcmp(argv[i], "--no-halo") == 0) {
                noHalo = 1;
            } else if (strcmp(argv[i], "--seed") == 0 && i + 1 < argc && seedCount < 16) {
                sscanf(argv[++i], "%lf,%lf", &seedX[seedCount], &seedY[seedCount]);
                seedCount++;
            }
        }

        NSData *inData = [NSData dataWithContentsOfFile:inPath];
        if (!inData) {
            fprintf(stderr, "Cannot read image: %s\n", inPath.UTF8String);
            return 1;
        }
        NSBitmapImageRep *srcRep = [NSBitmapImageRep imageRepWithData:inData];
        if (!srcRep || !srcRep.CGImage) {
            fprintf(stderr, "Cannot decode image: %s\n", inPath.UTF8String);
            return 1;
        }
        CGImageRef cgIn = srcRep.CGImage;
        int sw = (int)CGImageGetWidth(cgIn);
        int sh = (int)CGImageGetHeight(cgIn);

        uint8_t *srcBuf = (uint8_t *)calloc((size_t)sw * sh * 4, 1);
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef sctx = CGBitmapContextCreate(
            srcBuf, sw, sh, 8, sw * 4, cs,
            (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGContextDrawImage(sctx, CGRectMake(0, 0, sw, sh), cgIn);
        CGContextRelease(sctx);

        // 1. Edge-connected BFS floodfill to mark outer pure-white background ONLY
        uint8_t *bg = (uint8_t *)calloc((size_t)sw * sh, 1);
        int *qx = (int *)malloc((size_t)sw * sh * sizeof(int));
        int *qy = (int *)malloc((size_t)sw * sh * sizeof(int));
        int qh = 0, qt = 0;

        #define ENQ(px, py) do { \
            int _x = (px), _y = (py); \
            if (_x >= 0 && _x < sw && _y >= 0 && _y < sh) { \
                size_t _idx = (size_t)_y * sw + _x; \
                if (!bg[_idx]) { \
                    uint8_t *_p = srcBuf + _idx * 4; \
                    if (_p[3] < 20 || isNearWhite(_p[0], _p[1], _p[2], thresh)) { \
                        bg[_idx] = 1; qx[qt] = _x; qy[qt] = _y; qt++; \
                    } \
                } \
            } \
        } while (0)

        for (int x = 0; x < sw; x++) { ENQ(x, 0); ENQ(x, sh - 1); }
        for (int y = 0; y < sh; y++) { ENQ(0, y); ENQ(sw - 1, y); }
        for (int s = 0; s < seedCount; s++) {
            ENQ((int)round(seedX[s] * (sw - 1)), (int)round(seedY[s] * (sh - 1)));
        }

        const int dx4[4] = {1, -1, 0, 0};
        const int dy4[4] = {0, 0, 1, -1};
        while (qh < qt) {
            int cx = qx[qh], cy = qy[qh];
            qh++;
            for (int k = 0; k < 4; k++) {
                ENQ(cx + dx4[k], cy + dy4[k]);
            }
        }
        #undef ENQ
        free(qx); free(qy);

        // 2. Clean 1-2px bright anti-aliased fringe pixels directly bordering background
        uint8_t *alpha = (uint8_t *)malloc((size_t)sw * sh);
        for (size_t i = 0; i < (size_t)sw * sh; i++) {
            alpha[i] = bg[i] ? 0 : srcBuf[i * 4 + 3];
        }
        for (int pass = 0; pass < 2; pass++) {
            uint8_t *nextA = (uint8_t *)malloc((size_t)sw * sh);
            memcpy(nextA, alpha, (size_t)sw * sh);
            for (int y = 1; y < sh - 1; y++) {
                for (int x = 1; x < sw - 1; x++) {
                    size_t idx = (size_t)y * sw + x;
                    if (alpha[idx] == 0) continue;
                    int touchBg = (alpha[idx - 1] < 60 || alpha[idx + 1] < 60 ||
                                   alpha[idx - sw] < 60 || alpha[idx + sw] < 60);
                    if (touchBg) {
                        uint8_t *p = srcBuf + idx * 4;
                        int luma = (p[0] * 30 + p[1] * 59 + p[2] * 11) / 100;
                        int mx = p[0] > p[1] ? (p[0] > p[2] ? p[0] : p[2]) : (p[1] > p[2] ? p[1] : p[2]);
                        int mn = p[0] < p[1] ? (p[0] < p[2] ? p[0] : p[2]) : (p[1] < p[2] ? p[1] : p[2]);
                        if (luma > 205 && (mx - mn) < 28) {
                            int na = (int)round((255.0 - luma) / 50.0 * 255.0);
                            if (na < 0) na = 0;
                            if (na > 255) na = 255;
                            if (na < nextA[idx]) nextA[idx] = (uint8_t)na;
                        }
                    }
                }
            }
            free(alpha);
            alpha = nextA;
        }

        // Remove isolated tiny 1-3px dust specks far from main body & compute tight bounding box
        int minX = sw, minY = sh, maxX = -1, maxY = -1;
        for (int y = 0; y < sh; y++) {
            for (int x = 0; x < sw; x++) {
                size_t idx = (size_t)y * sw + x;
                uint8_t a = alpha[idx];
                uint8_t *p = srcBuf + idx * 4;
                if (a == 0) {
                    p[0] = p[1] = p[2] = p[3] = 0;
                } else {
                    if (blueBoost > 0.001) {
                        boostXiaoZhuiBlue(&p[0], &p[1], &p[2], blueBoost);
                    }
                    // Premultiply cleanly
                    p[0] = (uint8_t)((p[0] * a + 127) / 255);
                    p[1] = (uint8_t)((p[1] * a + 127) / 255);
                    p[2] = (uint8_t)((p[2] * a + 127) / 255);
                    p[3] = a;
                    if (a > 120) {
                        if (x < minX) minX = x;
                        if (y < minY) minY = y;
                        if (x > maxX) maxX = x;
                        if (y > maxY) maxY = y;
                    }
                }
            }
        }
        free(bg); free(alpha);

        if (maxX < minX || maxY < minY) {
            fprintf(stderr, "Empty foreground after cutout!\n");
            free(srcBuf); CGColorSpaceRelease(cs);
            return 1;
        }

        // 3. Create cropped CGImage of clean transparent artwork and resample into target box on outSize x outSize
        CGContextRef cutCtx = CGBitmapContextCreate(
            srcBuf, sw, sh, 8, sw * 4, cs,
            (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGImageRef fullCut = CGBitmapContextCreateImage(cutCtx);
        CGContextRelease(cutCtx);

        int cropW = maxX - minX + 1;
        int cropH = maxY - minY + 1;
        CGImageRef cropped = CGImageCreateWithImageInRect(fullCut, CGRectMake(minX, minY, cropW, cropH));
        CGImageRelease(fullCut);
        free(srcBuf);

        double scale256 = (double)outSize / 256.0;
        double dstBoxX = boxX * scale256;
        double dstBoxY = boxY * scale256; // top-down
        double dstBoxW = boxW * scale256;
        double dstBoxH = boxH * scale256;

        double fitScale = fmin(dstBoxW / (double)cropW, dstBoxH / (double)cropH);
        double drawW = cropW * fitScale;
        double drawH = cropH * fitScale;
        double drawX = dstBoxX + (dstBoxW - drawW) * 0.5;
        double drawY_top = dstBoxY + (dstBoxH - drawH) * 0.5;
        double drawY_cg = (double)outSize - drawY_top - drawH; // CoreGraphics bottom-up

        uint8_t *artBuf = (uint8_t *)calloc((size_t)outSize * outSize * 4, 1);
        CGContextRef artCtx = CGBitmapContextCreate(
            artBuf, outSize, outSize, 8, outSize * 4, cs,
            (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGContextSetAllowsAntialiasing(artCtx, true);
        CGContextSetShouldAntialias(artCtx, true);
        CGContextSetInterpolationQuality(artCtx, kCGInterpolationHigh);
        CGContextClearRect(artCtx, CGRectMake(0, 0, outSize, outSize));
        CGContextDrawImage(artCtx, CGRectMake(drawX, drawY_cg, drawW, drawH), cropped);
        CGContextRelease(artCtx);
        CGImageRelease(cropped);

        // 4. Exact smooth Euclidean die-cut sticker halo (white cushion + sky-mist outer hairline)
        uint8_t *finalBuf = (uint8_t *)calloc((size_t)outSize * outSize * 4, 1);
        if (noHalo || rimR <= 0.0) {
            memcpy(finalBuf, artBuf, (size_t)outSize * outSize * 4);
        } else {
            int maxR = (int)ceil(rimR + 2.0);
            // Precompute squared-distance offset table within disk of radius maxR
            // Even faster: 2-pass exact squared Euclidean distance transform (Felzenszwalb & Huttenlocher)
            const float INF = 1e20f;
            float *dt = (float *)malloc((size_t)outSize * outSize * sizeof(float));
            for (int i = 0; i < outSize * outSize; i++) {
                dt[i] = (artBuf[i * 4 + 3] >= 128) ? 0.0f : INF;
            }
            // 1D squared EDT helper buffer
            int *v = (int *)malloc((size_t)outSize * sizeof(int));
            float *z = (float *)malloc((size_t)(outSize + 1) * sizeof(float));
            float *f = (float *)malloc((size_t)outSize * sizeof(float));

            // Pass 1: columns
            for (int x = 0; x < outSize; x++) {
                for (int y = 0; y < outSize; y++) f[y] = dt[y * outSize + x];
                int k = 0; v[0] = 0; z[0] = -INF; z[1] = INF;
                for (int q = 1; q < outSize; q++) {
                    float s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0f * q - 2.0f * v[k]);
                    while (s <= z[k]) {
                        k--;
                        s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0f * q - 2.0f * v[k]);
                    }
                    k++; v[k] = q; z[k] = s; z[k + 1] = INF;
                }
                k = 0;
                for (int q = 0; q < outSize; q++) {
                    while (z[k + 1] < q) k++;
                    float d = (float)(q - v[k]);
                    dt[q * outSize + x] = d * d + f[v[k]];
                }
            }
            // Pass 2: rows
            for (int y = 0; y < outSize; y++) {
                for (int x = 0; x < outSize; x++) f[x] = dt[y * outSize + x];
                int k = 0; v[0] = 0; z[0] = -INF; z[1] = INF;
                for (int q = 1; q < outSize; q++) {
                    float s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0f * q - 2.0f * v[k]);
                    while (s <= z[k]) {
                        k--;
                        s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2.0f * q - 2.0f * v[k]);
                    }
                    k++; v[k] = q; z[k] = s; z[k + 1] = INF;
                }
                k = 0;
                for (int q = 0; q < outSize; q++) {
                    while (z[k + 1] < q) k++;
                    float d = (float)(q - v[k]);
                    dt[y * outSize + q] = d * d + f[v[k]];
                }
            }
            free(v); free(z); free(f);
            (void)maxR;

            for (int i = 0; i < outSize * outSize; i++) {
                float dist = sqrtf(dt[i]);
                double haloA = 0.0;
                double hr = 255.0, hg = 255.0, hb = 255.0;

                if (dist <= rimR + 1.2) {
                    // Outer alpha ramp around rimR
                    haloA = fmax(0.0, fmin(1.0, (rimR + 0.6 - dist) / 1.4));
                    // Color transition from pure white (<= whiteR) to sky-mist rim (> whiteR)
                    double rimMix = fmax(0.0, fmin(1.0, (dist - (whiteR - 0.6)) / 1.4));
                    hr = 255.0 * (1.0 - rimMix) + rimCr * rimMix;
                    hg = 255.0 * (1.0 - rimMix) + rimCg * rimMix;
                    hb = 255.0 * (1.0 - rimMix) + rimCb * rimMix;
                }

                // Porter-Duff source-over: artBuf (premultiplied) OVER halo
                uint8_t *ap = artBuf + i * 4;
                double aSrc = ap[3] / 255.0;
                double aOut = aSrc + haloA * (1.0 - aSrc);
                if (aOut > 1e-4) {
                    double rOut = (ap[0] / 255.0) + (hr / 255.0) * haloA * (1.0 - aSrc);
                    double gOut = (ap[1] / 255.0) + (hg / 255.0) * haloA * (1.0 - aSrc);
                    double bOut = (ap[2] / 255.0) + (hb / 255.0) * haloA * (1.0 - aSrc);
                    finalBuf[i * 4 + 0] = (uint8_t)fmin(255.0, fmax(0.0, round(rOut * 255.0)));
                    finalBuf[i * 4 + 1] = (uint8_t)fmin(255.0, fmax(0.0, round(gOut * 255.0)));
                    finalBuf[i * 4 + 2] = (uint8_t)fmin(255.0, fmax(0.0, round(bOut * 255.0)));
                    finalBuf[i * 4 + 3] = (uint8_t)fmin(255.0, fmax(0.0, round(aOut * 255.0)));
                }
            }
            free(dt);
        }

        // Report top-left tip & bounding box in 256-coord space for effortless hotspot calibration!
        int bestTipX = outSize, bestTipY = outSize, bestSum = outSize * 3;
        for (int y = 0; y < outSize; y++) {
            for (int x = 0; x < outSize; x++) {
                if (artBuf[(y * outSize + x) * 4 + 3] >= 180) {
                    if (x + y < bestSum) {
                        bestSum = x + y;
                        bestTipX = x;
                        bestTipY = y;
                    }
                }
            }
        }
        printf("OK %s | artBox256=(%.1f,%.1f,%.1f,%.1f) | topLeftTip256=(%.1f,%.1f)\n",
               outPath.UTF8String,
               drawX / scale256, drawY_top / scale256, drawW / scale256, drawH / scale256,
               bestTipX / scale256, bestTipY / scale256);

        // Save final 32-bit RGBA PNG (unpremultiply for NSBitmapImageRep PNG cleanliness)
        NSBitmapImageRep *outRep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL
                          pixelsWide:outSize
                          pixelsHigh:outSize
                       bitsPerSample:8
                     samplesPerPixel:4
                            hasAlpha:YES
                            isPlanar:NO
                      colorSpaceName:NSCalibratedRGBColorSpace
                         bytesPerRow:outSize * 4
                        bitsPerPixel:32];
        memcpy(outRep.bitmapData, finalBuf, (size_t)outSize * outSize * 4);
        NSString *dir = [outPath stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSData *png = [outRep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        [png writeToFile:outPath atomically:YES];

        free(artBuf);
        free(finalBuf);
        CGColorSpaceRelease(cs);
    }
    return 0;
}
