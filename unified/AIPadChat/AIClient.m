#import "AIClient.h"
#import "AIMessage.h"
#import "AITool.h"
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
@property (nonatomic, copy) AIToolCallsBlock toolCallsBlock;
@property (nonatomic, copy) AICompletionBlock completionBlock;
@property (nonatomic, retain) AIConfig *activeConfig;
@property (nonatomic, assign) NSInteger statusCode;
@property (nonatomic, assign) BOOL sawSSE;
@property (nonatomic, retain) NSMutableDictionary *toolAccumulators;
@property (nonatomic, retain) NSMutableArray *toolOrder;
@property (nonatomic, retain) NSMutableDictionary *toolItemKeys;
@end

static AIMessage *AICloneMessage(AIMessage *message, NSArray *toolCalls)
{
    AIMessage *copy = [AIMessage messageWithRole:message.role text:message.text];
    copy.reasoning = message.reasoning;
    copy.date = message.date;
    copy.imageBase64 = message.imageBase64;
    copy.imageMimeType = message.imageMimeType;
    copy.toolCallId = message.toolCallId;
    copy.toolName = message.toolName;
    copy.toolCalls = toolCalls;
    return copy;
}

@implementation AIClient

- (void)sendMessages:(NSArray *)messages
              config:(AIConfig *)config
               delta:(AITextDeltaBlock)delta
           reasoning:(AITextDeltaBlock)reasoning
               image:(AIImageBlock)image
           toolCalls:(AIToolCallsBlock)toolCalls
          completion:(AICompletionBlock)completion
{
    [self cancel];
    self.activeConfig = [[config copy] autorelease];
    self.deltaBlock = delta;
    self.reasoningBlock = reasoning;
    self.imageBlock = image;
    self.toolCallsBlock = toolCalls;
    self.completionBlock = completion;
    self.rawData = [NSMutableData data];
    self.utf8Buffer = [NSMutableData data];
    self.sseBuffer = [NSMutableString string];
    self.accumulatedText = [NSMutableString string];
    self.accumulatedReasoning = [NSMutableString string];
    self.generatedImageBase64 = nil;
    self.statusCode = 0;
    self.sawSSE = NO;
    self.toolAccumulators = [NSMutableDictionary dictionary];
    self.toolOrder = [NSMutableArray array];
    self.toolItemKeys = [NSMutableDictionary dictionary];

    NSArray *cleanMessages = [self sanitizedMessages:messages];
    NSDictionary *body = [self requestBodyForMessages:cleanMessages config:config];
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
    self.toolCallsBlock = nil;
    self.completionBlock = nil;
    self.toolAccumulators = nil;
    self.toolOrder = nil;
    self.toolItemKeys = nil;
}

#pragma mark - Message sanitising

// Drops orphan tool results, and keeps assistant tool calls only when every call
// has a matching tool result. This keeps the history valid even after a stop,
// an error, or an app kill in the middle of the tool loop.
- (NSArray *)sanitizedMessages:(NSArray *)messages
{
    NSMutableArray *result = [NSMutableArray array];
    NSUInteger i = 0;
    NSUInteger n = [messages count];
    while (i < n) {
        AIMessage *message = [messages objectAtIndex:i];
        if ([message.role isEqualToString:@"tool"]) {
            i++;
            continue;
        }
        if ([message.role isEqualToString:@"assistant"] && [message.toolCalls count]) {
            NSUInteger j = i + 1;
            NSMutableArray *following = [NSMutableArray array];
            while (j < n) {
                AIMessage *candidate = [messages objectAtIndex:j];
                if (![candidate.role isEqualToString:@"tool"]) {
                    break;
                }
                [following addObject:candidate];
                j++;
            }
            NSMutableDictionary *byId = [NSMutableDictionary dictionary];
            for (AIMessage *toolMessage in following) {
                if ([toolMessage.toolCallId length]) {
                    [byId setObject:toolMessage forKey:toolMessage.toolCallId];
                }
            }
            NSMutableArray *keptCalls = [NSMutableArray array];
            NSMutableArray *keptTools = [NSMutableArray array];
            for (NSDictionary *call in message.toolCalls) {
                NSString *callId = [call objectForKey:@"id"];
                if (![callId isKindOfClass:[NSString class]] || ![callId length]) {
                    continue;
                }
                AIMessage *toolMessage = [byId objectForKey:callId];
                if (toolMessage) {
                    [keptCalls addObject:call];
                    [keptTools addObject:toolMessage];
                }
            }
            if ([keptCalls count]) {
                [result addObject:AICloneMessage(message, keptCalls)];
                [result addObjectsFromArray:keptTools];
            } else if ([message.text length] || [message.reasoning length] || [message.imageBase64 length]) {
                [result addObject:AICloneMessage(message, nil)];
            }
            i = j;
            continue;
        }
        [result addObject:message];
        i++;
    }
    return result;
}

