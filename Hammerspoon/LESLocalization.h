#import <AppKit/AppKit.h>

static inline void LESActivate(void) {
    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
}

// The menu language is not available before Lua starts. Native recovery
// prompts and the standalone helper follow the user's preferred language.
static inline NSString *LESLocalized(NSString *english, NSString *japanese) {
    return [NSLocale.preferredLanguages.firstObject hasPrefix:@"ja"] ? japanese : english;
}
