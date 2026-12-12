// Isolated CLI host for test-les-runtime.lua. Run only against a trusted local build.
// Does not register the app, run its startup script, or request OS permissions.
@import Foundation;
@import LuaSkin;
#include <fcntl.h>
#include <sys/wait.h>

// A competing process must see the actual POSIX lock, unlike two Lua calls
// sharing the same descriptor table. Only async-signal-safe calls after fork.
static int lockedElsewhere(lua_State *L) {
    const char *path = luaL_checkstring(L, 1);
    pid_t pid = fork();
    if (pid == 0) {
        int fd = open(path, O_WRONLY | O_NOFOLLOW);
        if (fd < 0) _exit(2);
        struct flock lock = {.l_type = F_WRLCK, .l_whence = SEEK_SET};
        if (fcntl(fd, F_SETLK, &lock) == 0) _exit(0);
        _exit(errno == EACCES || errno == EAGAIN ? 1 : 2);
    }
    int status = 0;
    pid_t child = pid > 0 ? waitpid(pid, &status, 0) : -1;
    if (child < 0 || !WIFEXITED(status) || WEXITSTATUS(status) > 1) return luaL_error(L, "lock probe failed");
    lua_pushboolean(L, WEXITSTATUS(status) == 1);
    return 1;
}

// Matches the conversions used by chooserSetChoices and HSChooser's completion.
static int choiceRoundTrip(lua_State *L) {
    LuaSkin *skin = [LuaSkin sharedWithState:L];
    NSArray *choices = [skin toNSObjectAtIndex:1];
    if (![choices isKindOfClass:NSArray.class]) return luaL_error(L, "invalid chooser rows");
    return [skin pushNSObject:choices];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 3) {
            fprintf(stderr, "usage: test-les-runtime LOCAL_APP SAMPLE_MENU_INI\n");
            return 2;
        }
        char home[] = "/tmp/les-fixture-XXXXXXXX";
        if (!mkdtemp(home)) {
            perror("fixture directory");
            return 1;
        }
        NSFileManager *files = [NSFileManager defaultManager];
        NSString *folder = [files stringWithFileSystemRepresentation:home length:strlen(home)];
        int status = 1;
        if (setenv("HOME", home, 1) == 0) {
            LuaSkin *skin = [LuaSkin sharedWithState:NULL];
            lua_State *L = skin.L;
            lua_pushcfunction(L, lockedElsewhere);
            lua_setglobal(L, "lockedElsewhere");
            lua_pushcfunction(L, choiceRoundTrip);
            lua_setglobal(L, "choiceRoundTrip");
            lua_newtable(L);
            for (int i = 1; i < argc; i++) {
                lua_pushstring(L, argv[i]);
                lua_seti(L, -2, i);
            }
            lua_setglobal(L, "arg");
            if (luaL_dofile(L, "scripts/test-les-runtime.lua") == LUA_OK) {
                status = 0;
            } else {
                fprintf(stderr, "fixture: %s\n", lua_tostring(L, -1) ?: "Lua failure");
            }
        } else {
            perror("test HOME");
        }
        NSError *error = nil;
        if (![files removeItemAtPath:folder error:&error]) {
            fprintf(stderr, "fixture cleanup failed (%ld)\n", (long)error.code);
            return 1;
        }
        return status;
    }
}
