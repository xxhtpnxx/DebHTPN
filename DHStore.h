#import <Foundation/Foundation.h>

// Danh sach repo luu trong NSUserDefaults, token GitHub luu trong Keychain.
@interface DHStore : NSObject
+ (NSArray<NSString *> *)repos;
+ (void)setRepos:(NSArray<NSString *> *)repos;
+ (NSString *)normalizedRepo:(NSString *)input; // nil neu sai dinh dang
+ (BOOL)addRepos:(NSArray<NSString *> *)repos; // bo qua repo da co, YES neu co repo moi
+ (void)removeRepo:(NSString *)repo; // nho lai de tu dong tim khong them lai

// Ten tai khoan GitHub dung khi tim repo. nil neu chua biet.
+ (NSString *)owner;
+ (BOOL)setOwner:(NSString *)owner; // NO neu ten khong hop le

+ (NSArray<NSString *> *)removedRepos;
+ (BOOL)autoScan;
+ (void)setAutoScan:(BOOL)on;
+ (BOOL)autoScanDue; // dang bat va lan tim truoc da qua 24 gio
+ (void)markScanned;

+ (NSString *)token;
+ (BOOL)setToken:(NSString *)token; // nil hoac rong = xoa
@end
