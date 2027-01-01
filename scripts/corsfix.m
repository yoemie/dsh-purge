#import <Foundation/Foundation.h>

static NSString *const kLGCORSHandled = @"LGCORSHandled";

@interface LGCORSProtocol : NSURLProtocol <NSURLConnectionDelegate, NSURLConnectionDataDelegate>
@property (nonatomic, strong) NSURLConnection *connection;
@end

@implementation LGCORSProtocol

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    NSString *scheme = request.URL.scheme.lowercaseString;
    if (!scheme) return NO;
    if (![scheme isEqualToString:@"http"] && ![scheme isEqualToString:@"https"]) return NO;
    if ([NSURLProtocol propertyForKey:kLGCORSHandled inRequest:request] != nil) return NO;
    return YES;
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

+ (BOOL)requestIsCacheEquivalent:(NSURLRequest *)a toRequest:(NSURLRequest *)b {
    return NO;
}

- (void)startLoading {
    NSURLRequest *request = self.request;

    /* Answer CORS preflight locally: old Safari 9 WebKit is picky about wildcard
       Access-Control-Allow-Headers, and upstream New API may not answer OPTIONS well. */
    if ([request.HTTPMethod.uppercaseString isEqualToString:@"OPTIONS"]) {
        NSMutableDictionary *headers = [NSMutableDictionary dictionary];
        headers[@"Access-Control-Allow-Origin"] = @"*";
        headers[@"Access-Control-Allow-Methods"] = @"POST, GET, OPTIONS";
        NSString *requested = [request valueForHTTPHeaderField:@"Access-Control-Request-Headers"];
        headers[@"Access-Control-Allow-Headers"] = requested.length ? requested
            : @"Authorization, Content-Type, Accept, New-Api-User";
        headers[@"Access-Control-Max-Age"] = @"86400";
        headers[@"Content-Length"] = @"0";
        NSHTTPURLResponse *resp = [[NSHTTPURLResponse alloc] initWithURL:request.URL
                                                              statusCode:204
                                                             HTTPVersion:@"HTTP/1.1"
                                                            headerFields:headers];
        [self.client URLProtocol:self didReceiveResponse:resp cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        [self.client URLProtocolDidFinishLoading:self];
        return;
    }

    NSMutableURLRequest *mutable = [request mutableCopy];
    [NSURLProtocol setProperty:@YES forKey:kLGCORSHandled inRequest:mutable];
    self.connection = [[NSURLConnection alloc] initWithRequest:mutable delegate:self startImmediately:NO];
    /* UIWebView may invoke NSURLProtocol on its WebThread; use that thread's run loop. */
    [self.connection scheduleInRunLoop:[NSRunLoop currentRunLoop] forMode:NSRunLoopCommonModes];
    [self.connection start];
}

- (void)stopLoading {
    [self.connection cancel];
    self.connection = nil;
}

- (NSURLRequest *)connection:(NSURLConnection *)connection
             willSendRequest:(NSURLRequest *)request
            redirectResponse:(NSURLResponse *)redirectResponse {
    NSMutableURLRequest *mutable = [request mutableCopy];
    [NSURLProtocol setProperty:@YES forKey:kLGCORSHandled inRequest:mutable];
    return mutable;
}

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
    if (![response isKindOfClass:[NSHTTPURLResponse class]]) {
        [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
        return;
    }
    NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    for (NSString *key in http.allHeaderFields) {
        NSString *lower = key.lowercaseString;
        if ([lower hasPrefix:@"access-control-"]) continue;
        if ([lower isEqualToString:@"content-encoding"] ||
            [lower isEqualToString:@"content-length"] ||
            [lower isEqualToString:@"transfer-encoding"] ||
            [lower isEqualToString:@"connection"]) continue;
        headers[key] = http.allHeaderFields[key];
    }
    /* Make the response acceptable to WebKit's CORS check regardless of what
       the upstream (New API / Cloudflare) returned. */
    headers[@"Access-Control-Allow-Origin"] = @"*";
    headers[@"Access-Control-Allow-Methods"] = @"POST, GET, OPTIONS";
    headers[@"Access-Control-Allow-Headers"] = @"Authorization, Content-Type, Accept, New-Api-User";
    headers[@"Access-Control-Expose-Headers"] = @"Content-Type";
    NSHTTPURLResponse *fixed = [[NSHTTPURLResponse alloc] initWithURL:http.URL
                                                            statusCode:http.statusCode
                                                           HTTPVersion:@"HTTP/1.1"
                                                          headerFields:headers];
    [self.client URLProtocol:self didReceiveResponse:fixed cacheStoragePolicy:NSURLCacheStorageNotAllowed];
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {
    [self.client URLProtocol:self didLoadData:data];
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
    [self.client URLProtocolDidFinishLoading:self];
    self.connection = nil;
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) {
        [self.client URLProtocol:self didFailWithError:error];
    }
    self.connection = nil;
}

@end

void lg_register_cors_protocol(void) {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    [NSURLProtocol registerClass:[LGCORSProtocol class]];
}
