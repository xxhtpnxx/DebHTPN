#import <Foundation/Foundation.h>

// Danh sach repo luu trong NSUserDefaults, token GitHub luu trong Keychain.
@interface DHStore : NSObject
+ (NSArray<NSString *> *)repos;
+ (void)setRepos:(NSArray<NSString *> *)repos;
+ (NSString *)normalizedRepo:(NSString *)input; // nil neu sai dinh dang
+ (NSString *)token;
+ (BOOL)setToken:(NSString *)token; // nil hoac rong = xoa
@end
