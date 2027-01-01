#import "AIConversation.h"
#import "AIMessage.h"

@implementation AIConversation

+ (AIConversation *)newConversation
{
    AIConversation *conversation = [[[AIConversation alloc] init] autorelease];
    conversation.conversationId = [NSString stringWithFormat:@"%.0f", [[NSDate date] timeIntervalSince1970] * 1000.0];
    conversation.title = @"新对话";
    conversation.updatedAt = [NSDate date];
    conversation.messages = [NSMutableArray array];
    return conversation;
}

+ (AIConversation *)conversationWithDictionary:(NSDictionary *)dictionary
{
    AIConversation *conversation = [[[AIConversation alloc] init] autorelease];
    conversation.conversationId = [dictionary objectForKey:@"conversationId"] ?: @"";
    conversation.title = [dictionary objectForKey:@"title"] ?: @"新对话";
    NSTimeInterval time = [[dictionary objectForKey:@"updatedAt"] doubleValue];
    conversation.updatedAt = time > 0 ? [NSDate dateWithTimeIntervalSince1970:time] : [NSDate date];
    conversation.messages = [NSMutableArray array];
    NSArray *items = [dictionary objectForKey:@"messages"];
    for (NSDictionary *messageDict in items) {
        if ([messageDict isKindOfClass:[NSDictionary class]]) {
            AIMessage *message = [AIMessage messageWithDictionary:messageDict];
            if ([message hasVisibleContent]) {
                [conversation.messages addObject:message];
            }
        }
    }
    [conversation refreshTitle];
    return conversation;
}

- (NSDictionary *)dictionaryValue
{
    NSMutableArray *messageDicts = [NSMutableArray array];
    for (AIMessage *message in self.messages) {
        if ([message hasVisibleContent]) {
            [messageDicts addObject:[message dictionaryValue]];
        }
    }
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    [dict setObject:self.conversationId ?: @"" forKey:@"conversationId"];
    [dict setObject:self.title ?: @"新对话" forKey:@"title"];
    [dict setObject:[NSNumber numberWithDouble:[self.updatedAt timeIntervalSince1970]] forKey:@"updatedAt"];
    [dict setObject:messageDicts forKey:@"messages"];
    return dict;
}

- (void)refreshTitle
{
    for (AIMessage *message in self.messages) {
        if ([message.role isEqualToString:@"user"] && [message.text length] > 0) {
            NSString *text = message.text;
            if ([text length] > 24) {
                text = [[text substringToIndex:24] stringByAppendingString:@"..."];
            }
            self.title = text;
            return;
        }
    }
    self.title = @"新对话";
}

- (void)dealloc
{
    [_conversationId release];
    [_title release];
    [_updatedAt release];
    [_messages release];
    [super dealloc];
}

@end