#pragma mark - Tool call accumulation

- (NSMutableDictionary *)toolAccumulatorForKey:(NSString *)key
{
    NSMutableDictionary *acc = [self.toolAccumulators objectForKey:key];
    if (!acc) {
        acc = [NSMutableDictionary dictionary];
        [acc setObject:@"" forKey:@"id"];
        [acc setObject:@"" forKey:@"name"];
        [acc setObject:@"" forKey:@"arguments"];
        [self.toolAccumulators setObject:acc forKey:key];
        [self.toolOrder addObject:key];
    }
    return acc;
}

- (void)applyToolId:(NSString *)callId name:(NSString *)name argumentsAppend:(NSString *)argumentsFragment key:(NSString *)key
{
    NSMutableDictionary *acc = [self toolAccumulatorForKey:key];
    if ([callId isKindOfClass:[NSString class]] && [callId length]) {
        [acc setObject:callId forKey:@"id"];
    }
    if ([name isKindOfClass:[NSString class]] && [name length]) {
        NSString *existing = [acc objectForKey:@"name"] ?: @"";
        if ([existing length] == 0) {
            [acc setObject:name forKey:@"name"];
        } else if (![existing isEqualToString:name]) {
            if ([name hasPrefix:existing]) {
                [acc setObject:name forKey:@"name"];
            } else if (![existing hasSuffix:name]) {
                [acc setObject:[existing stringByAppendingString:name] forKey:@"name"];
            }
        }
    }
    if ([argumentsFragment isKindOfClass:[NSString class]] && [argumentsFragment length]) {
        NSString *existing = [acc objectForKey:@"arguments"] ?: @"";
        [acc setObject:[existing stringByAppendingString:argumentsFragment] forKey:@"arguments"];
    }
}

- (void)setToolId:(NSString *)callId name:(NSString *)name key:(NSString *)key
{
    NSMutableDictionary *acc = [self toolAccumulatorForKey:key];
    if ([callId isKindOfClass:[NSString class]] && [callId length]) {
        [acc setObject:callId forKey:@"id"];
    }
    if ([name isKindOfClass:[NSString class]] && [name length]) {
        [acc setObject:name forKey:@"name"];
    }
}

- (void)setToolArguments:(NSString *)fullArguments key:(NSString *)key
{
    if (![fullArguments isKindOfClass:[NSString class]]) {
        return;
    }
    NSMutableDictionary *acc = [self toolAccumulatorForKey:key];
    NSString *existing = [acc objectForKey:@"arguments"] ?: @"";
    if ([fullArguments length] || ![existing length]) {
        [acc setObject:fullArguments forKey:@"arguments"];
    }
}

