#import "AIStore.h"
#import "AIConversation.h"
#import "AIUtilities.h"

static NSString *const AIStoreCurrentKey = @"AIStoreCurrentConversationId";

@implementation AIStore

+ (AIStore *)sharedStore
{
    static AIStore *shared = nil;
    if (!shared) {
        shared = [[AIStore alloc] init];
        [shared load];
    }
    return shared;
}

- (NSString *)storePath
{
    NSArray *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *documents = [paths count] ? [paths objectAtIndex:0] : NSTemporaryDirectory();
    return [documents stringByAppendingPathComponent:@"conversations.json"];
}

- (void)load
{
    self.conversations = [NSMutableArray array];
    NSData *data = [NSData dataWithContentsOfFile:[self storePath]];
    if (data) {
        NSError *error = nil;
        id json = AIJSONObjectFromData(data, &error);
        if ([json isKindOfClass:[NSArray class]]) {
            for (NSDictionary *dict in (NSArray *)json) {
                if ([dict isKindOfClass:[NSDictionary class]]) {
                    [self.conversations addObject:[AIConversation conversationWithDictionary:dict]];
                }
            }
        }
    }
    self.currentConversationId = [[NSUserDefaults standardUserDefaults] objectForKey:AIStoreCurrentKey];
    if ([self.conversations count] == 0) {
        [self createConversationAndSelect];
    } else {
        BOOL foundCurrent = NO;
        for (AIConversation *conversation in self.conversations) {
            if ([conversation.conversationId isEqualToString:self.currentConversationId]) {
                foundCurrent = YES;
                break;
            }
        }
        if (!foundCurrent) {
            [self selectConversation:[self.conversations objectAtIndex:0]];
        }
    }
}

- (AIConversation *)currentConversation
{
    for (AIConversation *conversation in self.conversations) {
        if ([conversation.conversationId isEqualToString:self.currentConversationId]) {
            return conversation;
        }
    }
    return [self.conversations count] ? [self.conversations objectAtIndex:0] : nil;
}

- (AIConversation *)createConversationAndSelect
{
    AIConversation *conversation = [AIConversation newConversation];
    [self.conversations insertObject:conversation atIndex:0];
    [self selectConversation:conversation];
    [self save];
    return conversation;
}

- (void)selectConversation:(AIConversation *)conversation
{
    self.currentConversationId = conversation.conversationId;
    [[NSUserDefaults standardUserDefaults] setObject:self.currentConversationId forKey:AIStoreCurrentKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)deleteConversationAtIndex:(NSUInteger)index
{
    if (index >= [self.conversations count]) {
        return;
    }
    AIConversation *conversation = [self.conversations objectAtIndex:index];
    BOOL deletingCurrent = [conversation.conversationId isEqualToString:self.currentConversationId];
    [self.conversations removeObjectAtIndex:index];
    if ([self.conversations count] == 0) {
        [self createConversationAndSelect];
    } else if (deletingCurrent) {
        [self selectConversation:[self.conversations objectAtIndex:0]];
    }
    [self save];
}

- (void)save
{
    for (AIConversation *conversation in self.conversations) {
        [conversation refreshTitle];
    }
    [self.conversations sortUsingComparator:^NSComparisonResult(AIConversation *a, AIConversation *b) {
        return [b.updatedAt compare:a.updatedAt];
    }];
    NSMutableArray *array = [NSMutableArray array];
    for (AIConversation *conversation in self.conversations) {
        [array addObject:[conversation dictionaryValue]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:array options:0 error:nil];
    [data writeToFile:[self storePath] atomically:YES];
}

- (void)dealloc
{
    [_conversations release];
    [_currentConversationId release];
    [super dealloc];
}

@end
