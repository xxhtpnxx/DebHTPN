#import "DHListController.h"
#import "DHGitHub.h"
#import "DHSettingsController.h"
#import "DHStore.h"

@interface DHListController ()
@property (nonatomic, copy) NSArray<DHPackage *> *packages;
@property (nonatomic, copy) NSArray<NSString *> *errors;
@property (nonatomic, copy) NSString *downloadingID;
@property (nonatomic, assign) BOOL checking;
@property (nonatomic, assign) BOOL checkAgain;
@property (nonatomic, assign) BOOL scanning;
@end

@implementation DHListController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"DebHTPN";
    self.packages = @[];
    self.errors = @[];
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(openSettings)];
    self.navigationItem.rightBarButtonItem.accessibilityLabel = @"Cài đặt";
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(forceCheck) forControlEvents:UIControlEventValueChanged];
    // Mo lai app (vi du vua cai xong trong Sileo) thi kiem tra lai.
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(check)
                                                 name:UIApplicationWillEnterForegroundNotification
                                               object:nil];
    [self check];
}

- (void)openSettings {
    DHSettingsController *settings = [[DHSettingsController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    __weak typeof(self) weakSelf = self;
    settings.onChange = ^{ [weakSelf check]; };
    [self.navigationController pushViewController:settings animated:YES];
}

- (void)forceCheck {
    [self checkForcing:YES];
}

- (void)check {
    [self checkForcing:NO];
}

- (void)checkForcing:(BOOL)force {
    if (self.checking) {
        self.checkAgain = YES;
        return;
    }
    self.checking = YES;
    [self.tableView reloadData];
    [[DHGitHub shared] checkRepos:[DHStore repos] force:force completion:^(NSArray<DHPackage *> *packages, NSArray<NSString *> *errors) {
        self.checking = NO;
        self.packages = packages;
        self.errors = errors;
        [self.refreshControl endRefreshing];
        [self.tableView reloadData];
        if (self.checkAgain) {
            self.checkAgain = NO;
            [self check];
        } else if ([DHStore autoScanDue]) {
            [self autoScan];
        }
    }];
}

// Moi ngay mot lan: tu them repo moi co deb. Repo ban da xoa thi khong them lai.
- (void)autoScan {
    if (self.scanning) return;
    self.scanning = YES;
    NSArray *skip = [[DHStore repos] arrayByAddingObjectsFromArray:[DHStore removedRepos]];
    [[DHGitHub shared] scanOwner:[DHStore owner] skip:skip
                      completion:^(NSArray<NSString *> *found, NSUInteger withoutDeb, NSString *error) {
        self.scanning = NO;
        if (!error) [DHStore markScanned];
        if (found.count && [DHStore addRepos:found]) [self check];
    }];
}

#pragma mark - Bang

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? self.packages.count : self.errors.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 1) return self.errors.count ? @"Cần xem lại" : nil;
    return self.packages.count ? @"Tweak" : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) return nil;
    if (self.checking) return @"Đang kiểm tra GitHub…";
    if ([DHStore repos].count == 0) return @"Chưa có repo. Bấm bánh răng để thêm.";
    return self.packages.count ? @"Bấm vào tweak để tải deb. Kéo xuống để kiểm tra lại." : nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"row"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"row"];
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.numberOfLines = 0;
    cell.accessoryView = nil;

    if (indexPath.section == 1) {
        cell.textLabel.text = self.errors[indexPath.row];
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        cell.detailTextLabel.text = nil;
        cell.imageView.image = [UIImage systemImageNamed:@"exclamationmark.triangle"];
        cell.imageView.tintColor = [UIColor systemOrangeColor];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    DHPackage *package = self.packages[indexPath.row];
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    cell.textLabel.text = package.identifier;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    switch (package.state) {
        case DHStateUpdate:
            cell.detailTextLabel.text = [NSString stringWithFormat:@"Có bản mới: %@ → %@", package.installedVersion, package.version];
            cell.imageView.image = [UIImage systemImageNamed:@"arrow.down.circle.fill"];
            cell.imageView.tintColor = [UIColor systemBlueColor];
            break;
        case DHStateNotInstalled:
            cell.detailTextLabel.text = [NSString stringWithFormat:@"Chưa cài: %@", package.version];
            cell.imageView.image = [UIImage systemImageNamed:@"plus.circle"];
            cell.imageView.tintColor = [UIColor systemGrayColor];
            break;
        case DHStateCurrent:
            cell.detailTextLabel.text = [NSString stringWithFormat:@"Đã mới nhất: %@", package.installedVersion];
            cell.imageView.image = [UIImage systemImageNamed:@"checkmark.circle.fill"];
            cell.imageView.tintColor = [UIColor systemGreenColor];
            break;
    }
    if ([package.identifier isEqualToString:self.downloadingID]) {
        UIActivityIndicatorView *spinner =
            [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating];
        cell.accessoryView = spinner;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section != 0 || self.downloadingID) return;
    DHPackage *package = self.packages[indexPath.row];
    self.downloadingID = package.identifier;
    [tableView reloadData];
    [[DHGitHub shared] download:package completion:^(NSURL *file, NSString *error) {
        self.downloadingID = nil;
        [self.tableView reloadData];
        if (file) [self offerInstall:file package:package];
        else [self showMessage:error title:@"Không tải được"];
    }];
}

#pragma mark - Cai dat

- (void)offerInstall:(NSURL *)file package:(DHPackage *)package {
    NSString *message = [NSString stringWithFormat:@"%@\nPhiên bản %@\nTừ repo %@", package.identifier, package.version, package.repo];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Đã tải xong, cài bằng gì?"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Sileo (chọn trong bảng chia sẻ)"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file]
                                                                            applicationActivities:nil];
        // Icon AirDrop tung lam app vang khi GPU khong khoi tao duoc.
        share.excludedActivityTypes = @[UIActivityTypeAirDrop];
        share.popoverPresentationController.sourceView = self.view;
        [self presentViewController:share animated:YES completion:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Filza"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *path = [file.path stringByAddingPercentEncodingWithAllowedCharacters:
                          [NSCharacterSet URLPathAllowedCharacterSet]];
        NSURL *url = [NSURL URLWithString:[@"filza://view" stringByAppendingString:path]];
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:^(BOOL opened) {
            if (!opened) [self showMessage:file.path title:@"Không mở được Filza. File nằm ở"];
        }];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Để sau" style:UIAlertActionStyleCancel handler:nil]];
    [self.navigationController presentViewController:alert animated:YES completion:nil];
}

- (void)showMessage:(NSString *)message title:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self.navigationController presentViewController:alert animated:YES completion:nil];
}

@end