- (NSArray *)currentToolCalls
{
    NSMutableArray *calls = [NSMutableArray array];
    for (NSString *key in self.toolOrder) {
        NSDictionary *acc = [self.toolAccumulators objectForKey:key];
        NSString *name = [acc objectForKey:@"name"] ?: @"";
        NSString *arguments = [acc objectForKey:@"arguments"] ?: @"";
        if ([name length] == 0 && [arguments length] == 0) {
            continue;
        }
        NSString *callId = [acc objectForKey:@"id"] ?: @"";
        if ([callId length] == 0) {
            callId = [NSString stringWithFormat:@"call_auto_%lu", (unsigned long)([calls count] + 1)];
        }
        [calls addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                          callId, @"id", name, @"name", arguments, @"arguments", nil]];
    }
    return calls;
}

- (NSString *)responsesKeyForItem:(NSDictionary *)item outputIndex:(NSInteger)outputIndex hasIndex:(BOOL)hasIndex
{
    NSString *itemId = [item objectForKey:@"id"];
    if (![itemId isKindOfClass:[NSString class]]) {
        itemId = nil;
    }
    if (hasIndex) {
        NSString *key = [NSString stringWithFormat:@"r-%ld", (long)outputIndex];
        if ([itemId length]) {
            [self.toolItemKeys setObject:key forKey:itemId];
        }
        return key;
    }
    if ([itemId length]) {
        NSString *key = [self.toolItemKeys objectForKey:itemId];
        if (key) {
            return key;
        }
        key = [NSString stringWithFormat:@"ri-%@", itemId];
        [self.toolItemKeys setObject:key forKey:itemId];
        return key;
    }
    NSString *callId = [item objectForKey:@"call_id"];
    if ([callId isKindOfClass:[NSString class]] && [callId length]) {
        for (NSString *key in self.toolOrder) {
            NSDictionary *acc = [self.toolAccumulators objectForKey:key];
            if ([[acc objectForKey:@"id"] isEqualToString:callId]) {
                return key;
            }
        }
    }
    return @"r-0";
}

- (NSString *)responsesItemKeyForEvent:(NSDictionary *)dict
{
    id outputIndex = [dict objectForKey:@"output_index"];
    if ([outputIndex isKindOfClass:[NSNumber class]]) {
        return [NSString stringWithFormat:@"r-%ld", (long)[outputIndex integerValue]];
    }
    NSString *itemId = [dict objectForKey:@"item_id"];
    if ([itemId isKindOfClass:[NSString class]] && [itemId length]) {
        NSString *key = [self.toolItemKeys objectForKey:itemId];
        if (key) {
            return key;
        }
    }
    return nil;
}

