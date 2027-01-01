#import "AITool.h"
#import "AIUtilities.h"
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>
#import <string.h>
#import <ctype.h>
#import <stdlib.h>

#pragma mark - Small helpers

static NSString *AIURLEncode(NSString *string)
{
    NSString *escaped = (NSString *)CFURLCreateStringByAddingPercentEscapes(
        kCFAllocatorDefault,
        (CFStringRef)(string ?: @""),
        NULL,
        CFSTR(":/?#[]@!$&'()*+,;="),
        kCFStringEncodingUTF8);
    return [escaped autorelease];
}

static NSString *AIStringFromCodePoint(unsigned int cp)
{
    if (cp == 0) {
        return @"";
    }
    if (cp <= 0xFFFF) {
        unichar c = (unichar)cp;
        return [NSString stringWithCharacters:&c length:1];
    }
    if (cp <= 0x10FFFF) {
        cp -= 0x10000;
        unichar chars[2];
        chars[0] = (unichar)(0xD800 + (cp >> 10));
        chars[1] = (unichar)(0xDC00 + (cp & 0x3FF));
        return [NSString stringWithCharacters:chars length:2];
    }
    return nil;
}

static NSString *AIDecodeEntity(NSString *entity)
{
    if ([entity length] == 0) {
        return nil;
    }
    if ([entity hasPrefix:@"#"]) {
        unsigned int code = 0;
        if ([entity length] > 2) {
            unichar second = [entity characterAtIndex:1];
            if (second == 'x' || second == 'X') {
                NSScanner *scanner = [NSScanner scannerWithString:[entity substringFromIndex:2]];
                if (![scanner scanHexInt:&code]) {
                    return nil;
                }
            } else {
                code = (unsigned int)[[entity substringFromIndex:1] integerValue];
            }
        } else {
            code = (unsigned int)[[entity substringFromIndex:1] integerValue];
        }
        return AIStringFromCodePoint(code);
    }
    static NSDictionary *map = nil;
    if (!map) {
        map = [[NSDictionary alloc] initWithObjectsAndKeys:
               @"&", @"amp", @"<", @"lt", @">", @"gt", @"\"", @"quot", @"'", @"apos",
               @" ", @"nbsp", @"…", @"hellip", @"—", @"mdash", @"–", @"ndash",
               @"“", @"ldquo", @"”", @"rdquo", @"‘", @"lsquo", @"’", @"rsquo",
               @"·", @"middot", @"•", @"bull", @"©", @"copy", @"®", @"reg", @"™", @"trade",
               @"×", @"times", @"÷", @"divide", @"°", @"deg", @"«", @"laquo", @"»", @"raquo",
               @"¥", @"yen", @"€", @"euro", @"£", @"pound", @"→", @"rarr", @"←", @"larr",
               @"↑", @"uarr", @"↓", @"darr",
               nil];
    }
    return [map objectForKey:entity];
}

static NSString *AIDecodeHTMLEntities(NSString *string)
{
    if ([string length] == 0 || [string rangeOfString:@"&"].location == NSNotFound) {
        return string;
    }
    NSUInteger length = [string length];
    NSMutableString *out = [NSMutableString stringWithCapacity:length];
    NSUInteger i = 0;
    while (i < length) {
        unichar c = [string characterAtIndex:i];
        if (c == '&' && i + 2 < length) {
            NSUInteger searchLen = length - i - 1;
            if (searchLen > 12) {
                searchLen = 12;
            }
            NSRange semi = [string rangeOfString:@";" options:0 range:NSMakeRange(i + 1, searchLen)];
            if (semi.location != NSNotFound) {
                NSString *entity = [string substringWithRange:NSMakeRange(i + 1, semi.location - i - 1)];
                NSString *decoded = AIDecodeEntity(entity);
                if (decoded) {
                    [out appendString:decoded];
                    i = semi.location + 1;
                    continue;
                }
            }
        }
        [out appendFormat:@"%C", c];
        i++;
    }
    return out;
}

static NSString *AIReplaceRegex(NSString *text, NSString *pattern, NSString *replacement)
{
    if ([text length] == 0) {
        return text;
    }
    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                           options:NSRegularExpressionCaseInsensitive
                                                                             error:&error];
    if (!regex) {
        return text;
    }
    return [regex stringByReplacingMatchesInString:text
                                           options:0
                                             range:NSMakeRange(0, [text length])
                                      withTemplate:replacement];
}

static NSString *AIExtractHTMLTitle(NSString *html)
{
    if ([html length] == 0) {
        return @"";
    }
    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"<title[^>]*>(.*?)</title>"
                                                                           options:NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators
                                                                             error:&error];
    if (!regex) {
        return @"";
    }
    NSTextCheckingResult *match = [regex firstMatchInString:html options:0 range:NSMakeRange(0, [html length])];
    if (!match || [match numberOfRanges] < 2) {
        return @"";
    }
    NSString *title = [html substringWithRange:[match rangeAtIndex:1]];
    title = AIDecodeHTMLEntities(title);
    title = [title stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    title = [title stringByReplacingOccurrencesOfString:@"\r" withString:@" "];
    title = [title stringByReplacingOccurrencesOfString:@"\t" withString:@" "];
    return AITrimmedString(title);
}

