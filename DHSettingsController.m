#import "DHSettingsController.h"
#import "DHStore.h"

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
    return 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? [DHStore repos].count + 1 : 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"Repo GitHub" : @"Token GitHub";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"Vuốt sang trái để xóa repo.";
    return @"Chỉ cần khi repo để private. Dùng fine-grained token, chọn đúng repo cần dùng, quyền Contents: Read-only. "
           @"Token lưu trong Keychain của máy.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"row"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"row"];
    NSArray<NSString *> *repos = [DHStore repos];
    cell.textLabel.textColor = self.view.tintColor;
    if (indexPath.section == 1) {
        cell.textLabel.text = [DHStore token].length ? @"Đã lưu token (bấm để đổi hoặc xóa)" : @"Nhập token";
    } else if (indexPath.row < (NSInteger)repos.count) {
        cell.textLabel.text = repos[indexPath.row];
        cell.textLabel.textColor = [UIColor labelColor];
    } else {
        cell.textLabel.text = @"Thêm repo";
    }
    return cell;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return indexPath.section == 0 && indexPath.row < (NSInteger)[DHStore repos].count;
}

- (void)tableView:(UITableView *)tableView
    commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
     forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete) return;
    NSMutableArray *repos = [[DHStore repos] mutableCopy];
    [repos removeObjectAtIndex:indexPath.row];
    [DHStore setRepos:repos];
    [self changed];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 1) [self editToken];
    else if (indexPath.row == (NSInteger)[DHStore repos].count) [self addRepo];
}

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
        for (NSString *existing in [DHStore repos]) {
            if ([existing caseInsensitiveCompare:repo] == NSOrderedSame) return;
        }
        [DHStore setRepos:[[DHStore repos] arrayByAddingObject:repo]];
        [self changed];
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
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Có lỗi"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
