// Standalone integration regression: every WindowServer registration is UUID-scoped and local.
#define main cursorskin_app_main
#import "../mac-app/main.m"
#undef main

static NSString *testDir;
@interface TestManager : SkinManager @end
@implementation TestManager
- (NSString *)appSupportDir { return testDir; }
- (BOOL)isLaunchAgentInstalled { return NO; }
- (void)setLaunchAtLogin:(BOOL)enable logicalSize:(NSInteger)size { }
@end
static void check(BOOL ok, NSString *message) {
    if (!ok) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
}
static NSDictionary *skinWithSlots(NSDictionary *skin, NSArray *names) {
    NSMutableDictionary *copy = [skin mutableCopy]; NSMutableArray *cursors = [NSMutableArray array];
    for (NSUInteger i = 0; i < names.count; i++) {
        NSMutableDictionary *cur = [skin[@"cursors"][i] mutableCopy]; cur[@"macIds"] = @[names[i]]; [cursors addObject:cur];
    }
    copy[@"cursors"] = cursors; return copy;
}
int main(void) {
    @autoreleasepool {
        check(loadPrivateAPIs(), @"private APIs unavailable"); cursorWritesAreGlobal = NO;
        CGSConnectionID cid = pMainCid(); check(cid != 0, @"no graphics session");
        NSString *root = [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:@"dist/macos/CursorSkin.app/Contents/Resources/skins"];
        TestManager *a = [[TestManager alloc] initWithSkinDir:[root stringByAppendingPathComponent:@"xiao-zhui"]];
        TestManager *b = [[TestManager alloc] initWithSkinDir:[root stringByAppendingPathComponent:@"fang-black-cat"]];
        check(loadSkinAtPath(a.skinDir) != nil && loadSkinAtPath(b.skinDir) != nil, @"both built-in skins must load");
        NSString *uuid = NSUUID.UUID.UUIDString;
        testDir = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"cursorskin-test-" stringByAppendingString:uuid]];
        check([NSFileManager.defaultManager createDirectoryAtPath:testDir withIntermediateDirectories:YES attributes:nil error:nil], @"create test directory");
        NSMutableArray *privateNames = [NSMutableArray array];
        for (TestManager *m in @[a,b]) {
            NSUInteger count = 0; NSMutableSet *observed = [NSMutableSet set];
            for (NSDictionary *cur in m.skin[@"cursors"]) if ([cur[@"frames"] count] > 1) {
                NSString *name = [NSString stringWithFormat:@"cursorskin-test.%@.timing.%lu", uuid, (unsigned long)privateNames.count]; [privateNames addObject:name];
                NSArray *images = [m imagesForCursor:cur size:40]; int seed = 0; CGFloat expected = [cur[@"frameDurationMs"] doubleValue]/1000.0;
                check(pRegCursor(cid,name.UTF8String,false,false,CGSizeMake(40,40),CGPointMake(2,2),[cur[@"frames"] count],expected,(__bridge CFArrayRef)images,&seed)==0,@"private animation registration");
                CGSize size; CGPoint hot; NSUInteger frames; CGFloat delay; CFArrayRef raw = NULL;
                check(pCopyCursor(cid,name.UTF8String,&size,&hot,&frames,&delay,&raw)==0,@"private animation readback"); if (raw) CFRelease(raw);
                check(frames == [cur[@"frames"] count] && fabs(delay-expected) < 0.0001, @"animation duration readback"); [observed addObject:@((NSInteger)round(delay * 1000))]; count++;
            }
            NSSet *expectedTimes = [NSSet setWithArray:(m == a ? @[@260,@180,@160,@200] : @[@160,@220])];
            check(count == (m == a ? 4 : 2) && [observed isEqual:expectedTimes], @"animation count and expected durations");
        }
        NSString *n1=[NSString stringWithFormat:@"cursorskin-test.%@.one",uuid], *n2=[NSString stringWithFormat:@"cursorskin-test.%@.two",uuid], *n3=[NSString stringWithFormat:@"cursorskin-test.%@.three",uuid];
        [privateNames addObjectsFromArray:@[n1,n2,n3]];
        NSDictionary *baseCursor = a.skin[@"cursors"][2]; NSArray *baseImages = [a imagesForCursor:baseCursor size:32];
        NSDictionary *base = cursorSnapshot(CGSizeMake(32,32),CGPointMake(2,2),1,0,baseImages,YES); check(base != nil,@"baseline snapshot");
        for (NSString *name in @[n1,n2,n3]) check(writeCursor(cid,name,base,baseImages), @"register baseline");
        NSDictionary *skinA = skinWithSlots(a.skin,@[n1,n2]); NSDictionary *skinB = skinWithSlots(b.skin,@[n1,n3]); a.skin=skinA; b.skin=skinB;
        check([a changeCursorsAtSize:40 restore:NO]==2,@"apply first skin");
        NSDictionary *stateA = [NSDictionary dictionaryWithContentsOfFile:a.journalPath]; check(validJournal(stateA,nil),@"first journal valid");
        check([b changeCursorsAtSize:40 restore:NO]==2,@"switch skins");
        check([[readCursor(cid,n2,NO) objectForKey:@"key"] isEqual:base[@"key"]],@"retired slot restored");
        NSDictionary *stateB = [NSDictionary dictionaryWithContentsOfFile:b.journalPath];
        check([stateB[@"entries"][n1][@"base"][@"key"] isEqual:base[@"key"]],@"shared baseline retained");
        check([b changeCursorsAtSize:0 restore:YES]>=0,@"restore switched skins");
        for (NSString *name in @[n1,n2,n3]) check([[readCursor(cid,name,NO) objectForKey:@"key"] isEqual:base[@"key"]],@"baseline restored");
        check([b changeCursorsAtSize:0 restore:YES]>=0,@"idempotent restore");
        check([a changeCursorsAtSize:40 restore:NO]==2,@"reapply first skin");
        NSDictionary *before = readCursor(cid,n1,YES); NSDictionary *previous = [NSDictionary dictionaryWithContentsOfFile:a.journalPath];
        failWriteAfter = 1; check([b changeCursorsAtSize:40 restore:NO]==0,@"injected failure");
        check([[readCursor(cid,n1,NO) objectForKey:@"key"] isEqual:before[@"key"]],@"rollback of first write");
        check([[NSDictionary dictionaryWithContentsOfFile:a.journalPath] isEqual:previous],@"rollback journal");
        NSArray *externalImages = [b imagesForCursor:b.skin[@"cursors"][0] size:48];
        NSDictionary *external = cursorSnapshot(CGSizeMake(48,48),CGPointMake(3,3),1,0,externalImages,YES);
        check(external && ![external[@"key"] isEqual:base[@"key"]], @"distinct external snapshot");
        check(writeCursor(cid,n1,external,externalImages),@"external change");
        check([b changeCursorsAtSize:40 restore:NO]==0,@"switch refuses external change");
        check([a changeCursorsAtSize:0 restore:YES]>=0,@"restore preserves external change");
        check([[readCursor(cid,n1,NO) objectForKey:@"key"] isEqual:external[@"key"]],@"external modification preserved");
        check([@{@"version":@1} writeToFile:a.journalPath atomically:YES],@"write malformed journal");
        check([a changeCursorsAtSize:40 restore:NO]<0,@"malformed journal fails closed");
        for (NSString *name in privateNames) pRemCursor(cid,name.UTF8String,false);
        [NSFileManager.defaultManager removeItemAtPath:testDir error:nil];
        puts("PASS: isolated skin transactions and animation timings");
    }
    return 0;
}
