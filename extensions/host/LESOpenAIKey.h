// SPDX-License-Identifier: MIT
// Restricted to a dedicated service and a freshly generated account for each
// credential. Never update an existing item before the INI revision commits.
@import Foundation;
@import Security;

typedef struct {
    OSStatus (*add)(CFDictionaryRef, CFTypeRef *);
    OSStatus (*read)(CFDictionaryRef, CFTypeRef *);
    OSStatus (*remove)(CFDictionaryRef);
} LESKeyStore;

static BOOL LESKeyValid(NSString *key) {
    if (!key.length || key.length > 1024) return NO;
    for (NSUInteger i = 0; i < key.length; i++) {
        unichar c = [key characterAtIndex:i];
        if (c < 33 || c > 126) return NO;
    }
    return YES;
}

static NSData *LESKeyRead(LESKeyStore store, NSDictionary *item) {
    NSDictionary *query = @{
        (__bridge id)kSecClass: item[(__bridge id)kSecClass],
        (__bridge id)kSecAttrService: item[(__bridge id)kSecAttrService],
        (__bridge id)kSecAttrAccount: item[(__bridge id)kSecAttrAccount],
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
        (__bridge id)kSecReturnData: @YES,
    };
    CFTypeRef result = NULL;
    OSStatus status = store.read((__bridge CFDictionaryRef)query, &result);
    id data = CFBridgingRelease(result);
    return status == errSecSuccess && [data isKindOfClass:NSData.class] ? data : nil;
}

static NSString *LESKeyRun(LESKeyStore store, NSString *action, NSString *ref, NSString *key) {
    BOOL adding = [action isEqualToString:@"add"];
    if (adding ? (ref || !LESKeyValid(key)) : (key || !ref || ![[NSUUID alloc] initWithUUIDString:ref])) {
        return nil;
    }
    NSString *account = adding ? NSUUID.UUID.UUIDString : ref;
    NSDictionary *item = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: @"Live Enhancement Suite Custom OpenAI",
        (__bridge id)kSecAttrAccount: account,
    };
    if (adding) {
        NSData *data = [key dataUsingEncoding:NSUTF8StringEncoding];
        NSMutableDictionary *attributes = [item mutableCopy];
        attributes[(__bridge id)kSecValueData] = data;
        if (store.add((__bridge CFDictionaryRef)attributes, NULL) != errSecSuccess) return nil;
        if ([LESKeyRead(store, item) isEqualToData:data]) return account;
        OSStatus cleanup = store.remove((__bridge CFDictionaryRef)item);
        if (cleanup != errSecSuccess && cleanup != errSecItemNotFound) {
            NSLog(@"LES: unable to remove unverified Keychain item (%d)", (int)cleanup);
        }
        return nil;
    }
    if ([action isEqualToString:@"read"]) {
        NSData *data = LESKeyRead(store, item);
        if (!data) return nil;
        NSString *value = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        return LESKeyValid(value) ? value : nil;
    }
    if ([action isEqualToString:@"delete"]) {
        OSStatus status = store.remove((__bridge CFDictionaryRef)item);
        return status == errSecSuccess || status == errSecItemNotFound ? @"" : nil;
    }
    return nil;
}
