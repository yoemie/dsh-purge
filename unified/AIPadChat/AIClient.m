#import "AIClient.h"
#import "AIMessage.h"
#import "AIUtilities.h"

// Returns the length of the longest prefix of bytes that consists of complete UTF-8 sequences.
// Incomplete trailing bytes (a multibyte character split across two network chunks) are left out.
static NSInteger AICompleteUTF8Length(const unsigned char *bytes, NSInteger length)
{
    NSInteger i = 0;
    while (i < length) {
        unsigned char c = bytes[i];
        NSInteger need = 0;
        if (c < 0x80) {
            need = 1;
        } else if ((c >> 5) == 0x06) {
            need = 2;
        } else if ((c >> 4) == 0x0E) {
            need = 3;
        } else if ((c >> 3) == 0x1E) {
            need = 4;
        } else {
            // Invalid lead byte: skip it so decoding can continue.
            i += 1;
            continue;
        }
        if (i + need > length) {
            break;
        }
        BOOL valid = YES;
        NSInteger j;
        for (j = 1; j < need; j++) {
            if ((bytes[i + j] & 0xC0) != 0x80) {
                valid = NO;
                break;
            }
        }
        if (!valid) {
            i += 1;
            continue;
        }
        i += need;
    }
    return i;
}

@interface AIClient ()
@property (nonatomic, retain) NSURLConnection *connection;
@property (nonatomic, retain) NSMutableData *rawData;
@property (nonatomic, retain) NSMutableData *utf8Buffer;
@property (nonatomic, retain) NSMutableString *sseBuffer;
@property (nonatomic, retain) NSMutableString *accumulatedText;
@property (nonatomic, retain) NSMutableString *accumulatedReasoning;
@property (nonatomic, copy) NSString *generatedImageBase64;
@property (nonatomic, copy) AITextDeltaBlock deltaBlock;
@property (nonatomic, copy) AITextDeltaBlock reasoningBlock;
@property (nonatomic, copy) AIImageBlock imageBlock;
@property (nonatomic, copy) AICompletionBlock completionBlock;
@property (nonatomic, retain) AIConfig *activeConfig;
@property (nonatomic, assign) NSInteger statusCode;
@property (nonatomic, assign) BOOL sawSSE;
@end

@implementation AIClient

- (void)sendMessages:(NSArray *)messages
              config:(AIConfig *)config
               delta:(AITextDeltaBlock)delta
           reasoning:(AITextDeltaBlock)reasoning
               image:(AIImageBlock)image
          completion:(AICompletionBlock)completion
{
    [self cancel];
    self.activeConfig = [[config copy] autorelease];
    self.deltaBlock = delta;
    self.reasoningBlock = reasoning;
    self.imageBlock = image;
    self.completionBlock = completion;
    self.rawData = [NSMutableData data];
    self.utf8Buffer = [NSMutableData data];
    self.sseBuffer = [NSMutableString string];
    self.accumulatedText = [NSMutableString string];
    self.accumulatedReasoning = [NSMutableString string];
    self.generatedImageBase64 = nil;
    self.statusCode = 0;
    self.sawSSE = NO;

    NSDictionary *body = [self requestBodyForMessages:messages config:config];
    NSString *json = AIJSONStringFromObject(body);
    if ([json length] == 0) {
        [self finishWithErrorMessage:@"请求体生成失败" raw:nil];
        return;
    }

    NSURL *url = [self endpointURLForConfig:config];
    if (!url) {
        [self finishWithErrorMessage:@"接口地址无效，请检查 Base URL" raw:nil];
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                            cachePolicy:NSURLRequestReloadIgnoringLocalAndRemoteCacheData
                                                        timeoutInterval:180.0];
    [request setHTTPMethod:@"POST"];
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:@"text/event-stream" forHTTPHeaderField:@"Accept"];
    [self applyHeadersToRequest:request config:config];
    [request setHTTPBody:[json dataUsingEncoding:NSUTF8StringEncoding]];

    self.connection = [[[NSURLConnection alloc] initWithRequest:request delegate:self startImmediately:YES] autorelease];
}

