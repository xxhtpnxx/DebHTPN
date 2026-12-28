#import <UIKit/UIKit.h>
#import "DHListController.h"

@interface DHAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation DHAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{@"repos": @[@"xxhtpnxx/DebHTPN"]}];
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    DHListController *list = [[DHListController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:list];
    [self.window makeKeyAndVisible];
    return YES;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([DHAppDelegate class]));
    }
}
