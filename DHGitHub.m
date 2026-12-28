#import "DHGitHub.h"
#import "DHStore.h"
#import <CommonCrypto/CommonDigest.h>
#include "DHCore.h"

static id DHKind(id value, Class cls) {
    return [value isKindOfClass:cls] ? value : nil;
}

@implementation DHPackage
- (DHState)state {
    if (!self.installedVersion) return DHStateNotInstalled;
    return dh_version_compare(self.version.UTF8String, self.installedVersion.UTF8String) > 0
        ? DHStateUpdate : DHStateCurrent;
}
@end

@interface DHGitHub () <NSURLSessionTaskDelegate>
@property (nonatomic, strong) NSURLSession *session;
@end

@implementation DHGitHub

+ (instancetype)shared {
    static DHGitHub *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [DHGitHub new]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        config.timeoutIntervalForRequest = 30;
        _session = [NSURLSession sessionWithConfiguration:config
                                                 delegate:self
                                            delegateQueue:[NSOperationQueue mainQueue]];
    }
    return self;
}

// File deb nam o may chu khac: khong gui kem token khi bi chuyen huong ra ngoai api.github.com.
- (void)URLSession:(NSURLSession *)session
                          task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response
                    newRequest:(NSURLRequest *)request
             completionHandler:(void (^)(NSURLRequest *))completionHandler {
    NSMutableURLRequest *next = [request mutableCopy];
    if (![next.URL.scheme isEqualToString:@"https"]) {
        completionHandler(nil);
        return;
    }
    if (![next.URL.host isEqualToString:@"api.github.com"]) {
        [next setValue:nil forHTTPHeaderField:@"Authorization"];
    }
    completionHandler(next);
}

- (NSURLRequest *)requestForURL:(NSURL *)url accept:(NSString *)accept {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setValue:accept forHTTPHeaderField:@"Accept"];
    [request setValue:@"DebHTPN" forHTTPHeaderField:@"User-Agent"];
    NSString *token = [DHStore token];
    if (token.length && [url.scheme isEqualToString:@"https"] && [url.host isEqualToString:@"api.github.com"]) {
        [request setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    }
    return request;
}

- (NSString *)errorForResponse:(NSURLResponse *)response error:(NSError *)error {
    if (error) return error.localizedDescription;
    NSInteger code = [(NSHTTPURLResponse *)response statusCode];
    switch (code) {
        case 200: return nil;
        case 401: return @"Token GitHub sai hoặc đã hết hạn";
        case 403:
        case 429: return @"GitHub từ chối: hết lượt gọi hoặc token thiếu quyền. Thử lại sau hoặc kiểm tra token";
        case 404: return @"Không thấy repo. Nếu repo private thì cần token";
        default: return [NSString stringWithFormat:@"GitHub trả về lỗi %ld", (long)code];
    }
}

+ (NSString *)dpkgStatus {
    for (NSString *path in @[@"/var/jb/var/lib/dpkg/status", @"/var/jb/Library/dpkg/status"]) {
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (!data.length) continue;
        // Mot so goi co ky tu khong phai UTF-8, Latin-1 thi luon doc duoc.
        return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
            ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    }
    return nil;
}

- (void)checkRepos:(NSArray<NSString *> *)repos
        completion:(void (^)(NSArray<DHPackage *> *, NSArray<NSString *> *))completion {
    NSMutableDictionary<NSString *, DHPackage *> *newest = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *errors = [NSMutableArray array];
    dispatch_group_t group = dispatch_group_create();

    for (NSString *repo in repos) {
        NSString *address = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases?per_page=30", repo];
        NSURL *url = [NSURL URLWithString:address];
        if (!url) continue;
        dispatch_group_enter(group);
        [[self.session dataTaskWithRequest:[self requestForURL:url accept:@"application/vnd.github+json"]
                         completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSString *problem = [self errorForResponse:response error:error];
            NSArray *releases = nil;
            if (!problem) {
                releases = DHKind([NSJSONSerialization JSONObjectWithData:data ?: [NSData data] options:0 error:nil],
                                  [NSArray class]);
                if (!releases) problem = @"Dữ liệu GitHub trả về không đọc được";
            }
            if (problem) {
                [errors addObject:[NSString stringWithFormat:@"%@: %@", repo, problem]];
            } else if (![self collectFrom:releases repo:repo into:newest]) {
                [errors addObject:[NSString stringWithFormat:@"%@: chưa có Release nào chứa deb rootless", repo]];
            }
            dispatch_group_leave(group);
        }] resume];
    }

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        NSString *status = [DHGitHub dpkgStatus];
        if (!status) [errors addObject:@"Không đọc được danh sách gói đã cài (dpkg status)"];
        char version[256];
        for (DHPackage *package in newest.allValues) {
            if (status && dh_installed_version(status.UTF8String, package.identifier.UTF8String, version, sizeof(version))) {
                package.installedVersion = @(version);
            }
        }
        NSArray *sorted = [newest.allValues sortedArrayUsingComparator:^NSComparisonResult(DHPackage *a, DHPackage *b) {
            if (a.state != b.state) return a.state < b.state ? NSOrderedAscending : NSOrderedDescending;
            return [a.identifier caseInsensitiveCompare:b.identifier];
        }];
        completion(sorted, errors);
    });
}