static NSString *AIStripTagsToText(NSString *html)
{
    if ([html length] == 0) {
        return @"";
    }
    NSString *text = html;
    // Bound the work for very large pages on low-memory devices.
    if ([text length] > 500000) {
        text = [text substringToIndex:500000];
    }
    text = AIReplaceRegex(text, @"<!--.*?-->", @"");
    text = AIReplaceRegex(text, @"<script\\b[^>]*>.*?</script>", @"");
    text = AIReplaceRegex(text, @"<style\\b[^>]*>.*?</style>", @"");
    text = AIReplaceRegex(text, @"<noscript\\b[^>]*>.*?</noscript>", @"");
    text = AIReplaceRegex(text, @"<head\\b[^>]*>.*?</head>", @"");
    text = AIReplaceRegex(text, @"<br\\s*/?>", @"\n");
    text = AIReplaceRegex(text, @"</(p|div|li|tr|h[1-6]|section|article|header|footer|blockquote|pre|table|ul|ol)>", @"\n");
    text = AIReplaceRegex(text, @"<li\\b[^>]*>", @"\n- ");
    text = AIReplaceRegex(text, @"<[^>]*>", @"");
    text = AIDecodeHTMLEntities(text);
    text = [text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    text = [text stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    text = [text stringByReplacingOccurrencesOfString:@"\t" withString:@" "];

    NSArray *rawLines = [text componentsSeparatedByString:@"\n"];
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *rawLine in rawLines) {
        NSString *line = AIReplaceRegex(rawLine, @"[ ]{2,}", @" ");
        line = AITrimmedString(line);
        if ([line length]) {
            [lines addObject:line];
        }
    }
    return [lines componentsJoinedByString:@"\n"];
}

static NSString *AIDecodeTextData(NSData *data)
{
    if (!data || [data length] == 0) {
        return @"";
    }
    NSString *text = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    if (text) {
        return text;
    }
    NSStringEncoding gb = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
    text = [[[NSString alloc] initWithData:data encoding:gb] autorelease];
    if (text) {
        return text;
    }
    text = [[[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding] autorelease];
    return text ?: @"";
}

static NSString *AITruncateString(NSString *string, NSInteger maxLength, BOOL *didTruncate)
{
    if (didTruncate) {
        *didTruncate = NO;
    }
    if (maxLength <= 0 || [string length] <= (NSUInteger)maxLength) {
        return string ?: @"";
    }
    if (didTruncate) {
        *didTruncate = YES;
    }
    NSRange range = NSMakeRange(0, (NSUInteger)maxLength);
    // Avoid cutting a surrogate pair in half.
    unichar last = [string characterAtIndex:range.length - 1];
    if (last >= 0xD800 && last <= 0xDBFF && range.length > 1) {
        range.length -= 1;
    }
    return [string substringWithRange:range];
}

static NSString *AIStringArg(NSDictionary *args, NSString *key)
{
    id value = [args objectForKey:key];
    if ([value isKindOfClass:[NSString class]]) {
        return value;
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value stringValue];
    }
    return @"";
}

static NSInteger AIIntegerArg(NSDictionary *args, NSString *key, NSInteger fallback)
{
    id value = [args objectForKey:key];
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value integerValue];
    }
    if ([value isKindOfClass:[NSString class]] && [value length]) {
        return [value integerValue];
    }
    return fallback;
}

#pragma mark - HTTP fetcher

typedef void (^AIFetchCompletion)(NSData *data, NSInteger statusCode, NSString *errorMessage);

@interface AIHTTPFetcher : NSObject <NSURLConnectionDataDelegate>
@property (nonatomic, retain) NSURLConnection *connection;
@property (nonatomic, retain) NSMutableData *data;
@property (nonatomic, assign) NSUInteger maxBytes;
@property (nonatomic, assign) NSInteger statusCode;
@property (nonatomic, assign) BOOL truncated;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, copy) AIFetchCompletion completion;
- (void)finishWithError:(NSString *)errorMessage;
+ (void)fetchURLString:(NSString *)urlString
              maxBytes:(NSUInteger)maxBytes
               timeout:(NSTimeInterval)timeout
            completion:(AIFetchCompletion)completion;
@end

@implementation AIHTTPFetcher

+ (void)fetchURLString:(NSString *)urlString
              maxBytes:(NSUInteger)maxBytes
               timeout:(NSTimeInterval)timeout
            completion:(AIFetchCompletion)completion
{
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url || !([[url scheme] isEqualToString:@"http"] || [[url scheme] isEqualToString:@"https"])) {
        if (completion) {
            completion(nil, 0, @"无效的链接");
        }
        return;
    }
    AIHTTPFetcher *fetcher = [[AIHTTPFetcher alloc] init];
    fetcher.maxBytes = maxBytes;
    fetcher.data = [NSMutableData data];
    fetcher.completion = completion;

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalAndRemoteCacheData
                                                       timeoutInterval:timeout > 0 ? timeout : 25.0];
    [request setHTTPMethod:@"GET"];
    [request setValue:@"Mozilla/5.0 (iPad; CPU OS 9_3_5 like Mac OS X) AppleWebKit/601.1 (KHTML, like Gecko) Version/9.0 Mobile/13G36 Safari/601.1"
   forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"zh-CN,zh;q=0.9,en;q=0.6" forHTTPHeaderField:@"Accept-Language"];
    [request setValue:@"text/html,application/xhtml+xml,application/xml;q=0.9,application/json;q=0.8,*/*;q=0.7"
   forHTTPHeaderField:@"Accept"];

    NSURLConnection *connection = [[[NSURLConnection alloc] initWithRequest:request delegate:fetcher startImmediately:NO] autorelease];
    fetcher.connection = connection;
    if (!connection) {
        [fetcher finishWithError:@"无法创建连接"];
        return;
    }
    [connection scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [connection start];
}