- (void)fetchModelsWithConfig:(AIConfig *)config completion:(AIModelsCompletionBlock)completion
{
    NSURL *url = [self urlWithBaseURL:config.baseURL path:@"/v1/models"];
    if (!url) {
        NSError *urlError = [NSError errorWithDomain:@"AIClient" code:-2 userInfo:[NSDictionary dictionaryWithObject:@"接口地址无效，请检查 Base URL" forKey:NSLocalizedDescriptionKey]];
        completion(nil, urlError, @"");
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalAndRemoteCacheData timeoutInterval:60.0];
    [request setHTTPMethod:@"GET"];
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [self applyHeadersToRequest:request config:config];

    [NSURLConnection sendAsynchronousRequest:request queue:[NSOperationQueue mainQueue] completionHandler:^(NSURLResponse *response, NSData *data, NSError *error) {
        NSString *raw = data ? [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease] : @"";
        if (error) {
            completion(nil, error, raw);
            return;
        }
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (status >= 400) {
            NSError *statusError = [NSError errorWithDomain:@"AIClient" code:status userInfo:[NSDictionary dictionaryWithObject:raw ?: @"" forKey:NSLocalizedDescriptionKey]];
            completion(nil, statusError, raw);
            return;
        }

        NSError *jsonError = nil;
        id json = AIJSONObjectFromData(data, &jsonError);
        NSMutableArray *models = [NSMutableArray array];
        NSArray *items = nil;
        if ([json isKindOfClass:[NSDictionary class]]) {
            items = [(NSDictionary *)json objectForKey:@"data"];
        } else if ([json isKindOfClass:[NSArray class]]) {
            items = (NSArray *)json;
        }
        for (id item in items) {
            NSString *modelId = nil;
            if ([item isKindOfClass:[NSDictionary class]]) {
                modelId = [item objectForKey:@"id"] ?: [item objectForKey:@"name"];
            } else if ([item isKindOfClass:[NSString class]]) {
                modelId = item;
            }
            if ([modelId length]) {
                [models addObject:modelId];
            }
        }
        [models sortUsingSelector:@selector(caseInsensitiveCompare:)];
        completion(models, jsonError, raw);
    }];
}

- (void)cancel
{
    [self.connection cancel];
    self.connection = nil;
    self.deltaBlock = nil;
    self.reasoningBlock = nil;
    self.imageBlock = nil;
    self.completionBlock = nil;
}

- (NSURL *)endpointURLForConfig:(AIConfig *)config
{
    if (config.providerMode == AIProviderOpenAIChat) {
        return [self urlWithBaseURL:config.baseURL path:@"/v1/chat/completions"];
    }
    if (config.providerMode == AIProviderAnthropicMessages) {
        return [self urlWithBaseURL:config.baseURL path:@"/v1/messages"];
    }
    return [self urlWithBaseURL:config.baseURL path:@"/v1/responses"];
}

// Accepts flexible Base URL input: with or without trailing slash, with or without "/v1",
// and even a full endpoint copied from another client.
- (NSURL *)urlWithBaseURL:(NSString *)baseURL path:(NSString *)path
{
    NSString *base = AITrimmedString(baseURL);
    while ([base hasSuffix:@"/"]) {
        base = [base substringToIndex:[base length] - 1];
    }
    if ([base length] == 0) {
        return nil;
    }
    NSArray *knownSuffixes = [NSArray arrayWithObjects:
                              @"/v1/chat/completions", @"/v1/responses", @"/v1/messages",
                              @"/chat/completions", @"/responses", @"/messages", nil];
    BOOL stripped = YES;
    while (stripped) {
        stripped = NO;
        for (NSString *suffix in knownSuffixes) {
            if ([base hasSuffix:suffix]) {
                base = [base substringToIndex:[base length] - [suffix length]];
                stripped = YES;
                break;
            }
        }
    }
    while ([base hasSuffix:@"/"]) {
        base = [base substringToIndex:[base length] - 1];
    }
    if ([base hasSuffix:@"/v1"]) {
        base = [base substringToIndex:[base length] - 3];
    }
    if ([base length] == 0 || !([base hasPrefix:@"http://"] || [base hasPrefix:@"https://"])) {
        return nil;
    }
    NSString *full = [base stringByAppendingString:path];
    return [NSURL URLWithString:full];
}

