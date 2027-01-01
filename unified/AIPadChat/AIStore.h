#import <Foundation/Foundation.h>

@class AIConversation;

@interface AIStore : NSObject

@property (nonatomic, retain) NSMutableArray *conversations;
@property (nonatomic, copy) NSString *currentConversationId;

+ (AIStore *)sharedStore;
- (AIConversation *)currentConversation;
- (AIConversation *)createConversationAndSelect;
- (void)selectConversation:(AIConversation *)conversation;
- (void)deleteConversationAtIndex:(NSUInteger)index;
- (void)save;

@end