- (void)finishWithError:(NSString *)errorMessage
{
    if (self.finished) {
        return;
    }
    self.finished = YES;
    [self.connection cancel];
    self.connection = nil;
    NSData *snapshot = [NSData dataWithData:self.data ?: [NSData data]];
    AIFetchCompletion block = self.completion;
    if (block) {
        block(snapshot, self.statusCode, errorMessage);
    }
    self.completion = nil;
    [self autorelease];
}

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response
{
    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        self.statusCode = [(NSHTTPURLResponse *)response statusCode];
    }
    [self.data setLength:0];
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)chunk
{
    NSUInteger current = [self.data length];
    if (current >= self.maxBytes) {
        self.truncated = YES;
        [self finishWithError:nil];
        return;
    }
    NSUInteger remaining = self.maxBytes - current;
    if ([chunk length] > remaining) {
        [self.data appendData:[chunk subdataWithRange:NSMakeRange(0, remaining)]];
        self.truncated = YES;
        [self finishWithError:nil];
        return;
    }
    [self.data appendData:chunk];
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection
{
    [self finishWithError:nil];
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error
{
    [self finishWithError:[error localizedDescription] ?: @"网络错误"];
}

- (void)dealloc
{
    [_connection cancel];
    [_connection release];
    [_data release];
    [_completion release];
    [super dealloc];
}

@end

#pragma mark - RSS parser for web_search

@interface AIRSSParser : NSObject <NSXMLParserDelegate>
@property (nonatomic, retain) NSMutableArray *items;
@property (nonatomic, retain) NSMutableDictionary *current;
@property (nonatomic, retain) NSMutableString *textBuffer;
@property (nonatomic, copy) NSString *currentElement;
- (NSArray *)parseData:(NSData *)data;
@end

@implementation AIRSSParser

- (id)init
{
    self = [super init];
    if (self) {
        self.items = [NSMutableArray array];
        self.textBuffer = [NSMutableString string];
    }
    return self;
}

- (NSArray *)parseData:(NSData *)data
{
    if (!data || [data length] == 0) {
        return [NSArray array];
    }
    NSXMLParser *parser = [[[NSXMLParser alloc] initWithData:data] autorelease];
    parser.delegate = self;
    parser.shouldProcessNamespaces = NO;
    parser.shouldResolveExternalEntities = NO;
    [parser parse];
    return self.items;
}

- (BOOL)isKnownField:(NSString *)name
{
    return [name isEqualToString:@"title"] || [name isEqualToString:@"link"] || [name isEqualToString:@"description"];
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)elementName namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName attributes:(NSDictionary *)attributeDict
{
    if ([elementName isEqualToString:@"item"]) {
        self.current = [NSMutableDictionary dictionary];
        self.currentElement = nil;
        [self.textBuffer setString:@""];
        return;
    }
    if (self.current && ![self.currentElement length] && [self isKnownField:elementName]) {
        self.currentElement = elementName;
        [self.textBuffer setString:@""];
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string
{
    if (self.current && [self.currentElement length] && string) {
        [self.textBuffer appendString:string];
    }
}

- (void)parser:(NSXMLParser *)parser foundCDATA:(NSData *)CDATABlock
{
    if (self.current && [self.currentElement length] && CDATABlock) {
        NSString *text = [[[NSString alloc] initWithData:CDATABlock encoding:NSUTF8StringEncoding] autorelease];
        if (text) {
            [self.textBuffer appendString:text];
        }
    }
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)elementName namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName
{
    if ([elementName isEqualToString:@"item"]) {
        if (self.current) {
            [self.items addObject:self.current];
        }
        self.current = nil;
        self.currentElement = nil;
        [self.textBuffer setString:@""];
        return;
    }
    if (self.current && [self.currentElement isEqualToString:elementName]) {
        NSString *value = AITrimmedString([NSString stringWithString:self.textBuffer ?: @""]);
        if ([value length]) {
            [self.current setObject:value forKey:self.currentElement];
        }
        self.currentElement = nil;
        [self.textBuffer setString:@""];
    }
}

- (void)dealloc
{
    [_items release];
    [_current release];
    [_textBuffer release];
    [_currentElement release];
    [super dealloc];
}

@end

#pragma mark - Expression evaluator

typedef struct {
    const char *p;
    int error;
} AIMathParser;

static void AIMathSkip(AIMathParser *ps)
{
    while (*ps->p == ' ' || *ps->p == '\t' || *ps->p == '\n' || *ps->p == '\r') {
        ps->p++;
    }
}

static double AIMathParseExpr(AIMathParser *ps);

static double AIMathApplyFunction(const char *name, double *args, int argc, int *error)
{
    if (argc < 1) {
        *error = 1;
        return 0.0;
    }
    if (argc == 1) {
        double x = args[0];
        if (strcmp(name, "sqrt") == 0) return sqrt(x);
        if (strcmp(name, "cbrt") == 0) return cbrt(x);
        if (strcmp(name, "abs") == 0) return fabs(x);
        if (strcmp(name, "sin") == 0) return sin(x);
        if (strcmp(name, "cos") == 0) return cos(x);
        if (strcmp(name, "tan") == 0) return tan(x);
        if (strcmp(name, "asin") == 0) return asin(x);
        if (strcmp(name, "acos") == 0) return acos(x);
        if (strcmp(name, "atan") == 0) return atan(x);
        if (strcmp(name, "sinh") == 0) return sinh(x);
        if (strcmp(name, "cosh") == 0) return cosh(x);
        if (strcmp(name, "tanh") == 0) return tanh(x);
        if (strcmp(name, "log") == 0 || strcmp(name, "ln") == 0) return log(x);
        if (strcmp(name, "log10") == 0) return log10(x);
        if (strcmp(name, "log2") == 0) return log2(x);
        if (strcmp(name, "exp") == 0) return exp(x);
        if (strcmp(name, "floor") == 0) return floor(x);
        if (strcmp(name, "ceil") == 0) return ceil(x);
        if (strcmp(name, "round") == 0) return round(x);
        if (strcmp(name, "sign") == 0) return x > 0 ? 1.0 : (x < 0 ? -1.0 : 0.0);
        if (strcmp(name, "deg") == 0) return x * 180.0 / 3.14159265358979323846;
        if (strcmp(name, "rad") == 0) return x * 3.14159265358979323846 / 180.0;
    } else if (argc == 2) {
        double a = args[0];
        double b = args[1];
        if (strcmp(name, "min") == 0) return a < b ? a : b;
        if (strcmp(name, "max") == 0) return a > b ? a : b;
        if (strcmp(name, "pow") == 0) return pow(a, b);
        if (strcmp(name, "mod") == 0) return fmod(a, b);
        if (strcmp(name, "atan2") == 0) return atan2(a, b);
        if (strcmp(name, "hypot") == 0) return hypot(a, b);
        if (strcmp(name, "log") == 0) return log(b) / log(a);
    }
    *error = 1;
    return 0.0;
}

static double AIMathParsePrimary(AIMathParser *ps)
{
    AIMathSkip(ps);
    if (ps->error) {
        return 0.0;
    }
    char c = *ps->p;
    if (c == '(') {
        ps->p++;
        double value = AIMathParseExpr(ps);
        AIMathSkip(ps);
        if (*ps->p != ')') {
            ps->error = 1;
            return 0.0;
        }
        ps->p++;
        return value;
    }
    if (isalpha((unsigned char)c)) {
        const char *start = ps->p;
        while (isalpha((unsigned char)*ps->p)) {
            ps->p++;
        }
        char name[32];
        size_t n = (size_t)(ps->p - start);
        if (n >= sizeof(name)) {
            n = sizeof(name) - 1;
        }
        memcpy(name, start, n);
        name[n] = 0;
        AIMathSkip(ps);
        if (*ps->p == '(') {
            ps->p++;
            double args[4];
            int argc = 0;
            AIMathSkip(ps);
            if (*ps->p == ')') {
                ps->p++;
            } else {
                while (1) {
                    double arg = AIMathParseExpr(ps);
                    if (ps->error) {
                        return 0.0;
                    }
                    if (argc < 4) {
                        args[argc] = arg;
                    }
                    argc++;
                    AIMathSkip(ps);
                    if (*ps->p == ',') {
                        ps->p++;
                        continue;
                    }
                    if (*ps->p == ')') {
                        ps->p++;
                        break;
                    }
                    ps->error = 1;
                    return 0.0;
                }
            }
            if (argc > 4) {
                ps->error = 1;
                return 0.0;
            }
            return AIMathApplyFunction(name, args, argc, &ps->error);
        }
        if (strcmp(name, "pi") == 0 || strcmp(name, "PI") == 0) return 3.14159265358979323846;
        if (strcmp(name, "e") == 0) return 2.71828182845904523536;
        ps->error = 1;
        return 0.0;
    }
    char *end = NULL;
    double value = strtod(ps->p, &end);
    if (end == ps->p) {
        ps->error = 1;
        return 0.0;
    }
    ps->p = end;
    return value;
}

static double AIMathParsePower(AIMathParser *ps);

static double AIMathParseUnary(AIMathParser *ps)
{
    AIMathSkip(ps);
    if (*ps->p == '+') {
        ps->p++;
        return AIMathParseUnary(ps);
    }
    if (*ps->p == '-') {
        ps->p++;
        return -AIMathParseUnary(ps);
    }
    return AIMathParsePower(ps);
}

static double AIMathParsePower(AIMathParser *ps)
{
    double base = AIMathParsePrimary(ps);
    if (ps->error) {
        return 0.0;
    }
    AIMathSkip(ps);
    if (*ps->p == '^') {
        ps->p++;
        double exponent = AIMathParseUnary(ps);
        return pow(base, exponent);
    }
    return base;
}

static double AIMathParseTerm(AIMathParser *ps)
{
    double value = AIMathParseUnary(ps);
    while (!ps->error) {
        AIMathSkip(ps);
        char op = *ps->p;
        if (op != '*' && op != '/' && op != '%') {
            break;
        }
        ps->p++;
        double rhs = AIMathParseUnary(ps);
        if (ps->error) {
            return 0.0;
        }
        if (op == '*') {
            value = value * rhs;
        } else if (op == '/') {
            value = value / rhs;
        } else {
            value = fmod(value, rhs);
        }
    }
    return value;
}

static double AIMathParseExpr(AIMathParser *ps)
{
    double value = AIMathParseTerm(ps);
    while (!ps->error) {
        AIMathSkip(ps);
        char op = *ps->p;
        if (op != '+' && op != '-') {
            break;
        }
        ps->p++;
        double rhs = AIMathParseTerm(ps);
        if (ps->error) {
            return 0.0;
        }
        if (op == '+') {
            value = value + rhs;
        } else {
            value = value - rhs;
        }
    }
    return value;
}

static NSString *AICalculateExpression(NSString *expression, BOOL *isError)
{
    if (isError) {
        *isError = NO;
    }
    NSString *expr = AITrimmedString(expression);
    expr = [expr stringByReplacingOccurrencesOfString:@"×" withString:@"*"];
    expr = [expr stringByReplacingOccurrencesOfString:@"÷" withString:@"/"];
    expr = [expr stringByReplacingOccurrencesOfString:@"（" withString:@"("];
    expr = [expr stringByReplacingOccurrencesOfString:@"）" withString:@")"];
    expr = [expr stringByReplacingOccurrencesOfString:@"，" withString:@","];
    expr = [expr stringByReplacingOccurrencesOfString:@"－" withString:@"-"];
    if ([expr length] == 0) {
        if (isError) *isError = YES;
        return @"计算失败：表达式为空。";
    }
    AIMathParser parser;
    parser.p = [expr UTF8String];
    parser.error = 0;
    double value = AIMathParseExpr(&parser);
    AIMathSkip(&parser);
    if (parser.error || *parser.p != 0 || isnan(value) || isinf(value)) {
        if (isError) *isError = YES;
        return @"计算失败：表达式无效或结果超出范围（请检查括号、函数名以及除数是否为 0）。";
    }
    if (fabs(value - round(value)) < 1e-10 && fabs(value) < 1e15) {
        return [NSString stringWithFormat:@"%.0f", value];
    }
    return [NSString stringWithFormat:@"%.12g", value];
}

#pragma mark - Notes storage (local memory across conversations)

static NSString *AINotesFilePath(void)
{
    NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *dir = [dirs count] ? [dirs objectAtIndex:0] : NSTemporaryDirectory();
    return [dir stringByAppendingPathComponent:@"AINotes.json"];
}

static NSMutableDictionary *AILoadNotes(void)
{
    NSMutableDictionary *notes = [NSMutableDictionary dictionary];
    NSData *data = [NSData dataWithContentsOfFile:AINotesFilePath()];
    if (data) {
        id json = AIJSONObjectFromData(data, NULL);
        if ([json isKindOfClass:[NSDictionary class]]) {
            [notes addEntriesFromDictionary:(NSDictionary *)json];
        }
    }
    return notes;
}

static BOOL AISaveNotes(NSDictionary *notes)
{
    NSString *json = AIJSONStringFromObject(notes);
    if ([json length] == 0) {
        return NO;
    }
    return [[json dataUsingEncoding:NSUTF8StringEncoding] writeToFile:AINotesFilePath() atomically:YES];
}

#pragma mark - AITool

static NSDictionary *AIParamSchema(NSString *type, NSString *description)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
            type ?: @"string", @"type",
            description ?: @"", @"description",
            nil];
}

static NSDictionary *AIObjectSchema(NSDictionary *properties, NSArray *required)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
            @"object", @"type",
            properties ?: [NSDictionary dictionary], @"properties",
            required ?: [NSArray array], @"required",
            nil];
}

