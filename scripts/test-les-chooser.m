// Exercise HSChooser selection and resign-key logic without a nib or real events.
#import "HSChooser.h"

@interface TestChooser : HSChooser
@property(nonatomic) NSInteger hides;
@end

@implementation TestChooser
- (void)hide { self.hides += 1; }
@end

static int invalid(lua_State *L) {
    lua_pushboolean(L, lua_istable(L, 1));
    lua_setglobal(L, "invalidCalled");
    return 0;
}

static int completed(lua_State *L) {
    lua_pushstring(L, lua_isnil(L, 1) ? "cancel" : "choice");
    lua_setglobal(L, "result");
    return 0;
}

static BOOL checkSelection(BOOL valid) {
    LuaSkin *skin = [LuaSkin sharedWithState:NULL];
    lua_State *L = skin.L;
    const int top = lua_gettop(L);
    TestChooser *chooser = [[TestChooser alloc] initWithWindow:nil];
    chooser.choicesCallbackRef = LUA_NOREF;
    chooser.currentStaticChoices = @[@{@"text": @"test", @"valid": @(valid)}];
    lua_newtable(L);
    chooser.refTable = luaL_ref(L, LUA_REGISTRYINDEX);
    lua_pushcfunction(L, invalid);
    chooser.invalidCallbackRef = [skin luaRef:chooser.refTable];
    lua_pushcfunction(L, completed);
    chooser.completionCallbackRef = [skin luaRef:chooser.refTable];
    lua_pushnil(L);
    lua_setglobal(L, "result");
    lua_pushnil(L);
    lua_setglobal(L, "invalidCalled");

    [chooser tableView:nil didClickedRow:0];
    lua_getglobal(L, "invalidCalled");
    const BOOL invalidCalled = lua_toboolean(L, -1);
    lua_pop(L, 1);
    const BOOL stayedOpen = chooser.hides == 0;
    [chooser windowDidResignKey:[NSNotification notificationWithName:NSWindowDidResignKeyNotification object:nil]];
    lua_getglobal(L, "result");
    const char *result = lua_tostring(L, -1);
    printf("%s: invalidCallback=%d stayedOpen=%d hides=%ld result=%s\n",
           valid ? "valid" : "loading", invalidCalled, stayedOpen, (long)chooser.hides, result ?: "nil");
    const BOOL ok = result && strcmp(result, valid ? "choice" : "cancel") == 0 &&
        stayedOpen == !valid && invalidCalled == !valid && chooser.hides == 1;
    lua_pop(L, 1);
    luaL_unref(L, LUA_REGISTRYINDEX, chooser.refTable);
    return ok && lua_gettop(L) == top;
}

int main(void) {
    @autoreleasepool {
        const BOOL loading = checkSelection(NO);
        const BOOL choice = checkSelection(YES);
        return loading && choice ? 0 : 1;
    }
}