- (BOOL)collectFrom:(NSArray *)releases
               repo:(NSString *)repo
               into:(NSMutableDictionary<NSString *, DHPackage *> *)newest {
    BOOL found = NO;
    for (id item in releases) {
        NSDictionary *release = DHKind(item, [NSDictionary class]);
        if ([DHKind(release[@"draft"], [NSNumber class]) boolValue]) continue;
        for (id entry in DHKind(release[@"assets"], [NSArray class])) {
            NSDictionary *asset = DHKind(entry, [NSDictionary class]);
            NSString *name = DHKind(asset[@"name"], [NSString class]);
            NSString *url = DHKind(asset[@"url"], [NSString class]);
            char pkg[256], ver[256], arch[256];
            if (!name || !url || !dh_parse_deb_name(name.UTF8String, pkg, ver, arch, 256)) continue;
            if (strcmp(arch, "iphoneos-arm64") != 0) continue; // chi lay ban rootless
            found = YES;
            DHPackage *old = newest[@(pkg)];
            if (old && dh_version_compare(ver, old.version.UTF8String) <= 0) continue;
            DHPackage *package = [DHPackage new];
            package.repo = repo;
            package.identifier = @(pkg);
            package.version = @(ver);
            package.fileName = name.lastPathComponent;
            package.assetURL = url;
            package.digest = DHKind(asset[@"digest"], [NSString class]);
            package.size = [DHKind(asset[@"size"], [NSNumber class]) longLongValue];
            newest[package.identifier] = package;
        }
    }
    return found;
}

- (void)download:(DHPackage *)package completion:(void (^)(NSURL *, NSString *))completion {
    NSURL *url = [NSURL URLWithString:package.assetURL];
    if (![url.scheme isEqualToString:@"https"] || ![url.host isEqualToString:@"api.github.com"]) {
        completion(nil, @"Địa chỉ tải không hợp lệ");
        return;
    }
    [[self.session dataTaskWithRequest:[self requestForURL:url accept:@"application/octet-stream"]
                     completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *problem = [self errorForResponse:response error:error] ?: [self problemWithData:data package:package];
        if (problem) {
            completion(nil, problem);
            return;
        }
        NSURL *folder = [NSURL fileURLWithPath:@"/var/mobile/Documents/DebHTPN" isDirectory:YES];
        NSURL *file = [folder URLByAppendingPathComponent:package.fileName];
        NSError *writeError = nil;
        [[NSFileManager defaultManager] createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
        if ([data writeToURL:file options:NSDataWritingAtomic error:&writeError]) {
            completion(file, nil);
        } else {
            completion(nil, writeError.localizedDescription);
        }
    }] resume];
}

- (NSString *)problemWithData:(NSData *)data package:(DHPackage *)package {
    if (data.length < 8 || memcmp(data.bytes, "!<arch>\n", 8) != 0) return @"File tải về không phải deb";
    if (package.size > 0 && (long long)data.length != package.size) return @"File tải về bị thiếu dữ liệu";
    if ([package.digest hasPrefix:@"sha256:"]) {
        unsigned char hash[CC_SHA256_DIGEST_LENGTH];
        CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
        NSMutableString *hex = [NSMutableString stringWithString:@"sha256:"];
        for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", hash[i]];
        if (![hex isEqualToString:package.digest.lowercaseString]) return @"Mã SHA-256 không khớp, đã bỏ file";
    }
    return nil;
}

@end