static NSDictionary *AIToolDef(NSString *name, NSString *description, NSDictionary *parameters)
{
    return [NSDictionary dictionaryWithObjectsAndKeys:
            name, @"name",
            description, @"description",
            parameters, @"parameters",
            nil];
}

#pragma mark - AITool

@implementation AITool

+ (NSArray *)toolDefinitions
{
    static NSArray *definitions = nil;
    if (definitions) {
        return definitions;
    }
    NSMutableArray *list = [NSMutableArray array];

    [list addObject:AIToolDef(@"get_current_time",
                              @"获取设备当前的本地日期、时间、星期和时区（例如用户问现在几点、今天星期几）。",
                              AIObjectSchema([NSDictionary dictionary],
                                             [NSArray array]))];

    [list addObject:AIToolDef(@"calculate",
                              @"计算数学表达式，支持 + - * / % ^、括号，以及 sqrt、abs、sin、cos、tan、log、ln、log10、exp、floor、ceil、round、min、max、pow 等函数和常数 pi、e。需要精确算术时使用，不要心算。",
                              AIObjectSchema([NSDictionary dictionaryWithObject:AIParamSchema(@"string", @"数学表达式，例如 (1+2)*3/4 或 sqrt(16)+2^3") forKey:@"expression"],
                                             [NSArray arrayWithObject:@"expression"]))];

    [list addObject:AIToolDef(@"web_search",
                              @"使用必应搜索互联网，返回若干条结果的标题、链接和摘要。适用于查询实时信息、新闻、天气、百科、价格等。",
                              AIObjectSchema([NSDictionary dictionaryWithObjectsAndKeys:
                                              AIParamSchema(@"string", @"搜索关键词"), @"query",
                                              AIParamSchema(@"integer", @"返回结果数量，1 到 10，默认 6"), @"count",
                                              nil],
                                             [NSArray arrayWithObject:@"query"]))];

    [list addObject:AIToolDef(@"web_fetch",
                              @"抓取指定网页链接并提取正文文本（自动去除 HTML 标签、脚本和样式）。当 web_search 给出了相关链接、或用户提供了网址时使用。",
                              AIObjectSchema([NSDictionary dictionaryWithObjectsAndKeys:
                                              AIParamSchema(@"string", @"要抓取的 http 或 https 链接"), @"url",
                                              AIParamSchema(@"integer", @"最多返回的字符数，200 到 8000，默认 4000"), @"max_chars",
                                              nil],
                                             [NSArray arrayWithObject:@"url"]))];

    [list addObject:AIToolDef(@"save_note",
                              @"把一条信息保存到本机备忘录，可跨对话长期保留（例如用户偏好、待办、账号备忘、需要记住的资料）。同标题会覆盖。",
                              AIObjectSchema([NSDictionary dictionaryWithObjectsAndKeys:
                                              AIParamSchema(@"string", @"备忘标题（简短）"), @"title",
                                              AIParamSchema(@"string", @"备忘内容"), @"content",
                                              nil],
                                             [NSArray arrayWithObjects:@"title", @"content", nil]))];

    [list addObject:AIToolDef(@"read_note",
                              @"读取本机备忘录中指定标题的内容。",
                              AIObjectSchema([NSDictionary dictionaryWithObject:AIParamSchema(@"string", @"备忘标题") forKey:@"title"],
                                             [NSArray arrayWithObject:@"title"]))];

    [list addObject:AIToolDef(@"list_notes",
                              @"列出本机备忘录中所有已保存的标题和字数。",
                              AIObjectSchema([NSDictionary dictionary],
                                             [NSArray array]))];

    [list addObject:AIToolDef(@"delete_note",
                              @"删除本机备忘录中指定标题的备忘。",
                              AIObjectSchema([NSDictionary dictionaryWithObject:AIParamSchema(@"string", @"要删除的备忘标题") forKey:@"title"],
                                             [NSArray arrayWithObject:@"title"]))];

    definitions = [[NSArray alloc] initWithArray:list];
    return definitions;
}

