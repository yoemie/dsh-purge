#import <Foundation/Foundation.h>

@interface AIMessage : NSObject

@property (nonatomic, copy) NSString *role;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *reasoning;
@property (nonatomic, retain) NSDate *date;
@property (nonatomic, copy) NSString *imageBase64;
@property (nonatomic, copy) NSString *imageMimeType;

+ (AIMessage *)messageWithRole:(NSString *)role text:(NSString *)text;
+ (AIMessage *)messageWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionaryValue;
- (BOOL)hasVisibleContent;

@end
