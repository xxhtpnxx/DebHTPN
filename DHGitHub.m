#import "DHGitHub.h"
#import "DHStore.h"
#import <CommonCrypto/CommonDigest.h>
#include "DHCore.h"

static NSString *const kCacheFile = @"/var/mobile/Library/Caches/com.htpn.debhtpn/releases.plist";

static id DHKind(id value, Class cls) {
    return [value isKindOfClass:cls] ? value : nil;
}

@implementation DHPackage
- (DHState)state {
    if (!self.installedVersion) return DHStateNotInstalled;
    return dh_release_compare(self.version.UTF8String, self.installedVersion.UTF8String) > 0
        ? DHStateUpdate : DHStateCurrent;
}
@end

@interface DHGitHub () <NSURLSessionTaskDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *cache; // repo -> data, time, etag
@property (nonatomic, strong) NSDate *limitedUntil;
@property (nonatomic, copy) NSString *limitedToken;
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
        config.URLCache = nil;
        _cache = [NSMutableDictionary dictionaryWithContentsOfFile:kCacheFile] ?: [NSMutableDictionary dictionary];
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
        case 429: return @"GitHub từ chối, kiểm tra lại quyền của token";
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

#pragma mark - Luot goi va bo nho dem

// Tra ve YES neu GitHub bao het luot, dong thoi ghi lai gio duoc goi tiep.
- (BOOL)noteLimitFrom:(NSURLResponse *)response {
    NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
    if (![http isKindOfClass:[NSHTTPURLResponse class]]) return NO;
    if (http.statusCode != 403 && http.statusCode != 429) return NO;
    NSString *retry = [http valueForHTTPHeaderField:@"Retry-After"];
    if (retry.doubleValue > 0) {
        self.limitedUntil = [NSDate dateWithTimeIntervalSinceNow:retry.doubleValue];
    } else if ([[http valueForHTTPHeaderField:@"X-RateLimit-Remaining"] isEqualToString:@"0"]) {
        double reset = [http valueForHTTPHeaderField:@"X-RateLimit-Reset"].doubleValue;
        self.limitedUntil = [NSDate dateWithTimeIntervalSince1970:reset];
    } else {
        return NO;
    }
    self.limitedToken = [DHStore token] ?: @"";
    return YES;
}

- (BOOL)isLimited {
    return self.limitedUntil.timeIntervalSinceNow > 0 && [self.limitedToken isEqualToString:[DHStore token] ?: @""];
}

- (NSString *)limitMessage {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = @"HH:mm";
    NSString *hint = [DHStore token].length ? @"" : @" Muốn hết bị giới hạn thì nhập token trong Cài đặt.";
    return [NSString stringWithFormat:@"GitHub hết lượt gọi, thử lại sau %@.%@",
            [formatter stringFromDate:self.limitedUntil], hint];
}

- (void)saveCache {
    [[NSFileManager defaultManager] createDirectoryAtPath:kCacheFile.stringByDeletingLastPathComponent
                              withIntermediateDirectories:YES attributes:nil error:nil];
    [self.cache writeToFile:kCacheFile atomically:YES];
}

- (NSArray *)releasesInData:(NSData *)data {
    return data ? DHKind([NSJSONSerialization JSONObjectWithData:data options:0 error:nil], [NSArray class]) : nil;
}