+ (BOOL)isKnownToolName:(NSString *)name
{
    for (NSDictionary *def in [self toolDefinitions]) {
        if ([[def objectForKey:@"name"] isEqualToString:name]) {
            return YES;
        }
    }
    return NO;
}

#pragma mark - Search

+ (void)runSearchURL:(NSString *)urlString
              second:(BOOL)secondAttempt
          completion:(void (^)(NSString *result, BOOL isError))completion
{
    [AIHTTPFetcher fetchURLString:urlString maxBytes:900000 timeout:18.0 completion:^(NSData *data, NSInteger statusCode, NSString *errorMessage) {
        NSArray *items = nil;
        if (!errorMessage && statusCode < 400) {
            AIRSSParser *parser = [[[AIRSSParser alloc] init] autorelease];
            items = [parser parseData:data];
        }
        if ([items count] == 0) {
            if (!secondAttempt) {
                NSString *query = nil;
                NSRange qRange = [urlString rangeOfString:@"&q="];
                if (qRange.location != NSNotFound) {
                    query = [urlString substringFromIndex:qRange.location + 3];
                }
                NSString *fallback = [NSString stringWithFormat:@"https://www.bing.com/search?format=rss&count=8&q=%@", query ?: @""];
                [self runSearchURL:fallback second:YES completion:completion];
                return;
            }
            NSString *reason = errorMessage ?: [NSString stringWithFormat:@"HTTP %ld", (long)statusCode];
            if (completion) {
                completion([NSString stringWithFormat:@"搜索没有返回结果（%@）。可以稍后重试，或改用已知链接调用 web_fetch。", reason], YES);
            }
            return;
        }
        NSMutableString *out = [NSMutableString string];
        NSUInteger index = 1;
        for (NSDictionary *item in items) {
            if (index > 10) {
                break;
            }
            NSString *title = AIStripTagsToText([item objectForKey:@"title"] ?: @"");
            NSString *link = [item objectForKey:@"link"] ?: @"";
            NSString *desc = AIStripTagsToText([item objectForKey:@"description"] ?: @"");
            BOOL truncated = NO;
            desc = AITruncateString(desc, 220, &truncated);
            [out appendFormat:@"%lu. %@\n%@\n%@%@\n\n",
             (unsigned long)index,
             [title length] ? title : @"（无标题）",
             link,
             [desc length] ? desc : @"",
             truncated ? @"…" : @""];
            index++;
        }
        if (completion) {
            completion(AITrimmedString(out), NO);
        }
    }];
}

