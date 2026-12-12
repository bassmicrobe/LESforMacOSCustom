// Isolated LuaSkin regression test. Never launches the application or Shortcuts.
// See docs/MACOS_AUDIT_2026-12-12.md for the compile command.
#import "HSExecuteLuaIntentHandler.h"
#import <objc/runtime.h>

@interface LESIntentFixture : NSObject
@property(copy) NSString *source;
@property(copy) NSString *result;
@property(copy) NSString *error;
@end
@implementation LESIntentFixture
@end

@interface TestIntentHandler : HSExecuteLuaIntentHandler
@property BOOL permitted;
@end
@implementation TestIntentHandler
- (BOOL)allowsShortcuts { return self.permitted; }
@end

// The command-line test bundle has no registered intent definition. Stub only
// the response factories, keeping the real handler and LuaSkin interpreter.
static void mockResponse(SEL selector, BOOL success) {
    Method method = class_getClassMethod(HSExecuteLuaIntentResponse.class, selector);
    method_setImplementation(method, imp_implementationWithBlock(^id(id self, NSString *value) {
        LESIntentFixture *response = [LESIntentFixture new];
        if (success) response.result = value;
        else response.error = value;
        return response;
    }));
}

static BOOL check(NSString *source, NSString *expected, BOOL background) {
    TestIntentHandler *handler = [TestIntentHandler new];
    handler.permitted = YES;
    LESIntentFixture *request = [LESIntentFixture new];
    request.source = source;
    LuaSkin *skin = [LuaSkin sharedWithState:NULL];
    lua_State *L = skin.L;
    int base = lua_gettop(L);
    lua_pushinteger(L, 7);
    __block int calls = 0;
    __block BOOL valid = NO;
    void (^run)(void) = ^{
        [handler handleExecuteLua:(id)request completion:^(HSExecuteLuaIntentResponse *response) {
            calls++;
            valid = [NSThread isMainThread] && (expected
                ? [response.result isEqualToString:expected] && !response.error
                : response.error.length > 0 && !response.result);
        }];
    };
    if (background) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), run);
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:3];
        while (calls == 0 && limit.timeIntervalSinceNow > 0) {
            [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        }
    } else run();
    BOOL stack = lua_gettop(L) == base + 1 && lua_tointeger(L, -1) == 7;
    lua_settop(L, base);
    printf("completion=%d valid=%d stack=%d\n", calls, valid, stack);
    return calls == 1 && valid && stack;
}

int main(void) {
    @autoreleasepool {
        mockResponse(@selector(successIntentResponseWithResult:), YES);
        mockResponse(@selector(failureIntentResponseWithError:), NO);
        TestIntentHandler *blocked = [TestIntentHandler new];
        LESIntentFixture *request = [LESIntentFixture new];
        request.source = @"changed = true; return 'unexpected'";
        __block BOOL rejected = NO;
        [blocked handleExecuteLua:(id)request completion:^(HSExecuteLuaIntentResponse *response) {
            rejected = ((LESIntentFixture *)response).error.length > 0;
        }];
        LuaSkin *skin = [LuaSkin sharedWithState:NULL];
        lua_State *L = skin.L;
        BOOL ok = lua_getglobal(L, "changed") == LUA_TNIL && rejected;
        lua_pop(L, 1);
        printf("permission=%d\n", ok);
        ok &= check(@"return 'first', 'second'", @"first", NO);
        ok &= check(@"return 11, 12", @"", NO);
        ok &= check(@"return", @"", NO);
        ok &= check(@"error('fixture-error')", nil, NO);
        ok &= check(@"return (", nil, NO);
        ok &= check(@"", nil, NO);
        ok &= check(@"return '音楽 🎧'", @"音楽 🎧", YES);
        return ok ? 0 : 1;
    }
}
