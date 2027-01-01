#import "AIConfig.h"
#import "AIUtilities.h"

static NSString *const AIConfigDefaultsKey = @"AIConfigDefaults";

@implementation AIConfig

+ (AIConfig *)sharedConfig
{
    static AIConfig *shared = nil;
    if (!shared) {
        shared = [[AIConfig alloc] init];
        NSDictionary *saved = [[NSUserDefaults standardUserDefaults] objectForKey:AIConfigDefaultsKey];
        shared.providerMode = [[saved objectForKey:@"providerMode"] integerValue];
        shared.baseURL = [saved objectForKey:@"baseURL"] ?: @"";
        shared.openAIKey = [saved objectForKey:@"openAIKey"] ?: @"";
        shared.anthropicKey = [saved objectForKey:@"anthropicKey"] ?: @"";
        shared.model = [saved objectForKey:@"model"] ?: @"";
        shared.reasoningEffort = [saved objectForKey:@"reasoningEffort"] ?: @"medium";
        id webValue = [saved objectForKey:@"webSearchEnabled"];
        id imageValue = [saved objectForKey:@"imageGenerationEnabled"];
        shared.webSearchEnabled = webValue ? [webValue boolValue] : YES;
        shared.imageGenerationEnabled = imageValue ? [imageValue boolValue] : NO;
        id themeValue = [saved objectForKey:@"themeId"];
        shared.themeId = themeValue ? [themeValue integerValue] : 0;
        id fontValue = [saved objectForKey:@"fontSizeIndex"];
        shared.fontSizeIndex = fontValue ? [fontValue integerValue] : 1;
        id reasoningValue = [saved objectForKey:@"showReasoning"];
        shared.showReasoning = reasoningValue ? [reasoningValue boolValue] : YES;
        id toolsValue = [saved objectForKey:@"toolsEnabled"];
        shared.toolsEnabled = toolsValue ? [toolsValue boolValue] : YES;
    }
    return shared;
}

+ (NSArray *)effortValues
{
    return [NSArray arrayWithObjects:@"none", @"minimal", @"low", @"medium", @"high", @"xhigh", nil];
}

+ (NSArray *)fontSizeTitles
{
    return [NSArray arrayWithObjects:@"小", @"中", @"大", @"特大", nil];
}

+ (CGFloat)messageFontSizeForIndex:(NSInteger)index
{
    static const CGFloat sizes[4] = {15.0, 17.0, 20.0, 23.0};
    if (index < 0 || index > 3) {
        index = 1;
    }
    return sizes[index];
}

+ (NSString *)titleForProvider:(AIProviderMode)provider
{
    if (provider == AIProviderOpenAIChat) {
        return @"OpenAI Chat";
    }
    if (provider == AIProviderAnthropicMessages) {
        return @"Anthropic";
    }
    return @"OpenAI Responses";
}

- (NSString *)activeAPIKey
{
    if (self.providerMode == AIProviderAnthropicMessages) {
        return self.anthropicKey ?: @"";
    }
    return self.openAIKey ?: @"";
}

- (NSString *)providerTitle
{
    return [[self class] titleForProvider:self.providerMode];
}

- (CGFloat)messageFontSize
{
    return [[self class] messageFontSizeForIndex:self.fontSizeIndex];
}

- (void)save
{
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    [dict setObject:[NSNumber numberWithInteger:self.providerMode] forKey:@"providerMode"];
    [dict setObject:self.baseURL ?: @"" forKey:@"baseURL"];
    [dict setObject:self.openAIKey ?: @"" forKey:@"openAIKey"];
    [dict setObject:self.anthropicKey ?: @"" forKey:@"anthropicKey"];
    [dict setObject:self.model ?: @"" forKey:@"model"];
    [dict setObject:self.reasoningEffort ?: @"medium" forKey:@"reasoningEffort"];
    [dict setObject:[NSNumber numberWithBool:self.webSearchEnabled] forKey:@"webSearchEnabled"];
    [dict setObject:[NSNumber numberWithBool:self.imageGenerationEnabled] forKey:@"imageGenerationEnabled"];
    [dict setObject:[NSNumber numberWithInteger:self.themeId] forKey:@"themeId"];
    [dict setObject:[NSNumber numberWithInteger:self.fontSizeIndex] forKey:@"fontSizeIndex"];
    [dict setObject:[NSNumber numberWithBool:self.showReasoning] forKey:@"showReasoning"];
    [dict setObject:[NSNumber numberWithBool:self.toolsEnabled] forKey:@"toolsEnabled"];
    [[NSUserDefaults standardUserDefaults] setObject:dict forKey:AIConfigDefaultsKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (id)copyWithZone:(NSZone *)zone
{
    AIConfig *copy = [[[self class] allocWithZone:zone] init];
    copy.providerMode = self.providerMode;
    copy.baseURL = self.baseURL;
    copy.openAIKey = self.openAIKey;
    copy.anthropicKey = self.anthropicKey;
    copy.model = self.model;
    copy.reasoningEffort = self.reasoningEffort;
    copy.webSearchEnabled = self.webSearchEnabled;
    copy.imageGenerationEnabled = self.imageGenerationEnabled;
    copy.themeId = self.themeId;
    copy.fontSizeIndex = self.fontSizeIndex;
    copy.showReasoning = self.showReasoning;
    copy.toolsEnabled = self.toolsEnabled;
    return copy;
}

- (void)dealloc
{
    [_baseURL release];
    [_openAIKey release];
    [_anthropicKey release];
    [_model release];
    [_reasoningEffort release];
    [super dealloc];
}

@end
