#import <UIKit/UIKit.h>

@class AIConfig;

@protocol SettingsViewControllerDelegate;

@interface SettingsViewController : UITableViewController

@property (nonatomic, assign) id<SettingsViewControllerDelegate> delegate;

- (id)initWithConfig:(AIConfig *)config;

@end

@protocol SettingsViewControllerDelegate <NSObject>
- (void)settingsViewControllerDidSave:(SettingsViewController *)controller;
- (void)settingsViewControllerDidCancel:(SettingsViewController *)controller;
@end
