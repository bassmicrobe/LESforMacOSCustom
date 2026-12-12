// Compile with: xcrun clang -fobjc-arc -fmodules -framework Foundation -framework Security scripts/test-les-keychain.m -o <temp>/keytest
// No Security operations are called: inject a tiny in-memory SecItem stand-in.
@import Foundation;
@import Security;
#import "../extensions/host/LESOpenAIKey.h"

static NSData *stored;
static NSDictionary *identity;
static OSStatus readError;
static BOOL mismatch;
static int deletes;
static OSStatus add(CFDictionaryRef attrs, CFTypeRef *unused) {
    NSDictionary *item = (__bridge NSDictionary *)attrs;
    assert(item[(__bridge id)kSecClass] == (__bridge id)kSecClassGenericPassword);
    assert([item[(__bridge id)kSecAttrService] isEqualToString:@"Live Enhancement Suite Custom OpenAI"]);
    assert([item[(__bridge id)kSecAttrAccount] length] == 36);
    if (stored) return errSecDuplicateItem;
    stored = item[(__bridge id)kSecValueData];
    identity = item;
    return errSecSuccess;
}

static void checkLookup(NSDictionary *query) {
    for (id key in @[(__bridge id)kSecClass, (__bridge id)kSecAttrService, (__bridge id)kSecAttrAccount]) {
        assert([query[key] isEqual:identity[key]]);
    }
}

static OSStatus readItem(CFDictionaryRef query, CFTypeRef *result) {
    checkLookup((__bridge NSDictionary *)query);
    if (readError) return readError;
    if (!stored) return errSecItemNotFound;
    NSData *value = mismatch ? [NSData data] : stored;
    *result = CFBridgingRetain(value);
    return errSecSuccess;
}

static OSStatus removeItem(CFDictionaryRef query) {
    checkLookup((__bridge NSDictionary *)query);
    deletes++;
    if (!stored) return errSecItemNotFound;
    stored = nil;
    return errSecSuccess;
}

int main(void) {
    @autoreleasepool {
        LESKeyStore api = { add, readItem, removeItem };
        NSString *key = @"fixture%value";
        assert(!LESKeyRun(api, @"read", @"", nil));
        assert(!LESKeyRun(api, @"delete", @"unknown", nil));
        assert(!LESKeyRun(api, @"add", nil, @"x\ny"));
        assert(!stored && !deletes);
        NSString *ref = LESKeyRun(api, @"add", nil, key);
        assert(ref && [LESKeyRun(api, @"read", ref, nil) isEqualToString:key]);
        assert(!LESKeyRun(api, @"add", nil, @"replacement"));
        assert(!deletes && [LESKeyRun(api, @"read", ref, nil) isEqualToString:key]);
        assert(LESKeyRun(api, @"delete", ref, nil));
        assert(!stored && deletes == 1);
        mismatch = YES;
        assert(!LESKeyRun(api, @"add", nil, key));
        assert(!stored && deletes == 2);
        mismatch = NO;
        readError = errSecAuthFailed;
        assert(!LESKeyRun(api, @"add", nil, key));
        assert(!stored && deletes == 3);
        puts("Mock store: exact retrieval, duplicate, mismatch, refusal and cleanup passed.");
    }
    return 0;
}
