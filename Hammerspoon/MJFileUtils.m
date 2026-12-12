#import "MJFileUtils.h"
#include <stdio.h>
#include <sys/stat.h>

BOOL MJEnsureDirectoryExists(NSString* dir) {
    return [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                     withIntermediateDirectories:YES
                                                      attributes:nil
                                                           error:NULL];
}

static BOOL directoryAt(NSString *path) {
    struct stat st;
    return lstat(path.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode);
}

static BOOL validSpoon(NSString *path) {
    if (!directoryAt(path)) return NO;
    NSFileManager *files = NSFileManager.defaultManager;
    __block BOOL complete = YES;
    NSDirectoryEnumerator *items = [files enumeratorAtURL:[NSURL fileURLWithPath:path]
        includingPropertiesForKeys:nil options:0 errorHandler:^BOOL(NSURL *url, NSError *error) {
            complete = NO;
            return NO;
        }];
    for (NSURL *child in items) {
        struct stat st;
        if (lstat(child.fileSystemRepresentation, &st) != 0 || (!S_ISREG(st.st_mode) && !S_ISDIR(st.st_mode))) return NO;
    }
    NSString *init = [path stringByAppendingPathComponent:@"init.lua"];
    struct stat attrs;
    return items && complete && lstat(init.fileSystemRepresentation, &attrs) == 0 && S_ISREG(attrs.st_mode);
}

// Never remove the old Spoon before the new copy is complete. An exchange
// leaves the previous version in the hidden, unique backup directory.
BOOL MJInstallSpoon(NSString *source, NSString *directory) {
    if (!source.isAbsolutePath || !directory.isAbsolutePath || ![source.pathExtension isEqualToString:@"spoon"] ||
        !directoryAt(directory) || !validSpoon(source)) return NO;
    NSString *name = source.lastPathComponent;
    NSString *target = [directory stringByAppendingPathComponent:name];
    NSString *root = directory.stringByResolvingSymlinksInPath;
    NSString *resolved = source.stringByResolvingSymlinksInPath;
    if ([root isEqualToString:resolved] || [root hasPrefix:[resolved stringByAppendingString:@"/"]] ||
        [resolved hasPrefix:[root stringByAppendingString:@"/"]]) return NO;

    struct stat st;
    BOOL upgrade = lstat(target.fileSystemRepresentation, &st) == 0;
    if (upgrade ? !validSpoon(target) : errno != ENOENT) return NO;
    NSString *stage = [directory stringByAppendingPathComponent:
        [@".les-backup-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    NSFileManager *files = NSFileManager.defaultManager;
    if (![files createDirectoryAtPath:stage withIntermediateDirectories:NO
                           attributes:@{NSFilePosixPermissions: @0700} error:nil]) return NO;
    NSString *copy = [stage stringByAppendingPathComponent:name];
    BOOL ok = [files copyItemAtPath:source toPath:copy error:nil] && validSpoon(copy) &&
        renamex_np(copy.fileSystemRepresentation, target.fileSystemRepresentation, upgrade ? RENAME_SWAP : RENAME_EXCL) == 0;
    if ((!ok || !upgrade) && ![files removeItemAtPath:stage error:nil]) NSLog(@"LES: cannot clean Spoon staging directory");
    return ok;
}