+ (void)executeSearch:(NSDictionary *)args completion:(void (^)(NSString *, BOOL))completion
{
    NSString *query = AITrimmedString(AIStringArg(args, @"query"));
    if ([query length] == 0) {
        completion(@"错误：缺少参数 query。", YES);
        return;
    }
    NSInteger count = AIIntegerArg(args, @"count", 6);
    if (count < 1) count = 1;
    if (count > 10) count = 10;
    NSString *urlString = [NSString stringWithFormat:@"https://cn.bing.com/search?format=rss&count=%ld&q=%@",
                           (long)count, AIURLEncode(query)];
    [self runSearchURL:urlString second:NO completion:completion];
}

#pragma mark - Fetch

+ (void)executeFetch:(NSDictionary *)args completion:(void (^)(NSString *, BOOL))completion
{
    NSString *urlString = AITrimmedString(AIStringArg(args, @"url"));
    if ([urlString length] == 0) {
        completion(@"错误：缺少参数 url。", YES);
        return;
    }
    if (!([urlString hasPrefix:@"http://"] || [urlString hasPrefix:@"https://"])) {
        completion(@"错误：仅支持 http:// 或 https:// 链接。", YES);
        return;
    }
    NSInteger maxChars = AIIntegerArg(args, @"max_chars", 4000);
    if (maxChars < 200) maxChars = 200;
    if (maxChars > 8000) maxChars = 8000;

    [AIHTTPFetcher fetchURLString:urlString maxBytes:1200000 timeout:22.0 completion:^(NSData *data, NSInteger statusCode, NSString *errorMessage) {
        if (errorMessage) {
            completion([NSString stringWithFormat:@"抓取失败：%@", errorMessage], YES);
            return;
        }
        if (statusCode >= 400) {
            completion([NSString stringWithFormat:@"抓取失败：HTTP %ld。", (long)statusCode], YES);
            return;
        }
        NSString *raw = AIDecodeTextData(data);
        NSString *lower = [raw lowercaseString];
        BOOL looksHTML = ([lower rangeOfString:@"<html"].location != NSNotFound ||
                          [lower rangeOfString:@"<!doctype"].location != NSNotFound ||
                          [lower rangeOfString:@"<body"].location != NSNotFound ||
                          [lower rangeOfString:@"<head"].location != NSNotFound);
        NSString *result = nil;
        if (looksHTML) {
            NSString *title = AIExtractHTMLTitle(raw);
            NSString *text = AIStripTagsToText(raw);
            NSMutableString *combined = [NSMutableString string];
            if ([title length]) {
                [combined appendFormat:@"标题：%@\n\n", title];
            }
            [combined appendString:text];
            result = AITrimmedString(combined);
        } else {
            result = AITrimmedString(raw);
        }
        if ([result length] == 0) {
            completion(@"抓取成功，但页面没有可读的文本内容。", NO);
            return;
        }
        BOOL truncated = NO;
        NSString *shortText = AITruncateString(result, maxChars, &truncated);
        if (truncated) {
            completion([NSString stringWithFormat:@"%@\n\n（内容过长，已截断；原文约 %lu 字符）", shortText, (unsigned long)[result length]], NO);
        } else {
            completion(shortText, NO);
        }
    }];
}

