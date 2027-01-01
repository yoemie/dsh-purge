#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

typedef enum {
    AIProviderOpenAIResponses = 0,
    AIProviderOpenAIChat = 1,
    AIProviderAnthropicMessages = 2
} AIProviderMode;

@interface AIConfig : NSObject <NSCopying>

@property (nonatomic, assign) AIProviderMode providerMode;
@property (nonatomic, copy) NSString *baseURL;
@property (nonatomic, copy) NSString *openAIKey;
@property (nonatomic, copy) NSString *anthropicKey;
@property (nonatomic, copy) NSString *model;
@property (nonatomic, copy) NSString *reasoningEffort;
@property (nonatomic, assign) BOOL webSearchEnabled;
@property (nonatomic, assign) BOOL imageGenerationEnabled;
@property (nonatomic, assign) BOOL toolsEnabled;

// Appearance (ported from LegacyGPT themes)
@property (nonatomic, assign) NSInteger themeId;
@property (nonatomic, assign) NSInteger fontSizeIndex; // 0 小 / 1 中 / 2 大 / 3 特大
@property (nonatomic, assign) BOOL showReasoning;

+ (AIConfig *)sharedConfig;
+ (NSArray *)effortValues;
+ (NSArray *)fontSizeTitles;
+ (CGFloat)messageFontSizeForIndex:(NSInteger)index;
+ (NSString *)titleForProvider:(AIProviderMode)provider;
- (NSString *)activeAPIKey;
- (NSString *)providerTitle;
- (CGFloat)messageFontSize;
- (void)save;

@end
