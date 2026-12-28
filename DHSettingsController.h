#import <UIKit/UIKit.h>

@interface DHSettingsController : UITableViewController
@property (nonatomic, copy) void (^onChange)(void);
@end
