#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, DHState) {
    DHStateUpdate = 0,
    DHStateNotInstalled,
    DHStateCurrent,
};

@interface DHPackage : NSObject
@property (nonatomic, copy) NSString *repo;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *installedVersion; // nil neu chua cai
@property (nonatomic, copy) NSString *fileName;
@property (nonatomic, copy) NSString *assetURL;   // qua API, dung khi co token
@property (nonatomic, copy) NSString *browserURL; // link cong khai, khong ton luot goi API
@property (nonatomic, copy) NSString *digest; // "sha256:..." hoac nil
@property (nonatomic, assign) long long size;
@property (nonatomic, readonly) DHState state;
@end

@interface DHGitHub : NSObject
+ (instancetype)shared;
// Cac completion deu chay tren main queue.
// force = NO: ket qua duoi 15 phut thi dung lai, khong goi GitHub.
- (void)checkRepos:(NSArray<NSString *> *)repos
             force:(BOOL)force
        completion:(void (^)(NSArray<DHPackage *> *packages, NSArray<NSString *> *errors))completion;
// Tim cac repo cua owner co deb rootless trong Release, bo qua fork va cac repo trong skip.
// found la nil neu khong lay duoc danh sach. error co the khac nil khi chi kiem tra duoc mot phan.
- (void)scanOwner:(NSString *)owner
             skip:(NSArray<NSString *> *)skip
       completion:(void (^)(NSArray<NSString *> *found, NSUInteger withoutDeb, NSString *error))completion;
- (void)download:(DHPackage *)package
      completion:(void (^)(NSURL *file, NSString *error))completion;
@end
