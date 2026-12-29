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

static BOOL DHContains(NSArray<NSString *> *list, NSString *repo) {
    for (NSString *item in list) {
        if ([item caseInsensitiveCompare:repo] == NSOrderedSame) return YES;
    }
    return NO;
}

+ (BOOL)addRepos:(NSArray<NSString *> *)repos {
    NSMutableArray<NSString *> *list = [[self repos] mutableCopy];
    NSMutableArray<NSString *> *removed = [[self removedRepos] mutableCopy];
    NSUInteger before = list.count;
    for (NSString *repo in repos) {
        if (!DHContains(list, repo)) [list addObject:repo];
        for (NSString *item in [removed copy]) {
            if ([item caseInsensitiveCompare:repo] == NSOrderedSame) [removed removeObject:item];
        }
    }
    [self setRepos:list];
    [[NSUserDefaults standardUserDefaults] setObject:removed forKey:@"removedRepos"];
    return list.count > before;
}

+ (void)removeRepo:(NSString *)repo {
    NSMutableArray<NSString *> *list = [[self repos] mutableCopy];
    [list removeObject:repo];
    [self setRepos:list];
    if (!DHContains([self removedRepos], repo)) {
        [[NSUserDefaults standardUserDefaults] setObject:[[self removedRepos] arrayByAddingObject:repo]
                                                  forKey:@"removedRepos"];
    }
}

+ (NSArray<NSString *> *)removedRepos {
    return [[NSUserDefaults standardUserDefaults] stringArrayForKey:@"removedRepos"] ?: @[];
}

+ (NSString *)owner {
    return [[NSUserDefaults standardUserDefaults] stringForKey:@"owner"]
        ?: [[self repos].firstObject componentsSeparatedByString:@"/"].firstObject;
}

+ (BOOL)setOwner:(NSString *)owner {
    // Chap nhan ca link https://github.com/ten
    NSString *repo = [self normalizedRepo:[[owner stringByTrimmingCharactersInSet:
        [NSCharacterSet characterSetWithCharactersInString:@"/ \n"]] stringByAppendingString:@"/x"]];
    if (!repo) return NO;
    [[NSUserDefaults standardUserDefaults] setObject:[repo componentsSeparatedByString:@"/"].firstObject forKey:@"owner"];
    return YES;
}

+ (BOOL)autoScan {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"autoScan"];
}

+ (void)setAutoScan:(BOOL)on {
    [[NSUserDefaults standardUserDefaults] setBool:on forKey:@"autoScan"];
}

+ (BOOL)autoScanDue {
    NSDate *last = [[NSUserDefaults standardUserDefaults] objectForKey:@"lastScan"];
    if (![last isKindOfClass:[NSDate class]]) last = nil;
    return [self autoScan] && [self owner].length && (!last || fabs(last.timeIntervalSinceNow) > 86400);
}

+ (void)markScanned {
    [[NSUserDefaults standardUserDefaults] setObject:[NSDate date] forKey:@"lastScan"];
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
