//
//  HShttp.m
//  Hammerspoon
//
//  Created by Alex Chen on 08/21/2022.

#import "HSTestCase.h"

// Exercise NSURLConnection's redirect delegate without external DNS, ATS
// exceptions, or dependence on a third-party site's redirect policy.
@interface HSRedirectFixture : NSURLProtocol
@end

@implementation HSRedirectFixture
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    return [request.URL.host isEqualToString:@"redirect.les.invalid"];
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    NSURL *url = self.request.URL;
    if ([url.path isEqualToString:@"/start"]) {
        NSURL *target = [NSURL URLWithString:@"https://redirect.les.invalid/end"];
        NSHTTPURLResponse *redirect = [[NSHTTPURLResponse alloc] initWithURL:url
            statusCode:301 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Location": target.absoluteString}];
        [self.client URLProtocol:self wasRedirectedToRequest:[NSURLRequest requestWithURL:target]
                redirectResponse:redirect];
        return;
    }
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url
        statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type": @"text/plain"}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [self.client URLProtocol:self didLoadData:[@"redirected" dataUsingEncoding:NSUTF8StringEncoding]];
    [self.client URLProtocolDidFinishLoading:self];
}

- (void)stopLoading {}
@end

@interface HThttp : HSTestCase

@end

@implementation HThttp

- (void)setUp {
    [super setUpWithRequire:@"test_http"];
    XCTAssertTrue([NSURLProtocol registerClass:HSRedirectFixture.class]);
}

- (void)tearDown {
    [NSURLProtocol unregisterClass:HSRedirectFixture.class];
    [super tearDown];
}

// Http tests

- (void)testHttpDoAsyncRequestWithCachePolicyParam {
    RUN_TWO_PART_LUA_TEST_WITH_TIMEOUT(5)
}

- (void)testHttpDoAsyncRequestWithoutEnableRedirectAndCachePolicyParam {
    RUN_TWO_PART_LUA_TEST_WITH_TIMEOUT(5)
}

// There's no Lua counterpart for this yet
//- (void)testHttpDoAsyncRequestWithRedirectParamButNoCachePolicyParam {
//    RUN_LUA_TEST()
//}

// There's no Lua counterpart for this yet
//- (void)testHttpDoAsyncRequestWithNoEnableRedirectParam {
//    RUN_TWO_PART_LUA_TEST_WITH_TIMEOUT(5)
//}

- (void)testHttpDoAsyncRequestWithRedirection {
    RUN_TWO_PART_LUA_TEST_WITH_TIMEOUT(5)
}

- (void)testHttpDoAsyncRequestWithoutRedirection {
    RUN_TWO_PART_LUA_TEST_WITH_TIMEOUT(5)
}

@end