- (void)applyHeadersToRequest:(NSMutableURLRequest *)request config:(AIConfig *)config
{
    NSString *key = [config activeAPIKey];
    if (config.providerMode == AIProviderAnthropicMessages) {
        [request setValue:key forHTTPHeaderField:@"x-api-key"];
        [request setValue:@"2023-06-01" forHTTPHeaderField:@"anthropic-version"];
    } else {
        [request setValue:[NSString stringWithFormat:@"Bearer %@", key] forHTTPHeaderField:@"Authorization"];
    }
}

- (NSDictionary *)requestBodyForMessages:(NSArray *)messages config:(AIConfig *)config
{
    if (config.providerMode == AIProviderOpenAIChat) {
        return [self openAIChatBodyForMessages:messages config:config];
    }
    if (config.providerMode == AIProviderAnthropicMessages) {
        return [self anthropicBodyForMessages:messages config:config];
    }
    return [self responsesBodyForMessages:messages config:config];
}

- (NSDictionary *)responsesBodyForMessages:(NSArray *)messages config:(AIConfig *)config
{
    NSMutableArray *input = [NSMutableArray array];
    for (AIMessage *message in messages) {
        if (![message hasVisibleContent]) {
            continue;
        }
        NSMutableDictionary *item = [NSMutableDictionary dictionary];
        [item setObject:message.role ?: @"user" forKey:@"role"];
        if ([message.imageBase64 length] && [message.role isEqualToString:@"user"]) {
            NSMutableArray *content = [NSMutableArray array];
            if ([message.text length]) {
                [content addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"input_text", @"type", message.text, @"text", nil]];
            }
            [content addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"input_image", @"type", AIDataURL(message.imageMimeType, message.imageBase64), @"image_url", nil]];
            [item setObject:content forKey:@"content"];
        } else {
            [item setObject:message.text ?: @"" forKey:@"content"];
        }
        [input addObject:item];
    }

    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    [body setObject:config.model ?: @"" forKey:@"model"];
    [body setObject:input forKey:@"input"];
    [body setObject:[NSNumber numberWithBool:YES] forKey:@"stream"];
    [self applyOpenAIReasoningToBody:body config:config responses:YES];

    NSMutableArray *tools = [NSMutableArray array];
    if (config.webSearchEnabled) {
        [tools addObject:[NSDictionary dictionaryWithObject:@"web_search" forKey:@"type"]];
    }
    if (config.imageGenerationEnabled) {
        [tools addObject:[NSDictionary dictionaryWithObject:@"image_generation" forKey:@"type"]];
        [body setObject:[NSArray arrayWithObject:@"output_image_generation_call.results"] forKey:@"include"];
    }
    if ([tools count]) {
        [body setObject:tools forKey:@"tools"];
    }
    return body;
}

- (NSDictionary *)openAIChatBodyForMessages:(NSArray *)messages config:(AIConfig *)config
{
    NSMutableArray *chatMessages = [NSMutableArray array];
    for (AIMessage *message in messages) {
        if (![message hasVisibleContent]) {
            continue;
        }
        NSMutableDictionary *item = [NSMutableDictionary dictionary];
        [item setObject:message.role ?: @"user" forKey:@"role"];
        if ([message.imageBase64 length] && [message.role isEqualToString:@"user"]) {
            NSMutableArray *content = [NSMutableArray array];
            if ([message.text length]) {
                [content addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"text", @"type", message.text, @"text", nil]];
            }
            NSDictionary *imageURL = [NSDictionary dictionaryWithObject:AIDataURL(message.imageMimeType, message.imageBase64) forKey:@"url"];
            [content addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"image_url", @"type", imageURL, @"image_url", nil]];
            [item setObject:content forKey:@"content"];
        } else {
            [item setObject:message.text ?: @"" forKey:@"content"];
        }
        [chatMessages addObject:item];
    }

    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    [body setObject:config.model ?: @"" forKey:@"model"];
    [body setObject:chatMessages forKey:@"messages"];
    [body setObject:[NSNumber numberWithBool:YES] forKey:@"stream"];
    [self applyOpenAIReasoningToBody:body config:config responses:NO];
    return body;
}