// Returns YES when any tool call data changed.
- (BOOL)processToolEventsFromJSON:(id)json provider:(AIProviderMode)provider
{
    if (![json isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    NSDictionary *dict = (NSDictionary *)json;
    BOOL changed = NO;
    if (provider == AIProviderOpenAIChat) {
        NSArray *choices = [dict objectForKey:@"choices"];
        NSDictionary *choice = [choices count] ? [choices objectAtIndex:0] : nil;
        if (![choice isKindOfClass:[NSDictionary class]]) {
            return NO;
        }
        NSDictionary *delta = [choice objectForKey:@"delta"];
        if (![delta isKindOfClass:[NSDictionary class]]) {
            delta = [choice objectForKey:@"message"];
        }
        if (![delta isKindOfClass:[NSDictionary class]]) {
            return NO;
        }
        id toolCalls = [delta objectForKey:@"tool_calls"];
        if ([toolCalls isKindOfClass:[NSArray class]]) {
            NSArray *array = (NSArray *)toolCalls;
            for (NSUInteger i = 0; i < [array count]; i++) {
                id entry = [array objectAtIndex:i];
                if (![entry isKindOfClass:[NSDictionary class]]) {
                    continue;
                }
                NSInteger index = (NSInteger)i;
                id indexValue = [entry objectForKey:@"index"];
                if ([indexValue isKindOfClass:[NSNumber class]]) {
                    index = [indexValue integerValue];
                }
                NSString *key = [NSString stringWithFormat:@"c-%ld", (long)index];
                NSString *callId = [entry objectForKey:@"id"];
                NSDictionary *function = [entry objectForKey:@"function"];
                if (![function isKindOfClass:[NSDictionary class]]) {
                    function = entry;
                }
                NSString *name = [function objectForKey:@"name"];
                id args = [function objectForKey:@"arguments"];
                NSString *fragment = nil;
                if ([args isKindOfClass:[NSString class]]) {
                    fragment = args;
                } else if ([args isKindOfClass:[NSDictionary class]] || [args isKindOfClass:[NSArray class]]) {
                    fragment = AIJSONStringFromObject(args);
                }
                [self applyToolId:callId name:name argumentsAppend:fragment key:key];
                changed = YES;
            }
        }
        NSDictionary *functionCall = [delta objectForKey:@"function_call"];
        if ([functionCall isKindOfClass:[NSDictionary class]]) {
            NSString *name = [functionCall objectForKey:@"name"];
            id args = [functionCall objectForKey:@"arguments"];
            NSString *fragment = [args isKindOfClass:[NSString class]] ? args : nil;
            [self applyToolId:nil name:name argumentsAppend:fragment key:@"c-legacy"];
            changed = YES;
        }
        return changed;
    }

    if (provider == AIProviderAnthropicMessages) {
        NSString *type = [dict objectForKey:@"type"];
        if ([type isEqualToString:@"content_block_start"]) {
            NSDictionary *block = [dict objectForKey:@"content_block"];
            if ([[block objectForKey:@"type"] isEqualToString:@"tool_use"]) {
                NSInteger index = [[dict objectForKey:@"index"] integerValue];
                NSString *key = [NSString stringWithFormat:@"a-%ld", (long)index];
                NSString *callId = [block objectForKey:@"id"];
                NSString *name = [block objectForKey:@"name"];
                [self setToolId:callId name:name key:key];
                id input = [block objectForKey:@"input"];
                if ([input isKindOfClass:[NSDictionary class]] && [[input allKeys] count] > 0) {
                    [self setToolArguments:AIJSONStringFromObject(input) key:key];
                }
                changed = YES;
            }
        } else if ([type isEqualToString:@"content_block_delta"]) {
            NSDictionary *delta = [dict objectForKey:@"delta"];
            if ([[delta objectForKey:@"type"] isEqualToString:@"input_json_delta"]) {
                NSInteger index = [[dict objectForKey:@"index"] integerValue];
                NSString *key = [NSString stringWithFormat:@"a-%ld", (long)index];
                NSString *partial = [delta objectForKey:@"partial_json"];
                if ([partial isKindOfClass:[NSString class]] && [partial length]) {
                    [self applyToolId:nil name:nil argumentsAppend:partial key:key];
                    changed = YES;
                }
            }
        }
        return changed;
    }

    // Responses API
    NSString *type = [dict objectForKey:@"type"];
    if ([type isEqualToString:@"response.output_item.added"] || [type isEqualToString:@"response.output_item.done"]) {
        NSDictionary *item = [dict objectForKey:@"item"];
        if ([[item objectForKey:@"type"] isEqualToString:@"function_call"]) {
            id indexValue = [dict objectForKey:@"output_index"];
            BOOL hasIndex = [indexValue isKindOfClass:[NSNumber class]];
            NSInteger outputIndex = hasIndex ? [indexValue integerValue] : 0;
            NSString *key = [self responsesKeyForItem:item outputIndex:outputIndex hasIndex:hasIndex];
            NSString *callId = [item objectForKey:@"call_id"];
            if (![callId isKindOfClass:[NSString class]] || ![callId length]) {
                callId = [item objectForKey:@"id"];
            }
            NSString *name = [item objectForKey:@"name"];
            [self setToolId:callId name:name key:key];
            if ([type isEqualToString:@"response.output_item.done"]) {
                id args = [item objectForKey:@"arguments"];
                if ([args isKindOfClass:[NSString class]]) {
                    [self setToolArguments:args key:key];
                } else if ([args isKindOfClass:[NSDictionary class]] || [args isKindOfClass:[NSArray class]]) {
                    [self setToolArguments:AIJSONStringFromObject(args) key:key];
                }
            }
            changed = YES;
        }
    } else if ([type isEqualToString:@"response.function_call_arguments.delta"]) {
        NSString *key = [self responsesItemKeyForEvent:dict];
        NSString *delta = [dict objectForKey:@"delta"];
        if ([key length] && [delta isKindOfClass:[NSString class]] && [delta length]) {
            [self applyToolId:nil name:nil argumentsAppend:delta key:key];
            changed = YES;
        }
    } else if ([type isEqualToString:@"response.function_call_arguments.done"]) {
        NSString *key = [self responsesItemKeyForEvent:dict];
        NSString *arguments = [dict objectForKey:@"arguments"];
        if ([key length] && [arguments isKindOfClass:[NSString class]]) {
            [self setToolArguments:arguments key:key];
            changed = YES;
        }
    } else if ([type isEqualToString:@"response.completed"] || [type isEqualToString:@"response.incomplete"]) {
        NSDictionary *response = [dict objectForKey:@"response"];
        NSArray *output = [response isKindOfClass:[NSDictionary class]] ? [response objectForKey:@"output"] : nil;
        if ([output isKindOfClass:[NSArray class]]) {
            NSUInteger position = 0;
            for (id outputItem in (NSArray *)output) {
                if ([outputItem isKindOfClass:[NSDictionary class]] &&
                    [[outputItem objectForKey:@"type"] isEqualToString:@"function_call"]) {
                    NSDictionary *item = (NSDictionary *)outputItem;
                    NSString *itemId = [item objectForKey:@"id"];
                    NSString *key = [itemId isKindOfClass:[NSString class]] ? [self.toolItemKeys objectForKey:itemId] : nil;
                    if (![key length]) {
                        key = [NSString stringWithFormat:@"r-%lu", (unsigned long)position];
                    }
                    NSString *callId = [item objectForKey:@"call_id"];
                    if (![callId isKindOfClass:[NSString class]] || ![callId length]) {
                        callId = itemId;
                    }
                    [self setToolId:callId name:[item objectForKey:@"name"] key:key];
                    id args = [item objectForKey:@"arguments"];
                    if ([args isKindOfClass:[NSString class]]) {
                        [self setToolArguments:args key:key];
                    }
                    changed = YES;
                }
                position++;
            }
        }
    }
    return changed;
}

- (NSArray *)finalToolCallsFromJSON:(id)json provider:(AIProviderMode)provider
{
    if (![json isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    NSDictionary *dict = (NSDictionary *)json;
    NSMutableArray *calls = [NSMutableArray array];
    if (provider == AIProviderOpenAIChat) {
        NSArray *choices = [dict objectForKey:@"choices"];
        NSDictionary *choice = [choices count] ? [choices objectAtIndex:0] : nil;
        NSDictionary *message = [choice isKindOfClass:[NSDictionary class]] ? [choice objectForKey:@"message"] : nil;
        id toolCalls = [message objectForKey:@"tool_calls"];
        if ([toolCalls isKindOfClass:[NSArray class]]) {
            NSInteger fallbackIndex = 0;
            for (id entry in (NSArray *)toolCalls) {
                if (![entry isKindOfClass:[NSDictionary class]]) {
                    continue;
                }
                NSDictionary *function = [entry objectForKey:@"function"];
                if (![function isKindOfClass:[NSDictionary class]]) {
                    function = entry;
                }
                NSString *callId = [entry objectForKey:@"id"];
                if (![callId isKindOfClass:[NSString class]] || ![callId length]) {
                    callId = [NSString stringWithFormat:@"call_auto_%ld", (long)(++fallbackIndex)];
                }
                NSString *name = [function objectForKey:@"name"] ?: @"";
                id args = [function objectForKey:@"arguments"];
                NSString *arguments = @"";
                if ([args isKindOfClass:[NSString class]]) {
                    arguments = args;
                } else if ([args isKindOfClass:[NSDictionary class]] || [args isKindOfClass:[NSArray class]]) {
                    arguments = AIJSONStringFromObject(args);
                }
                [calls addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                  callId, @"id", name, @"name", arguments, @"arguments", nil]];
            }
        }
        NSDictionary *functionCall = [message objectForKey:@"function_call"];
        if ([calls count] == 0 && [functionCall isKindOfClass:[NSDictionary class]]) {
            NSString *name = [functionCall objectForKey:@"name"] ?: @"";
            id args = [functionCall objectForKey:@"arguments"];
            NSString *arguments = [args isKindOfClass:[NSString class]] ? args : @"";
            [calls addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                              @"call_auto_1", @"id", name, @"name", arguments, @"arguments", nil]];
        }
    } else if (provider == AIProviderAnthropicMessages) {
        for (id item in [dict objectForKey:@"content"]) {
            if (![item isKindOfClass:[NSDictionary class]]) {
                continue;
            }
            if (![[item objectForKey:@"type"] isEqualToString:@"tool_use"]) {
                continue;
            }
            NSString *callId = [item objectForKey:@"id"] ?: @"";
            NSString *name = [item objectForKey:@"name"] ?: @"";
            id input = [item objectForKey:@"input"];
            NSString *arguments = @"";
            if ([input isKindOfClass:[NSDictionary class]] || [input isKindOfClass:[NSArray class]]) {
                arguments = AIJSONStringFromObject(input);
            } else if ([input isKindOfClass:[NSString class]]) {
                arguments = input;
            }
            [calls addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                              callId, @"id", name, @"name", arguments, @"arguments", nil]];
        }
    } else {
        for (id outputItem in [dict objectForKey:@"output"]) {
            if (![outputItem isKindOfClass:[NSDictionary class]]) {
                continue;
            }
            if (![[outputItem objectForKey:@"type"] isEqualToString:@"function_call"]) {
                continue;
            }
            NSString *callId = [outputItem objectForKey:@"call_id"];
            if (![callId isKindOfClass:[NSString class]] || ![callId length]) {
                callId = [outputItem objectForKey:@"id"] ?: @"";
            }
            NSString *name = [outputItem objectForKey:@"name"] ?: @"";
            id args = [outputItem objectForKey:@"arguments"];
            NSString *arguments = @"";
            if ([args isKindOfClass:[NSString class]]) {
                arguments = args;
            } else if ([args isKindOfClass:[NSDictionary class]] || [args isKindOfClass:[NSArray class]]) {
                arguments = AIJSONStringFromObject(args);
            }
            [calls addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                              callId, @"id", name, @"name", arguments, @"arguments", nil]];
        }
    }
    return [calls count] ? calls : nil;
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
        if ([message.role isEqualToString:@"tool"]) {
            if (![message.text length]) {
                continue;
            }
            [input addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                              @"function_call_output", @"type",
                              message.toolCallId ?: @"", @"call_id",
                              message.text ?: @"", @"output",
                              nil]];
            continue;
        }
        if (![message hasVisibleContent]) {
            continue;
        }
        if ([message.role isEqualToString:@"assistant"] && [message.toolCalls count]) {
            if ([message.text length]) {
                [input addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                  @"assistant", @"role", message.text, @"content", nil]];
            }
            for (NSDictionary *call in message.toolCalls) {
                NSString *arguments = [call objectForKey:@"arguments"];
                if (![arguments isKindOfClass:[NSString class]] || ![arguments length]) {
                    arguments = @"{}";
                }
                [input addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                  @"function_call", @"type",
                                  [call objectForKey:@"id"] ?: @"", @"call_id",
                                  [call objectForKey:@"name"] ?: @"", @"name",
                                  arguments, @"arguments",
                                  nil]];
            }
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
    if (config.toolsEnabled) {
        for (NSDictionary *def in [AITool toolDefinitions]) {
            [tools addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                              @"function", @"type",
                              [def objectForKey:@"name"], @"name",
                              [def objectForKey:@"description"], @"description",
                              [def objectForKey:@"parameters"], @"parameters",
                              nil]];
        }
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
        if ([message.role isEqualToString:@"tool"]) {
            [chatMessages addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                     @"tool", @"role",
                                     message.toolCallId ?: @"", @"tool_call_id",
                                     message.text ?: @"", @"content",
                                     nil]];
            continue;
        }
        if (![message hasVisibleContent]) {
            continue;
        }
        if ([message.role isEqualToString:@"assistant"] && [message.toolCalls count]) {
            NSMutableArray *calls = [NSMutableArray array];
            for (NSDictionary *call in message.toolCalls) {
                NSString *arguments = [call objectForKey:@"arguments"];
                if (![arguments isKindOfClass:[NSString class]] || ![arguments length]) {
                    arguments = @"{}";
                }
                NSDictionary *function = [NSDictionary dictionaryWithObjectsAndKeys:
                                          [call objectForKey:@"name"] ?: @"", @"name",
                                          arguments, @"arguments",
                                          nil];
                [calls addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                  [call objectForKey:@"id"] ?: @"", @"id",
                                  @"function", @"type",
                                  function, @"function",
                                  nil]];
            }
            [chatMessages addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                     @"assistant", @"role",
                                     message.text ?: @"", @"content",
                                     calls, @"tool_calls",
                                     nil]];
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
    if (config.toolsEnabled) {
        NSMutableArray *tools = [NSMutableArray array];
        for (NSDictionary *def in [AITool toolDefinitions]) {
            NSDictionary *function = [NSDictionary dictionaryWithObjectsAndKeys:
                                      [def objectForKey:@"name"], @"name",
                                      [def objectForKey:@"description"], @"description",
                                      [def objectForKey:@"parameters"], @"parameters",
                                      nil];
            [tools addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                              @"function", @"type",
                              function, @"function",
                              nil]];
        }
        if ([tools count]) {
            [body setObject:tools forKey:@"tools"];
            [body setObject:@"auto" forKey:@"tool_choice"];
        }
    }
    return body;
}

