#import "AIMessage.h"

@implementation AIMessage

+ (AIMessage *)messageWithRole:(NSString *)role text:(NSString *)text
{
    AIMessage *message = [[[AIMessage alloc] init] autorelease];
    message.role = role ?: @"user";
    message.text = text ?: @"";
    message.reasoning = @"";
    message.date = [NSDate date];
    message.imageMimeType = @"image/jpeg";
    return message;
}

+ (AIMessage *)messageWithDictionary:(NSDictionary *)dictionary
{
    AIMessage *message = [[[AIMessage alloc] init] autorelease];
    message.role = [dictionary objectForKey:@"role"] ?: @"user";
    message.text = [dictionary objectForKey:@"text"] ?: @"";
    message.reasoning = [dictionary objectForKey:@"reasoning"] ?: @"";
    NSTimeInterval time = [[dictionary objectForKey:@"date"] doubleValue];
    message.date = time > 0 ? [NSDate dateWithTimeIntervalSince1970:time] : [NSDate date];
    message.imageBase64 = [dictionary objectForKey:@"imageBase64"];
    message.imageMimeType = [dictionary objectForKey:@"imageMimeType"] ?: @"image/jpeg";
    NSString *toolCallId = [dictionary objectForKey:@"toolCallId"];
    message.toolCallId = [toolCallId isKindOfClass:[NSString class]] ? toolCallId : nil;
    NSString *toolName = [dictionary objectForKey:@"toolName"];
    message.toolName = [toolName isKindOfClass:[NSString class]] ? toolName : nil;

    id calls = [dictionary objectForKey:@"toolCalls"];
    if ([calls isKindOfClass:[NSArray class]]) {
        NSMutableArray *valid = [NSMutableArray array];
        for (id item in (NSArray *)calls) {
            if (![item isKindOfClass:[NSDictionary class]]) {
                continue;
            }
            NSString *callId = [item objectForKey:@"id"];
            NSString *name = [item objectForKey:@"name"];
            NSString *arguments = [item objectForKey:@"arguments"];
            if (![callId isKindOfClass:[NSString class]]) callId = @"";
            if (![name isKindOfClass:[NSString class]]) name = @"";
            if (![arguments isKindOfClass:[NSString class]]) arguments = @"";
            if ([callId length] || [name length]) {
                [valid addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                  callId, @"id", name, @"name", arguments, @"arguments", nil]];
            }
        }
        if ([valid count]) {
            message.toolCalls = valid;
        }
    }

    // A tool call interrupted by an app kill must not look like a real result.
    if ([message.role isEqualToString:@"tool"] && [message.text isEqualToString:@"正在执行..."]) {
        message.text = @"（工具执行被中断，无结果）";
    }
    return message;
}

- (NSDictionary *)dictionaryValue
{
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    [dict setObject:self.role ?: @"" forKey:@"role"];
    [dict setObject:self.text ?: @"" forKey:@"text"];
    if ([self.reasoning length]) {
        [dict setObject:self.reasoning forKey:@"reasoning"];
    }
    [dict setObject:[NSNumber numberWithDouble:[self.date timeIntervalSince1970]] forKey:@"date"];
    if ([self.imageBase64 length]) {
        [dict setObject:self.imageBase64 forKey:@"imageBase64"];
    }
    if ([self.imageMimeType length]) {
        [dict setObject:self.imageMimeType forKey:@"imageMimeType"];
    }
    if ([self.toolCalls count]) {
        [dict setObject:self.toolCalls forKey:@"toolCalls"];
    }
    if ([self.toolCallId length]) {
        [dict setObject:self.toolCallId forKey:@"toolCallId"];
    }
    if ([self.toolName length]) {
        [dict setObject:self.toolName forKey:@"toolName"];
    }
    return dict;
}

- (BOOL)hasToolCalls
{
    return [self.toolCalls count] > 0;
}

- (BOOL)hasVisibleContent
{
    return [self.text length] > 0 || [self.imageBase64 length] > 0 || [self.reasoning length] > 0 || [self.toolCalls count] > 0;
}

- (void)dealloc
{
    [_role release];
    [_text release];
    [_reasoning release];
    [_date release];
    [_imageBase64 release];
    [_imageMimeType release];
    [_toolCalls release];
    [_toolCallId release];
    [_toolName release];
    [super dealloc];
}

@end