#pragma mark - Time

+ (NSString *)currentTimeText
{
    NSDate *now = [NSDate date];
    NSTimeZone *tz = [NSTimeZone systemTimeZone];
    NSInteger offset = [tz secondsFromGMTForDate:now];

    NSDateFormatter *fmt = [[[NSDateFormatter alloc] init] autorelease];
    [fmt setLocale:[[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"] autorelease]];
    [fmt setTimeZone:tz];
    [fmt setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    NSString *local = [fmt stringFromDate:now];

    NSDateFormatter *weekFmt = [[[NSDateFormatter alloc] init] autorelease];
    [weekFmt setLocale:[[[NSLocale alloc] initWithLocaleIdentifier:@"zh_CN"] autorelease]];
    [weekFmt setTimeZone:tz];
    [weekFmt setDateFormat:@"EEEE"];
    NSString *weekday = [weekFmt stringFromDate:now];

    [fmt setDateFormat:@"yyyy-MM-dd'T'HH:mm:ss"];
    NSString *isoBase = [fmt stringFromDate:now];
    NSInteger absOffset = offset < 0 ? -offset : offset;
    NSString *sign = offset < 0 ? @"-" : @"+";
    NSString *iso = [NSString stringWithFormat:@"%@%@%02ld:%02ld", isoBase, sign, (long)(absOffset / 3600), (long)((absOffset % 3600) / 60)];

    NSDateFormatter *utcFmt = [[[NSDateFormatter alloc] init] autorelease];
    [utcFmt setLocale:[[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"] autorelease]];
    [utcFmt setTimeZone:[NSTimeZone timeZoneWithAbbreviation:@"UTC"]];
    [utcFmt setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
    NSString *utc = [utcFmt stringFromDate:now];

    return [NSString stringWithFormat:
            @"本地时间：%@ %@（时区 %@，UTC%@%02ld:%02ld）\nISO 8601：%@\nUTC 时间：%@\nUnix 时间戳：%.0f",
            local, weekday, [tz name] ?: @"local", sign, (long)(absOffset / 3600), (long)((absOffset % 3600) / 60),
            iso, utc, [now timeIntervalSince1970]];
}

#pragma mark - Notes

+ (void)executeNotesTool:(NSString *)name args:(NSDictionary *)args completion:(void (^)(NSString *, BOOL))completion
{
    NSMutableDictionary *notes = AILoadNotes();
    if ([name isEqualToString:@"list_notes"]) {
        if ([notes count] == 0) {
            completion(@"暂无备忘。", NO);
            return;
        }
        NSArray *keys = [[notes allKeys] sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
        NSMutableString *out = [NSMutableString stringWithFormat:@"共 %lu 条备忘：\n", (unsigned long)[keys count]];
        for (NSString *key in keys) {
            id value = [notes objectForKey:key];
            NSString *safeContent = [value isKindOfClass:[NSString class]] ? (NSString *)value : @"";
            [out appendFormat:@"- %@（%lu 字）\n", key, (unsigned long)[safeContent length]];
        }
        completion(AITrimmedString(out), NO);
        return;
    }

    NSString *title = AITrimmedString(AIStringArg(args, @"title"));
    if ([title length] == 0) {
        completion(@"错误：缺少参数 title。", YES);
        return;
    }
    BOOL truncated = NO;
    NSString *safeTitle = AITruncateString(title, 60, &truncated);
    NSString *existing = [notes objectForKey:safeTitle];
    if ([name isEqualToString:@"save_note"]) {
        NSString *content = AIStringArg(args, @"content");
        if ([content length] == 0) {
            completion(@"错误：缺少参数 content。", YES);
            return;
        }
        if ([notes count] >= 50 && !existing) {
            completion(@"错误：备忘数量已达上限（50 条），请先删除不需要的备忘。", YES);
            return;
        }
        BOOL contentTruncated = NO;
        NSString *safeContent = AITruncateString(content, 4000, &contentTruncated);
        if (existing && ![[notes objectForKey:safeTitle] isKindOfClass:[NSString class]]) {
            existing = nil;
        }
        [notes setObject:safeContent forKey:safeTitle];
        if (!AISaveNotes(notes)) {
            completion(@"错误：保存备忘失败（无法写入文件）。", YES);
            return;
        }
        completion([NSString stringWithFormat:@"已保存备忘「%@」（%lu 字）%@。", safeTitle, (unsigned long)[safeContent length], contentTruncated ? @"，内容过长已截断" : @""], NO);
        return;
    }
    if ([name isEqualToString:@"read_note"]) {
        NSString *content = [notes objectForKey:safeTitle];
        if (![content isKindOfClass:[NSString class]]) {
            completion([NSString stringWithFormat:@"未找到标题为「%@」的备忘。可用 list_notes 查看全部标题。", safeTitle], YES);
            return;
        }
        completion(content, NO);
        return;
    }
    if ([name isEqualToString:@"delete_note"]) {
        if (![notes objectForKey:safeTitle]) {
            completion([NSString stringWithFormat:@"未找到标题为「%@」的备忘。", safeTitle], YES);
            return;
        }
        [notes removeObjectForKey:safeTitle];
        if (!AISaveNotes(notes)) {
            completion(@"错误：删除备忘失败（无法写入文件）。", YES);
            return;
        }
        completion([NSString stringWithFormat:@"已删除备忘「%@」。", safeTitle], NO);
        return;
    }
    completion([NSString stringWithFormat:@"错误：未知工具 %@。", name], YES);
}

#pragma mark - Dispatch

+ (void)executeToolNamed:(NSString *)name
               arguments:(NSString *)argumentsJSON
              completion:(void (^)(NSString *result, BOOL isError))completion
{
    void (^stackDone)(NSString *, BOOL) = ^(NSString *result, BOOL isError) {
        if (completion) {
            completion(result ?: @"", isError);
        }
    };
    void (^done)(NSString *, BOOL) = [[stackDone copy] autorelease];
    if ([name length] == 0) {
        done(@"错误：缺少工具名称。", YES);
        return;
    }
    if (![self isKnownToolName:name]) {
        done([NSString stringWithFormat:@"错误：未知工具「%@」。可用工具：get_current_time、calculate、web_search、web_fetch、save_note、read_note、list_notes、delete_note。", name], YES);
        return;
    }

    NSString *trimmed = AITrimmedString(argumentsJSON);
    NSDictionary *args = nil;
    if ([trimmed length] == 0) {
        args = [NSDictionary dictionary];
    } else {
        id json = AIJSONObjectFromData([trimmed dataUsingEncoding:NSUTF8StringEncoding], NULL);
        if ([json isKindOfClass:[NSDictionary class]]) {
            args = (NSDictionary *)json;
        } else {
            done([NSString stringWithFormat:@"错误：工具参数不是合法的 JSON 对象：%@", AITruncateString(trimmed, 300, NULL)], YES);
            return;
        }
    }

    if ([name isEqualToString:@"get_current_time"]) {
        done([self currentTimeText], NO);
    } else if ([name isEqualToString:@"calculate"]) {
        NSString *expression = AIStringArg(args, @"expression");
        if ([AITrimmedString(expression) length] == 0) {
            done(@"错误：缺少参数 expression。", YES);
            return;
        }
        BOOL isError = NO;
        NSString *result = AICalculateExpression(expression, &isError);
        done(result, isError);
    } else if ([name isEqualToString:@"web_search"]) {
        [self executeSearch:args completion:done];
    } else if ([name isEqualToString:@"web_fetch"]) {
        [self executeFetch:args completion:done];
    } else {
        [self executeNotesTool:name args:args completion:done];
    }
}

@end
