// Compile without running the cli entry point, looking up user preferences, or contacting any ports.
#define main unusedCLIEntry
#include "../extensions/ipc/cli/hs.m"
#undef main

static BOOL testPath(NSString *folder) {
    NSString *path = [folder stringByAppendingPathComponent:@".cli.history"];
    if (historyFile(@NO, path) || historyFile(@YES, @42) || historyFile(@YES, @"") ||
        historyFile(@YES, @"relative.lua") || historyFile(@YES, path)) return NO;
    for (NSString *file in @[@"init.lua", @"日本 語.lua", @"custom-configuration.lua", @"x"]) {
        if (![historyFile(@YES, [folder stringByAppendingPathComponent:file]) isEqualToString:path]) return NO;
    }
    if (![historyFile(@YES, @"/x/a") isEqualToString:@"/x/.cli.history"]) return NO;
    if (!historyAccessible(path)) return NO;
    using_history();
    add_history("fixture");
    const char *p = path.fileSystemRepresentation;
    int writeResult = write_history(p);
    int truncateResult = history_truncate_file(p, 20);
    int readResult = read_history(p);
    struct stat info;
    if (lstat(p, &info) != 0) return NO;
    printf("history: write=%d limit=%d read=%d mode=%o\n", writeResult, truncateResult, readResult, info.st_mode & 0777);
    if (writeResult || truncateResult || readResult || !historyAccessible(path) || (info.st_mode & 0077)) return NO;
    NSString *other = [folder stringByAppendingPathComponent:@"other"];
    if (link(p, other.fileSystemRepresentation) != 0 || historyAccessible(path)) return NO;
    if (unlink(p) != 0 || symlink(other.fileSystemRepresentation, p) != 0 || historyAccessible(path)) return NO;
    return YES;
}

static BOOL testReading(void) {
    FILE *fp = tmpfile();
    if (!fp) return NO;
    NSData *data = [NSMutableData dataWithLength:BUFSIZ * 2 + 19];
    BOOL ok = fwrite(data.bytes, 1, data.length, fp) == data.length;
    rewind(fp);
    BOOL exact = [readCommand(fp) isEqualToData:data] && readCommand(fp).length == 0;
    fclose(fp);
    FILE *dir = fopen(".", "r");
    if (!dir) return NO;
    BOOL rejected = readCommand(dir) == nil;
    fclose(dir);
    return ok && exact && rejected;
}

int main(void) {
    @autoreleasepool {
        char template[] = "/tmp/les-history-XXXXXXXX";
        if (!mkdtemp(template)) return 1;
        NSString *folder = [NSString stringWithUTF8String:template].stringByResolvingSymlinksInPath;
        BOOL passed = testPath(folder) && testReading();
        if (![[NSFileManager defaultManager] removeItemAtPath:folder error:nil]) return 1;
        puts(passed ? "cli path and link checks passed" : "cli path or link check failed");
        return passed ? 0 : 1;
    }
}
