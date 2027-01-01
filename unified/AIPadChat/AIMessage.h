#import <Foundation/Foundation.h>

@interface AIMessage : NSObject

@property (nonatomic, copy) NSString *role;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *reasoning;
@property (nonatomic, retain) NSDate *date;
@property (nonatomic, copy) NSString *imageBase64;
@property (nonatomic, copy) NSString *imageMimeType;

// Tool calling support.
// toolCalls on an assistant message: array of {id, name, arguments(JSON string)}.
// toolCallId / toolName on a role="tool" message identify the call being answered.
@property (nonatomic, retain) NSArray *toolCalls;
@property (nonatomic, copy) NSString *toolCallId;
@property (nonatomic, copy) NSString *toolName;

+ (AIMessage *)messageWithRole:(NSString *)role text:(NSString *)text;
+ (AIMessage *)messageWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionaryValue;
- (BOOL)hasVisibleContent;
- (BOOL)hasToolCalls;

@end