- (NSDictionary *)anthropicBodyForMessages:(NSArray *)messages config:(AIConfig *)config
{
    NSMutableArray *anthropicMessages = [NSMutableArray array];
    NSUInteger index = 0;
    NSUInteger count = [messages count];
    while (index < count) {
        AIMessage *message = [messages objectAtIndex:index];
        if ([message.role isEqualToString:@"tool"]) {
            NSMutableArray *content = [NSMutableArray array];
            while (index < count) {
                AIMessage *toolMessage = [messages objectAtIndex:index];
                if (![toolMessage.role isEqualToString:@"tool"]) {
                    break;
                }
                [content addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                    @"tool_result", @"type",
                                    toolMessage.toolCallId ?: @"", @"tool_use_id",
                                    toolMessage.text ?: @"", @"content",
                                    nil]];
                index++;
            }
            if ([content count]) {
                [anthropicMessages addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                              @"user", @"role", content, @"content", nil]];
            }
            continue;
        }
        if (![message hasVisibleContent]) {
            index++;
            continue;
        }
        BOOL isAssistant = [message.role isEqualToString:@"assistant"];
        NSMutableDictionary *item = [NSMutableDictionary dictionary];
        [item setObject:isAssistant ? @"assistant" : @"user" forKey:@"role"];
        NSMutableArray *content = [NSMutableArray array];
        if ([message.text length]) {
            [content addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"text", @"type", message.text, @"text", nil]];
        }
        if (isAssistant && [message.toolCalls count]) {
            for (NSDictionary *call in message.toolCalls) {
                NSDictionary *input = nil;
                NSString *arguments = [call objectForKey:@"arguments"];
                if ([arguments isKindOfClass:[NSString class]] && [arguments length]) {
                    id parsed = AIJSONObjectFromData([arguments dataUsingEncoding:NSUTF8StringEncoding], NULL);
                    if ([parsed isKindOfClass:[NSDictionary class]]) {
                        input = (NSDictionary *)parsed;
                    }
                }
                if (!input) {
                    input = [NSDictionary dictionary];
                }
                [content addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                                    @"tool_use", @"type",
                                    [call objectForKey:@"id"] ?: @"", @"id",
                                    [call objectForKey:@"name"] ?: @"", @"name",
                                    input, @"input",
                                    nil]];
            }
        }
        if ([message.imageBase64 length] && !isAssistant) {
            NSDictionary *source = [NSDictionary dictionaryWithObjectsAndKeys:
                                    @"base64", @"type",
                                    message.imageMimeType ?: @"image/jpeg", @"media_type",
                                    message.imageBase64, @"data",
                                    nil];
            [content addObject:[NSDictionary dictionaryWithObjectsAndKeys:@"image", @"type", source, @"source", nil]];
        }
        if ([content count]) {
            [item setObject:content forKey:@"content"];
            [anthropicMessages addObject:item];
        }
        index++;
    }

    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    [body setObject:config.model ?: @"" forKey:@"model"];
    [body setObject:anthropicMessages forKey:@"messages"];
    [body setObject:[NSNumber numberWithInteger:4096] forKey:@"max_tokens"];
    [body setObject:[NSNumber numberWithBool:YES] forKey:@"stream"];
    // Anthropic extended thinking requires echoing thinking blocks (with signatures)
    // back during tool loops; we do not persist those signatures, so skip thinking
    // while tools are enabled.
    NSInteger thinkingBudget = config.toolsEnabled ? 0 : [self anthropicThinkingBudgetForEffort:config.reasoningEffort];
    if (thinkingBudget > 0) {
        [body setObject:[NSNumber numberWithInteger:MAX(8192, thinkingBudget + 1024)] forKey:@"max_tokens"];
        NSDictionary *thinking = [NSDictionary dictionaryWithObjectsAndKeys:
                                  @"enabled", @"type",
                                  [NSNumber numberWithInteger:thinkingBudget], @"budget_tokens",
                                  nil];
        [body setObject:thinking forKey:@"thinking"];
    }
    if (config.toolsEnabled) {
        NSMutableArray *tools = [NSMutableArray array];
        for (NSDictionary *def in [AITool toolDefinitions]) {
            [tools addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                              [def objectForKey:@"name"], @"name",
                              [def objectForKey:@"description"], @"description",
                              [def objectForKey:@"parameters"], @"input_schema",
                              nil]];
        }
        if ([tools count]) {
            [body setObject:tools forKey:@"tools"];
        }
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

    NSArray *toolCalls = nil;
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
        toolCalls = [self finalToolCallsFromJSON:json provider:self.activeConfig.providerMode];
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
    if (toolCalls == nil) {
        NSArray *streamed = [self currentToolCalls];
        toolCalls = [streamed count] ? streamed : nil;
    }

    if (self.completionBlock) {
        self.completionBlock(nil, self.accumulatedText, self.accumulatedReasoning, self.generatedImageBase64, toolCalls, raw);
    }
    [self cancel];
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error
{
    NSString *raw = [[[NSString alloc] initWithData:self.rawData encoding:NSUTF8StringEncoding] autorelease];
    if (self.completionBlock) {
        self.completionBlock(error, self.accumulatedText, self.accumulatedReasoning, self.generatedImageBase64, nil, raw);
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

    BOOL toolChanged = [self processToolEventsFromJSON:json provider:self.activeConfig.providerMode];
    if (toolChanged && self.toolCallsBlock) {
        self.toolCallsBlock([self currentToolCalls]);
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
        self.completionBlock(error, self.accumulatedText, self.accumulatedReasoning, self.generatedImageBase64, nil, raw);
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
    [_toolAccumulators release];
    [_toolOrder release];
    [_toolItemKeys release];
    [super dealloc];
}

@end