- (void)checkRepos:(NSArray<NSString *> *)repos
             force:(BOOL)force
        completion:(void (^)(NSArray<DHPackage *> *, NSArray<NSString *> *))completion {
    NSMutableDictionary<NSString *, DHPackage *> *newest = [NSMutableDictionary dictionary];
    NSMutableArray<NSString *> *errors = [NSMutableArray array];
    dispatch_group_t group = dispatch_group_create();
    __block BOOL limited = NO;

    void (^use)(NSString *, NSArray *) = ^(NSString *repo, NSArray *releases) {
        if (![self collectFrom:releases repo:repo into:newest]) {
            [errors addObject:[NSString stringWithFormat:@"%@: chưa có Release nào chứa deb rootless", repo]];
        }
    };

    for (NSString *repo in repos) {
        NSDictionary *entry = DHKind(self.cache[repo], [NSDictionary class]);
        NSArray *cached = [self releasesInData:DHKind(entry[@"data"], [NSData class])];
        NSTimeInterval age = -[DHKind(entry[@"time"], [NSDate class]) timeIntervalSinceNow];
        if (cached && age >= 0 && age < (force ? 20 : 900)) {
            use(repo, cached);
            continue;
        }
        if ([self isLimited]) {
            limited = YES;
            if (cached) use(repo, cached);
            continue;
        }
        NSString *address = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases?per_page=30", repo];
        NSURL *url = [NSURL URLWithString:address];
        if (!url) continue;
        NSMutableURLRequest *request = [[self requestForURL:url accept:@"application/vnd.github+json"] mutableCopy];
        if (cached && entry[@"etag"]) [request setValue:entry[@"etag"] forHTTPHeaderField:@"If-None-Match"];

        dispatch_group_enter(group);
        [[self.session dataTaskWithRequest:request
                         completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
            NSArray *releases = nil;
            if (!error && http.statusCode == 304 && cached) {
                releases = cached;
                NSMutableDictionary *fresh = [entry mutableCopy];
                fresh[@"time"] = [NSDate date];
                self.cache[repo] = fresh;
            } else if (!error && http.statusCode == 200 && (releases = [self releasesInData:data])) {
                NSMutableDictionary *fresh = [@{@"data": data, @"time": [NSDate date]} mutableCopy];
                NSString *etag = [http valueForHTTPHeaderField:@"ETag"];
                if (etag) fresh[@"etag"] = etag;
                self.cache[repo] = fresh;
            } else if (!error && [self noteLimitFrom:response]) {
                limited = YES;
            } else {
                NSString *problem = [self errorForResponse:response error:error] ?: @"Dữ liệu GitHub trả về không đọc được";
                [errors addObject:[NSString stringWithFormat:@"%@: %@", repo, problem]];
            }
            if (releases ?: cached) use(repo, releases ?: cached);
            dispatch_group_leave(group);
        }] resume];
    }

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        for (NSString *repo in self.cache.allKeys) {
            if (![repos containsObject:repo]) [self.cache removeObjectForKey:repo];
        }
        [self saveCache];
        if (limited) [errors insertObject:[self limitMessage] atIndex:0];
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

#pragma mark - Tim repo

- (void)listRepos:(NSString *)base
             page:(NSInteger)page
             into:(NSMutableArray<NSDictionary *> *)all
       completion:(void (^)(NSString *error))completion {
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@&per_page=100&page=%ld", base, (long)page]];
    [[self.session dataTaskWithRequest:[self requestForURL:url accept:@"application/vnd.github+json"]
                     completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!error && [self noteLimitFrom:response]) {
            completion([self limitMessage]);
            return;
        }
        NSString *problem = [self errorForResponse:response error:error];
        NSArray *list = problem ? nil : [self releasesInData:data];
        if (!list) {
            BOOL missing = !error && [(NSHTTPURLResponse *)response statusCode] == 404;
            completion(missing ? @"Không thấy tài khoản GitHub này" : problem ?: @"Dữ liệu GitHub trả về không đọc được");
            return;
        }
        for (id item in list) {
            if (DHKind(item, [NSDictionary class])) [all addObject:item];
        }
        if (list.count == 100 && page < 10) [self listRepos:base page:page + 1 into:all completion:completion];
        else completion(nil);
    }] resume];
}

