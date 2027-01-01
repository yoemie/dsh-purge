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
    return dict;
}

- (BOOL)hasVisibleContent
{
    return [self.text length] > 0 || [self.imageBase64 length] > 0 || [self.reasoning length] > 0;
}

- (void)dealloc
{
    [_role release];
    [_text release];
    [_reasoning release];
    [_date release];
    [_imageBase64 release];
    [_imageMimeType release];
    [super dealloc];
}

@end