- (NSDictionary *)anthropicBodyForMessages:(NSArray *)messages config:(AIConfig *)config
{
    NSMutableArray *anthropicMessages = [NSMutableArray array];
    for (AIMessage *message in messages) {
        if (![message hasVisibleContent]) {
            continue;
        }
        NSMutableDictionary *item = [NSMutableDictionary dictionary];
        [item setObject:[message.role isEqualToString:@"assistant"] ? @"assistant" : @"user" forKey:@"role"];
        NSMutableArray *content = [NSMutableArray array];
        if ([message.text length]) {
            [content addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"text", @"type", message.text, @"text", nil]];
        }
        if ([message.imageBase64 length] && ![message.role isEqualToString:@"assistant"]) {
            NSDictionary *source = [NSDictionary dictionaryWithObjectsAndKeys:
                                    @"base64", @"type",
                                    message.imageMimeType ?: @"image/jpeg", @"media_type",
                                    message.imageBase64, @"data",
                                    nil];
            [content addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"image", @"type", source, @"source", nil]];
        }
        [item setObject:content forKey:@"content"];
        [anthropicMessages addObject:item];
    }

    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    [body setObject:config.model ?: @"" forKey:@"model"];
    [body setObject:anthropicMessages forKey:@"messages"];
    [body setObject:[NSNumber numberWithInteger:4096] forKey:@"max_tokens"];
    [body setObject:[NSNumber numberWithBool:YES] forKey:@"stream"];
    NSInteger thinkingBudget = [self anthropicThinkingBudgetForEffort:config.reasoningEffort];
    if (thinkingBudget > 0) {
        [body setObject:[NSNumber numberWithInteger:MAX(8192, thinkingBudget + 1024)] forKey:@"max_tokens"];
        NSDictionary *thinking = [NSDictionary dictionaryWithObjectsAndKeys:
                                  @"enabled", @"type",
                                  [NSNumber numberWithInteger:thinkingBudget], @"budget_tokens",
                                  nil];
        [body setObject:thinking forKey:@"thinking"];
    }
    return body;
}

- (void)applyOpenAIReasoningToBody:(NSMutableDictionary *)body config:(AIConfig *)config responses:(BOOL)responses
{
    NSString *effort = config.reasoningEffort ?: @"medium";
    if ([effort isEqualToString:@"none"]) {
        return;
    }
    if (responses) {
        [body setObject:[NSDictionary dictionaryWithObject:effort forKey:@"effort"] forKey:@"reasoning"];
    } else {
        NSString *chatEffort = effort;
        if ([chatEffort isEqualToString:@"minimal"]) {
            chatEffort = @"low";
        } else if ([chatEffort isEqualToString:@"xhigh"]) {
            chatEffort = @"high";
        }
        [body setObject:chatEffort forKey:@"reasoning_effort"];
    }
}

- (NSInteger)anthropicThinkingBudgetForEffort:(NSString *)effort
{
    if ([effort isEqualToString:@"minimal"]) return 512;
    if ([effort isEqualToString:@"low"]) return 1024;
    if ([effort isEqualToString:@"medium"]) return 4096;
    if ([effort isEqualToString:@"high"]) return 8192;
    if ([effort isEqualToString:@"xhigh"]) return 12000;
    return 0;
}

