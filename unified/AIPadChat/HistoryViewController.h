#import <UIKit/UIKit.h>

@class AIStore;
@class HistoryViewController;

@protocol HistoryViewControllerDelegate <NSObject>
- (void)historyViewControllerDidFinish:(HistoryViewController *)controller;
@end

@interface HistoryViewController : UITableViewController

@property (nonatomic, assign) id<HistoryViewControllerDelegate> delegate;

- (id)initWithStore:(AIStore *)store;

@end
