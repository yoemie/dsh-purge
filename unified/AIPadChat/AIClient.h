#import <Foundation/Foundation.h>
#import "AIConfig.h"

@class AIMessage;

typedef void (^AITextDeltaBlock)(NSString *delta);
typedef void (^AIImageBlock)(NSString *base64Image);
typedef void (^AICompletionBlock)(NSError *error, NSString *finalText, NSString *finalReasoning, NSString *base64Image, NSString *rawResponse);
typedef void (^AIModelsCompletionBlock)(NSArray *models, NSError *error, NSString *rawResponse);

@interface AIClient : NSObject <NSURLConnectionDataDelegate>

- (void)sendMessages:(NSArray *)messages
              config:(AIConfig *)config
               delta:(AITextDeltaBlock)delta
           reasoning:(AITextDeltaBlock)reasoning
               image:(AIImageBlock)image
          completion:(AICompletionBlock)completion;
- (void)fetchModelsWithConfig:(AIConfig *)config completion:(AIModelsCompletionBlock)completion;
- (void)cancel;

@end
