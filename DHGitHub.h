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
@property (nonatomic, copy) NSString *assetURL;
@property (nonatomic, copy) NSString *digest; // "sha256:..." hoac nil
@property (nonatomic, assign) long long size;
@property (nonatomic, readonly) DHState state;
@end

@interface DHGitHub : NSObject
+ (instancetype)shared;
// Cac completion deu chay tren main queue.
- (void)checkRepos:(NSArray<NSString *> *)repos
        completion:(void (^)(NSArray<DHPackage *> *packages, NSArray<NSString *> *errors))completion;
- (void)download:(DHPackage *)package
      completion:(void (^)(NSURL *file, NSString *error))completion;
@end
