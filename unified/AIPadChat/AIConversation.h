#import <Foundation/Foundation.h>

@class AIMessage;

@interface AIConversation : NSObject

@property (nonatomic, copy) NSString *conversationId;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, retain) NSDate *updatedAt;
@property (nonatomic, retain) NSMutableArray *messages;

+ (AIConversation *)newConversation;
+ (AIConversation *)conversationWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionaryValue;
- (void)refreshTitle;

@end