- (void)scanOwner:(NSString *)owner
             skip:(NSArray<NSString *> *)skip
       completion:(void (^)(NSArray<NSString *> *, NSUInteger, NSString *))completion {
    if ([self isLimited]) {
        completion(nil, 0, [self limitMessage]);
        return;
    }
    NSMutableArray<NSDictionary *> *all = [NSMutableArray array];
    NSString *publicList = [NSString stringWithFormat:@"https://api.github.com/users/%@/repos?type=owner", owner];
    [self listRepos:publicList page:1 into:all completion:^(NSString *error) {
        if (error) {
            completion(nil, 0, error);
            return;
        }
        if (![DHStore token].length) {
            [self findDebsIn:all owner:owner skip:skip completion:completion];
            return;
        }
        // Co token thi them duoc repo private. Loi o buoc nay khong sao, da co danh sach public.
        [self listRepos:@"https://api.github.com/user/repos?affiliation=owner" page:1 into:all completion:^(NSString *ignored) {
            [self findDebsIn:all owner:owner skip:skip completion:completion];
        }];
    }];
}

- (void)findDebsIn:(NSArray<NSDictionary *> *)all
             owner:(NSString *)owner
              skip:(NSArray<NSString *> *)skip
        completion:(void (^)(NSArray<NSString *> *, NSUInteger, NSString *))completion {
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSString *repo in skip) [seen addObject:repo.lowercaseString];
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    NSString *prefix = [owner.lowercaseString stringByAppendingString:@"/"];
    dispatch_group_t group = dispatch_group_create();
    __block NSUInteger withoutDeb = 0, unchecked = 0;

    for (NSDictionary *item in all) {
        NSString *repo = [DHStore normalizedRepo:DHKind(item[@"full_name"], [NSString class]) ?: @""];
        if (!repo || ![repo.lowercaseString hasPrefix:prefix] || [seen containsObject:repo.lowercaseString]) continue;
        [seen addObject:repo.lowercaseString];
        if ([DHKind(item[@"fork"], [NSNumber class]) boolValue]) continue;
        NSURL *url = [NSURL URLWithString:
            [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases?per_page=30", repo]];
        dispatch_group_enter(group);
        [[self.session dataTaskWithRequest:[self requestForURL:url accept:@"application/vnd.github+json"]
                         completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
            NSArray *releases = !error && http.statusCode == 200 ? [self releasesInData:data] : nil;
            if (!releases) {
                if (!error) [self noteLimitFrom:response];
                unchecked++;
            } else if ([self collectFrom:releases repo:repo into:[NSMutableDictionary dictionary]]) {
                [found addObject:repo];
                // Luu lai luon de lan kiem tra ngay sau khong ton them luot goi.
                NSMutableDictionary *entry = [@{@"data": data, @"time": [NSDate date]} mutableCopy];
                NSString *etag = [http valueForHTTPHeaderField:@"ETag"];
                if (etag) entry[@"etag"] = etag;
                self.cache[repo] = entry;
            } else {
                withoutDeb++;
            }
            dispatch_group_leave(group);
        }] resume];
    }

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        NSString *problem = nil;
        if (unchecked) {
            problem = [NSString stringWithFormat:@"Còn %lu repo chưa kiểm tra được. %@", (unsigned long)unchecked,
                       [self isLimited] ? [self limitMessage] : @"Thử tìm lại sau."];
        }
        completion([found sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)], withoutDeb, problem);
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
            dh_restore_tilde(ver);
            DHPackage *old = newest[@(pkg)];
            if (old && dh_version_compare(ver, old.version.UTF8String) <= 0) continue;
            DHPackage *package = [DHPackage new];
            package.repo = repo;
            package.identifier = @(pkg);
            package.version = @(ver);
            package.fileName = name.lastPathComponent;
            package.assetURL = url;
            package.browserURL = DHKind(asset[@"browser_download_url"], [NSString class]);
            package.digest = DHKind(asset[@"digest"], [NSString class]);
            package.size = [DHKind(asset[@"size"], [NSNumber class]) longLongValue];
            newest[package.identifier] = package;
        }
    }
    return found;
}

- (void)download:(DHPackage *)package completion:(void (^)(NSURL *, NSString *))completion {
    BOOL useAPI = [DHStore token].length > 0 || !package.browserURL;
    NSURL *url = [NSURL URLWithString:useAPI ? package.assetURL : package.browserURL];
    if (![url.scheme isEqualToString:@"https"] || ![@[@"api.github.com", @"github.com"] containsObject:url.host ?: @""]) {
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
