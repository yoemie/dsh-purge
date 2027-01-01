#import <Foundation/Foundation.h>

// Built-in on-device tools for the assistant.
// A tool call is described on the wire as {id, name, arguments(JSON string)}.
@interface AITool : NSObject

// Array of dictionaries: {name, description, parameters(JSON schema)}.
+ (NSArray *)toolDefinitions;
+ (BOOL)isKnownToolName:(NSString *)name;
+ (void)executeToolNamed:(NSString *)name
               arguments:(NSString *)argumentsJSON
              completion:(void (^)(NSString *result, BOOL isError))completion;

@end
