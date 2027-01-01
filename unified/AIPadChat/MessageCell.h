#import <UIKit/UIKit.h>

@class AIMessage;

@interface MessageCell : UITableViewCell

- (void)configureWithMessage:(AIMessage *)message tableWidth:(CGFloat)tableWidth;
+ (CGFloat)heightForMessage:(AIMessage *)message tableWidth:(CGFloat)tableWidth;

@end
