#import <UIKit/UIKit.h>
#import "SettingsViewController.h"
#import "HistoryViewController.h"

@interface ChatViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextViewDelegate, UIScrollViewDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate, UIActionSheetDelegate, UIAlertViewDelegate, SettingsViewControllerDelegate, HistoryViewControllerDelegate>

@end
