//
//  HSExecuteLuaIntentHandler.m
//  Hammerspoon
//
//  Created by Chris Jones on 28/10/2021.
//  Copyright © 2021 Hammerspoon. All rights reserved.
//

#import "HSExecuteLuaIntentHandler.h"

@implementation HSExecuteLuaIntentHandler
- (BOOL)allowsShortcuts {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"LESAllowShortcuts"];
}

-(void)handleExecuteLua:(HSExecuteLuaIntent *)intent completion:(void (^)(HSExecuteLuaIntentResponse * _Nonnull))completion {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self handleExecuteLua:intent completion:completion];
        });
        return;
    }
    if (![self allowsShortcuts]) {
        completion([HSExecuteLuaIntentResponse failureIntentResponseWithError:
            @"LES: Lua Shortcuts are disabled (LESAllowShortcuts)."]);
        return;
    }
    NSData *source = [intent.source dataUsingEncoding:NSUTF8StringEncoding];
    if (!source.length) {
        completion([HSExecuteLuaIntentResponse failureIntentResponseWithError:@"No Lua source provided"]);
        return;
    }

    // A Shortcut returns one string. Leave neither extra results nor an error
    // on the shared interpreter's stack, even when an existing frame is active.
    LuaSkin *skin = [LuaSkin sharedWithState:NULL];
    lua_State *L = skin.L;
    const int base = lua_gettop(L);
    int result = luaL_loadbufferx(L, source.bytes, source.length, "=Shortcut", "t");
    if (result == LUA_OK) result = lua_pcall(L, 0, 1, 0);
    NSString *output = @"";
    if (result == LUA_OK && lua_type(L, -1) == LUA_TSTRING) {
        output = [skin toNSObjectAtIndex:-1] ?: @"";
    }
    lua_settop(L, base);

    if (result == LUA_OK) {
        completion([HSExecuteLuaIntentResponse successIntentResponseWithResult:output]);
    } else {
        NSLog(@"HSExecuteLuaIntent failed (Lua status %d)", result);
        completion([HSExecuteLuaIntentResponse failureIntentResponseWithError:@"Lua execution failed"]);
    }
}

-(void)resolveSourceForExecuteLua:(HSExecuteLuaIntent *)intent withCompletion:(void (^)(HSExecuteLuaSourceResolutionResult * _Nonnull))completion {
    if (!intent.source.length) {
        completion([HSExecuteLuaSourceResolutionResult unsupportedForReason:HSExecuteLuaSourceUnsupportedReasonNoLua]);
    } else {
        completion([HSExecuteLuaSourceResolutionResult successWithResolvedString:intent.source]);
    }
}
@end
