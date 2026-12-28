#import "DHStore.h"
#import <Security/Security.h>

static NSString *const kRepos = @"repos";

@implementation DHStore

+ (NSArray<NSString *> *)repos {
    return [[NSUserDefaults standardUserDefaults] stringArrayForKey:kRepos] ?: @[];
}

+ (void)setRepos:(NSArray<NSString *> *)repos {
    [[NSUserDefaults standardUserDefaults] setObject:repos forKey:kRepos];
}

+ (NSString *)normalizedRepo:(NSString *)input {
    NSString *s = [input stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    for (NSString *prefix in @[@"https://", @"http://", @"www.", @"github.com/"]) {
        if ([s.lowercaseString hasPrefix:prefix]) s = [s substringFromIndex:prefix.length];
    }
    NSArray<NSString *> *parts = [s componentsSeparatedByString:@"/"];
    if (parts.count < 2) return nil;
    NSString *name = parts[1];
    if ([name hasSuffix:@".git"]) name = [name substringToIndex:name.length - 4];
    NSString *repo = [NSString stringWithFormat:@"%@/%@", parts[0], name];
    NSPredicate *valid = [NSPredicate predicateWithFormat:@"SELF MATCHES %@", @"[A-Za-z0-9-]+/[A-Za-z0-9_.-]+"];
    return [valid evaluateWithObject:repo] ? repo : nil;
}

+ (NSMutableDictionary *)query {
    return [@{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: @"com.htpn.debhtpn",
        (__bridge id)kSecAttrAccount: @"github-token",
    } mutableCopy];
}

+ (NSString *)token {
    NSMutableDictionary *q = [self query];
    q[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &result) != errSecSuccess) return nil;
    NSData *data = CFBridgingRelease(result);
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

+ (BOOL)setToken:(NSString *)token {
    NSString *t = [token stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    OSStatus del = SecItemDelete((__bridge CFDictionaryRef)[self query]);
    if (t.length == 0) return del == errSecSuccess || del == errSecItemNotFound;
    NSMutableDictionary *q = [self query];
    q[(__bridge id)kSecValueData] = [t dataUsingEncoding:NSUTF8StringEncoding];
    q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)q, NULL) == errSecSuccess;
}

@end