#pragma mark - NSURLConnection

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response
{
    [self.rawData setLength:0];
    self.statusCode = [(NSHTTPURLResponse *)response statusCode];
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data
{
    [self.rawData appendData:data];
    [self.utf8Buffer appendData:data];
    [self drainUTF8Buffer];
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection
{
    [self drainUTF8Buffer];
    if ([self.utf8Buffer length] > 0) {
        // Drop an incomplete trailing sequence, if any.
        [self.utf8Buffer setLength:0];
    }
    [self flushSSEBuffer];

    NSString *raw = [[[NSString alloc] initWithData:self.rawData encoding:NSUTF8StringEncoding] autorelease];
    if (self.statusCode >= 400) {
        NSString *detail = raw;
        if ([detail length] > 1500) {
            detail = [detail substringToIndex:1500];
        }
        [self finishWithErrorMessage:[NSString stringWithFormat:@"HTTP %ld: %@", (long)self.statusCode, detail ?: @""] raw:raw];
        return;
    }

    if (!self.sawSSE) {
        NSError *error = nil;
        id json = AIJSONObjectFromData(self.rawData, &error);
        if (error || !json) {
            NSString *detail = raw;
            if ([detail length] > 1500) {
                detail = [detail substringToIndex:1500];
            }
            [self finishWithErrorMessage:[NSString stringWithFormat:@"响应解析失败：%@", detail ?: @""] raw:raw];
            return;
        }
        NSString *text = [self finalTextFromJSON:json provider:self.activeConfig.providerMode];
        NSString *reasoning = [self finalReasoningFromJSON:json provider:self.activeConfig.providerMode];
        NSString *image = [self imageBase64FromJSON:json];
        if ([reasoning length] && ![self.accumulatedReasoning length]) {
            [self.accumulatedReasoning appendString:reasoning];
        }
        if ([text length]) {
            [self.accumulatedText appendString:text];
        }
        if ([image length]) {
            self.generatedImageBase64 = image;
        }
    }

    if (self.completionBlock) {
        self.completionBlock(nil, self.accumulatedText, self.accumulatedReasoning, self.generatedImageBase64, raw);
    }
    [self cancel];
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error
{
    NSString *raw = [[[NSString alloc] initWithData:self.rawData encoding:NSUTF8StringEncoding] autorelease];
    if (self.completionBlock) {
        self.completionBlock(error, self.accumulatedText, self.accumulatedReasoning, self.generatedImageBase64, raw);
    }
    [self cancel];
}

#pragma mark - Streaming decode

- (void)drainUTF8Buffer
{
    if ([self.utf8Buffer length] == 0) {
        return;
    }
    const unsigned char *bytes = [self.utf8Buffer bytes];
    NSInteger total = [self.utf8Buffer length];
    NSInteger valid = AICompleteUTF8Length(bytes, total);
    if (valid <= 0) {
        return;
    }
    NSString *chunk = [[[NSString alloc] initWithBytes:bytes length:valid encoding:NSUTF8StringEncoding] autorelease];
    [self.utf8Buffer replaceBytesInRange:NSMakeRange(0, valid) withBytes:NULL length:0];
    if (!chunk) {
        return;
    }
    [self.sseBuffer appendString:chunk];
    [self drainSSEBuffer];
}

- (void)drainSSEBuffer
{
    NSRange range = [self.sseBuffer rangeOfString:@"\n\n"];
    while (range.location != NSNotFound) {
        NSString *block = [self.sseBuffer substringToIndex:range.location];
        [self.sseBuffer deleteCharactersInRange:NSMakeRange(0, range.location + range.length)];
        [self processSSEBlock:block];
        range = [self.sseBuffer rangeOfString:@"\n\n"];
    }

    range = [self.sseBuffer rangeOfString:@"\r\n\r\n"];
    while (range.location != NSNotFound) {
        NSString *block = [self.sseBuffer substringToIndex:range.location];
        [self.sseBuffer deleteCharactersInRange:NSMakeRange(0, range.location + range.length)];
        [self processSSEBlock:block];
        range = [self.sseBuffer rangeOfString:@"\r\n\r\n"];
    }
}

- (void)flushSSEBuffer
{
    if ([self.sseBuffer length] == 0) {
        return;
    }
    NSString *rest = [NSString stringWithString:self.sseBuffer];
    [self.sseBuffer setString:@""];
    [self processSSEBlock:rest];
}

- (void)processSSEBlock:(NSString *)block
{
    NSArray *lines = [block componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    NSMutableString *dataString = [NSMutableString string];
    for (NSString *line in lines) {
        if ([line hasPrefix:@"data:"]) {
            NSString *value = [line substringFromIndex:5];
            value = AITrimmedString(value);
            if ([value isEqualToString:@"[DONE]"]) {
                return;
            }
            [dataString appendString:value];
        }
    }
    if (![dataString length]) {
        return;
    }
    self.sawSSE = YES;
    NSData *data = [dataString dataUsingEncoding:NSUTF8StringEncoding];
    NSError *error = nil;
    id json = AIJSONObjectFromData(data, &error);
    if (error || !json) {
        return;
    }

    NSString *delta = [self textDeltaFromJSON:json provider:self.activeConfig.providerMode];
    if ([delta length]) {
        [self.accumulatedText appendString:delta];
        if (self.deltaBlock) {
            self.deltaBlock(delta);
        }
    }

    NSString *reasoningDelta = [self reasoningDeltaFromJSON:json provider:self.activeConfig.providerMode];
    if ([reasoningDelta length]) {
        [self.accumulatedReasoning appendString:reasoningDelta];
        if (self.reasoningBlock) {
            self.reasoningBlock(reasoningDelta);
        }
    }

    NSString *image = [self imageBase64FromJSON:json];
    if ([image length]) {
        self.generatedImageBase64 = image;
        if (self.imageBlock) {
            self.imageBlock(image);
        }
    }
}

- (NSString *)textDeltaFromJSON:(id)json provider:(AIProviderMode)provider
{
    if (![json isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSDictionary *dict = (NSDictionary *)json;
    if (provider == AIProviderOpenAIChat) {
        NSArray *choices = [dict objectForKey:@"choices"];
        NSDictionary *choice = [choices count] ? [choices objectAtIndex:0] : nil;
        NSDictionary *delta = [choice objectForKey:@"delta"];
        if (![delta isKindOfClass:[NSDictionary class]]) {
            delta = [choice objectForKey:@"message"];
        }
        NSString *content = [delta objectForKey:@"content"];
        return [content isKindOfClass:[NSString class]] ? content : nil;
    }
    if (provider == AIProviderAnthropicMessages) {
        NSString *type = [dict objectForKey:@"type"];
        if ([type isEqualToString:@"content_block_delta"]) {
            NSDictionary *delta = [dict objectForKey:@"delta"];
            NSString *text = [delta objectForKey:@"text"];
            return [text isKindOfClass:[NSString class]] ? text : nil;
        }
        return nil;
    }

    NSString *type = [dict objectForKey:@"type"];
    if ([type isEqualToString:@"response.output_text.delta"]) {
        NSString *delta = [dict objectForKey:@"delta"];
        return [delta isKindOfClass:[NSString class]] ? delta : nil;
    }
    if ([type isEqualToString:@"response.refusal.delta"]) {
        NSString *delta = [dict objectForKey:@"delta"];
        return [delta isKindOfClass:[NSString class]] ? delta : nil;
    }
    return nil;
}

- (NSString *)reasoningDeltaFromJSON:(id)json provider:(AIProviderMode)provider
{
    if (![json isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSDictionary *dict = (NSDictionary *)json;
    if (provider == AIProviderOpenAIChat) {
        NSArray *choices = [dict objectForKey:@"choices"];
        NSDictionary *choice = [choices count] ? [choices objectAtIndex:0] : nil;
        NSDictionary *delta = [choice objectForKey:@"delta"];
        if (![delta isKindOfClass:[NSDictionary class]]) {
            delta = [choice objectForKey:@"message"];
        }
        id value = [delta objectForKey:@"reasoning_content"];
        if (![value isKindOfClass:[NSString class]]) {
            value = [delta objectForKey:@"reasoning"];
        }
        if (![value isKindOfClass:[NSString class]]) {
            value = [delta objectForKey:@"thinking"];
        }
        return [value isKindOfClass:[NSString class]] ? value : nil;
    }
    if (provider == AIProviderAnthropicMessages) {
        NSString *type = [dict objectForKey:@"type"];
        if ([type isEqualToString:@"content_block_delta"]) {
            NSDictionary *delta = [dict objectForKey:@"delta"];
            if ([[delta objectForKey:@"type"] isEqualToString:@"thinking_delta"]) {
                NSString *thinking = [delta objectForKey:@"thinking"];
                if ([thinking isKindOfClass:[NSString class]]) {
                    return thinking;
                }
                NSString *text = [delta objectForKey:@"text"];
                return [text isKindOfClass:[NSString class]] ? text : nil;
            }
            if ([[delta objectForKey:@"type"] isEqualToString:@"text_delta"]) {
                NSDictionary *block = [dict objectForKey:@"content_block"];
                if ([[block objectForKey:@"type"] isEqualToString:@"thinking"]) {
                    NSString *text = [delta objectForKey:@"text"];
                    return [text isKindOfClass:[NSString class]] ? text : nil;
                }
            }
        }
        return nil;
    }

    NSString *type = [dict objectForKey:@"type"];
    if ([type isEqualToString:@"response.reasoning_summary_text.delta"] ||
        [type isEqualToString:@"response.reasoning_text.delta"]) {
        NSString *delta = [dict objectForKey:@"delta"];
        return [delta isKindOfClass:[NSString class]] ? delta : nil;
    }
    return nil;
}

- (NSString *)finalTextFromJSON:(id)json provider:(AIProviderMode)provider
{
    if (![json isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSDictionary *dict = (NSDictionary *)json;
    if (provider == AIProviderOpenAIChat) {
        NSArray *choices = [dict objectForKey:@"choices"];
        NSDictionary *choice = [choices count] ? [choices objectAtIndex:0] : nil;
        NSDictionary *message = [choice objectForKey:@"message"];
        NSString *content = [message objectForKey:@"content"];
        return [content isKindOfClass:[NSString class]] ? content : nil;
    }
    if (provider == AIProviderAnthropicMessages) {
        NSMutableString *text = [NSMutableString string];
        for (NSDictionary *item in [dict objectForKey:@"content"]) {
            if ([[item objectForKey:@"type"] isEqualToString:@"text"]) {
                [text appendString:[item objectForKey:@"text"] ?: @""];
            }
        }
        return text;
    }

    NSString *outputText = [dict objectForKey:@"output_text"];
    if ([outputText isKindOfClass:[NSString class]]) {
        return outputText;
    }
    NSMutableString *text = [NSMutableString string];
    NSArray *output = [dict objectForKey:@"output"];
    for (NSDictionary *outputItem in output) {
        if (![[outputItem objectForKey:@"type"] isEqualToString:@"message"]) {
            continue;
        }
        NSArray *content = [outputItem objectForKey:@"content"];
        for (NSDictionary *contentItem in content) {
            NSString *value = [contentItem objectForKey:@"text"] ?: [contentItem objectForKey:@"output_text"];
            if ([value isKindOfClass:[NSString class]]) {
                [text appendString:value];
            }
        }
    }
    return text;
}

- (NSString *)finalReasoningFromJSON:(id)json provider:(AIProviderMode)provider
{
    if (![json isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSDictionary *dict = (NSDictionary *)json;
    if (provider == AIProviderOpenAIChat) {
        NSArray *choices = [dict objectForKey:@"choices"];
        NSDictionary *choice = [choices count] ? [choices objectAtIndex:0] : nil;
        NSDictionary *message = [choice objectForKey:@"message"];
        id value = [message objectForKey:@"reasoning_content"];
        if (![value isKindOfClass:[NSString class]]) {
            value = [message objectForKey:@"reasoning"];
        }
        return [value isKindOfClass:[NSString class]] ? value : nil;
    }
    if (provider == AIProviderAnthropicMessages) {
        NSMutableString *text = [NSMutableString string];
        for (NSDictionary *item in [dict objectForKey:@"content"]) {
            if ([[item objectForKey:@"type"] isEqualToString:@"thinking"]) {
                [text appendString:[item objectForKey:@"thinking"] ?: @""];
            }
        }
        return text;
    }

    if ([[dict objectForKey:@"type"] isEqualToString:@"response.completed"] ||
        [[dict objectForKey:@"type"] isEqualToString:@"response.incomplete"]) {
        NSDictionary *response = [dict objectForKey:@"response"];
        if ([response isKindOfClass:[NSDictionary class]]) {
            return [self finalReasoningFromJSON:response provider:provider];
        }
    }
    NSMutableString *text = [NSMutableString string];
    NSArray *output = [dict objectForKey:@"output"];
    for (NSDictionary *outputItem in output) {
        if (![[outputItem objectForKey:@"type"] isEqualToString:@"reasoning"]) {
            continue;
        }
        NSArray *summary = [outputItem objectForKey:@"summary"];
        for (NSDictionary *summaryItem in summary) {
            NSString *value = [summaryItem objectForKey:@"text"];
            if ([value isKindOfClass:[NSString class]]) {
                [text appendString:value];
            }
        }
        NSArray *content = [outputItem objectForKey:@"content"];
        for (NSDictionary *contentItem in content) {
            NSString *value = [contentItem objectForKey:@"text"];
            if ([value isKindOfClass:[NSString class]]) {
                [text appendString:value];
            }
        }
    }
    return text;
}

- (NSString *)imageBase64FromJSON:(id)json
{
    if (![json isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSDictionary *dict = (NSDictionary *)json;
    NSString *direct = [dict objectForKey:@"result"];
    if (![direct isKindOfClass:[NSString class]]) {
        direct = [dict objectForKey:@"image_base64"];
    }
    if (![direct isKindOfClass:[NSString class]]) {
        direct = [dict objectForKey:@"partial_image_b64"];
    }
    if ([direct isKindOfClass:[NSString class]] && [direct length] > 200) {
        return direct;
    }

    NSDictionary *item = [dict objectForKey:@"item"];
    NSString *itemResult = [item objectForKey:@"result"];
    if ([itemResult isKindOfClass:[NSString class]] && [itemResult length] > 200) {
        return itemResult;
    }

    NSArray *output = [dict objectForKey:@"output"];
    for (NSDictionary *outputItem in output) {
        if ([[outputItem objectForKey:@"type"] isEqualToString:@"image_generation_call"]) {
            NSString *result = [outputItem objectForKey:@"result"];
            if ([result isKindOfClass:[NSString class]] && [result length] > 200) {
                return result;
            }
        }
    }
    return nil;
}

- (void)finishWithErrorMessage:(NSString *)message raw:(NSString *)raw
{
    NSError *error = [NSError errorWithDomain:@"AIClient" code:self.statusCode ?: -1 userInfo:[NSDictionary dictionaryWithObject:message ?: @"请求失败" forKey:NSLocalizedDescriptionKey]];
    if (self.completionBlock) {
        self.completionBlock(error, self.accumulatedText, self.accumulatedReasoning, self.generatedImageBase64, raw);
    }
    [self cancel];
}

- (void)dealloc
{
    [self cancel];
    [_rawData release];
    [_utf8Buffer release];
    [_sseBuffer release];
    [_accumulatedText release];
    [_accumulatedReasoning release];
    [_generatedImageBase64 release];
    [_activeConfig release];
    [super dealloc];
}

@end
