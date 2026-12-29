#import "DHSettingsController.h"
#import "DHGitHub.h"
#import "DHStore.h"

enum { kRepos, kAuto, kToken, kSectionCount };

@interface DHSettingsController ()
@property (nonatomic, assign) BOOL scanning;
@end

@implementation DHSettingsController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Cài đặt";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
}

- (void)changed {
    [self.tableView reloadData];
    if (self.onChange) self.onChange();
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return kSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == kRepos ? [DHStore repos].count + 2 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"Repo GitHub", @"Tự động", @"Token GitHub"][section];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == kRepos) return @"Vuốt sang trái để xóa repo.";
    if (section == kAuto) return @"Mỗi ngày tìm một lần khi mở app. Repo bạn đã xóa sẽ không bị thêm lại.";
    return @"Có token thì ít bị GitHub giới hạn lượt gọi. Repo private: tạo fine-grained token, chọn repo cần dùng, quyền Contents: Read-only. "
           @"Token lưu trong Keychain của máy.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"row"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"row"];
    NSArray<NSString *> *repos = [DHStore repos];
    cell.textLabel.textColor = self.view.tintColor;
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    if (indexPath.section == kAuto) {
        UISwitch *toggle = [UISwitch new];
        toggle.on = [DHStore autoScan];
        [toggle addTarget:self action:@selector(toggleAuto:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.text = @"Tự thêm repo mới có deb";
        cell.textLabel.textColor = [UIColor labelColor];
    } else if (indexPath.section == kToken) {
        cell.textLabel.text = [DHStore token].length ? @"Đã lưu token (bấm để đổi hoặc xóa)" : @"Nhập token";
    } else if (indexPath.row < (NSInteger)repos.count) {
        cell.textLabel.text = repos[indexPath.row];
        cell.textLabel.textColor = [UIColor labelColor];
    } else if (indexPath.row == (NSInteger)repos.count) {
        cell.textLabel.text = @"Thêm repo";
    } else {
        cell.textLabel.text = self.scanning ? @"Đang tìm trên GitHub…" : @"Tìm tất cả repo có deb";
        if (self.scanning) {
            UIActivityIndicatorView *spinner =
                [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
            [spinner startAnimating];
            cell.accessoryView = spinner;
        }
    }
    return cell;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == kRepos && indexPath.row < (NSInteger)[DHStore repos].count;
}

- (void)tableView:(UITableView *)tableView
    commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
     forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) return;
    [DHStore removeRepo:[DHStore repos][indexPath.row]];
    [self changed];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSInteger count = [DHStore repos].count;
    if (indexPath.section == kToken) [self editToken];
    else if (indexPath.section == kRepos && indexPath.row == count) [self addRepo];
    else if (indexPath.section == kRepos && indexPath.row == count + 1 && !self.scanning) [self askOwner];
}

#pragma mark - Tim repo

- (void)toggleAuto:(UISwitch *)toggle {
    [DHStore setAutoScan:toggle.on];
    if (toggle.on && ![DHStore owner].length) [self askOwner];
}

- (void)askOwner {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Tìm tất cả repo"
                                                                   message:@"Tên tài khoản GitHub. App chỉ thêm repo có deb rootless trong Release."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [DHStore owner];
        field.placeholder = @"xxhtpnxx";
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Tìm" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if ([DHStore setOwner:weakAlert.textFields.firstObject.text ?: @""]) [self scan];
        else [self showError:@"Tên tài khoản không đúng. Ví dụ: xxhtpnxx"];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)scan {
    self.scanning = YES;
    [self.tableView reloadData];
    [[DHGitHub shared] scanOwner:[DHStore owner] skip:[DHStore repos]
                      completion:^(NSArray<NSString *> *found, NSUInteger withoutDeb, NSString *error) {
        self.scanning = NO;
        if (!found) {
            [self.tableView reloadData];
            [self showError:error];
            return;
        }
        if (!error) [DHStore markScanned];
        [DHStore addRepos:found];
        [self changed];
        NSMutableArray<NSString *> *lines = [NSMutableArray array];
        for (NSString *repo in found) [lines addObject:repo.lastPathComponent];
        if (withoutDeb) [lines addObject:[NSString stringWithFormat:@"Bỏ qua %lu repo không có deb rootless trong Release.", (unsigned long)withoutDeb]];
        if (error) [lines addObject:error];
        NSString *title = found.count ? [NSString stringWithFormat:@"Đã thêm %lu repo", (unsigned long)found.count]
                                      : @"Không có repo mới để thêm";
        [self showTitle:title message:[lines componentsJoinedByString:@"\n"]];
    }];
}

#pragma mark - Them repo, token

- (void)addRepo {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Thêm repo"
                                                                   message:@"Dán link GitHub hoặc nhập dạng ten/repo"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"xxhtpnxx/DebHTPN";
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.keyboardType = UIKeyboardTypeURL;
    }];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Thêm" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *repo = [DHStore normalizedRepo:weakAlert.textFields.firstObject.text ?: @""];
        if (!repo) {
            [self showError:@"Địa chỉ repo không đúng. Ví dụ: xxhtpnxx/DebHTPN"];
            return;
        }
        if ([DHStore addRepos:@[repo]]) [self changed];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)editToken {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Token GitHub"
                                                                   message:@"Để trống rồi bấm Lưu nếu muốn xóa token"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.secureTextEntry = YES;
        field.placeholder = @"github_pat_…";
    }];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Lưu" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        if ([DHStore setToken:weakAlert.textFields.firstObject.text]) [self changed];
        else [self showError:@"Không lưu được vào Keychain"];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showError:(NSString *)message {
    [self showTitle:@"Có lỗi" message:message];
}

- (void)showTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
