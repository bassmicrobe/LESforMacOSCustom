// Compile with Hammerspoon/MJFileUtils.m. No user defaults or app launch.
#import "MJFileUtils.h"

static BOOL check(NSString *root) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *folder = [root stringByAppendingPathComponent:@"Spoons"];
    NSString *src = [root stringByAppendingPathComponent:@"音楽.spoon"];
    NSString *dst = [folder stringByAppendingPathComponent:src.lastPathComponent];
    NSString *init = [src stringByAppendingPathComponent:@"init.lua"];
    NSString *out = [dst stringByAppendingPathComponent:@"init.lua"];
    NSData *one = [@"one" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *two = [@"two" dataUsingEncoding:NSUTF8StringEncoding];
    if (!MJEnsureDirectoryExists(folder) || !MJEnsureDirectoryExists(src)) return NO;
    if (MJInstallSpoon(src, folder) || [files fileExistsAtPath:dst]) return NO;
    if (![one writeToFile:init atomically:YES] || !MJInstallSpoon(src, folder)) return NO;
    if (![files contentsEqualAtPath:init andPath:out]) return NO;
    if (![two writeToFile:init atomically:YES]) return NO;
    NSString *badLink = [src stringByAppendingPathComponent:@"invalid"];
    if (![files createSymbolicLinkAtPath:badLink withDestinationPath:root error:nil]) return NO;
    if (MJInstallSpoon(src, folder) || ![[files contentsAtPath:out] isEqual:one]) return NO;
    if (![files removeItemAtPath:badLink error:nil] || !MJInstallSpoon(src, folder)) return NO;
    if (![files contentsEqualAtPath:init andPath:out]) return NO;
    if (MJInstallSpoon(dst, folder)) return NO;
    BOOL preserved = NO;
    for (NSString *file in [files enumeratorAtPath:folder]) {
        if ([file.lastPathComponent isEqual:@"init.lua"] &&
            [[files contentsAtPath:[folder stringByAppendingPathComponent:file]] isEqual:one]) preserved = YES;
    }
    if (!preserved || ![files removeItemAtPath:dst error:nil]) return NO;
    if (![files createSymbolicLinkAtPath:dst withDestinationPath:root error:nil]) return NO;
    if (MJInstallSpoon(src, folder)) return NO;
    return [[files destinationOfSymbolicLinkAtPath:dst error:nil] isEqual:root];
}

int main(void) {
    @autoreleasepool {
        char folder[] = "/tmp/les-files-XXXXXXXX";
        if (!mkdtemp(folder)) return 1;
        NSString *root = [NSString stringWithUTF8String:folder];
        BOOL ok = check(root);
        if (![NSFileManager.defaultManager removeItemAtPath:root error:nil]) return 1;
        puts(ok ? "Spoon install, update, links, preservation passed" : "Spoon test failed");
        return ok ? 0 : 1;
    }
}
