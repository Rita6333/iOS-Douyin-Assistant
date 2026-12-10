#import <Foundation/Foundation.h>
#import "DKLicenseTransport.h"
#include <assert.h>

static NSData *Bytes(NSString *value) { return [value dataUsingEncoding:NSUTF8StringEncoding]; }
int main(int argc, const char **argv) {
    @autoreleasepool {
        NSInteger status = 0;
        NSData *body = DKLicenseDecodeHTTPResponse(Bytes(@"HTTP/1.0 200 OK\r\nContent-Length: 2\r\n\r\n{}"), &status, nil);
        assert(status == 200 && [body isEqual:Bytes(@"{}")]);
        assert(DKLicenseDecodeHTTPResponse(Bytes(@"HTTP/1.1 403 Forbidden\r\nConnection: close\r\n\r\n{}"), &status, nil));
        assert(status == 403);
        for (NSString *invalid in @[@"invalid", @"HTTP/1.0 200 OK\r\n", @"HTTP/1.0 200 OK\r\nContent-Length: 3\r\n\r\n{}",
                                    @"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n"])
            assert(!DKLicenseDecodeHTTPResponse(Bytes(invalid), &status, nil));
        assert(!DKLicenseDecodeHTTPResponse([NSMutableData dataWithLength:49153], &status, nil));
        __block BOOL done = NO;
        DKLicensePostJSON([NSURL URLWithString:@"http://127.0.0.1/"], @{}, nil, ^(NSData *data, NSInteger code, NSError *error) {
            assert(!data && error); done = YES;
        });
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
        while (!done && deadline.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        assert(done);
        // Optional deployed-IP check; ordinary CI tests remain independent of network availability.
        if (argc == 2) {
            done = NO;
            DKLicensePostJSON([NSURL URLWithString:@(argv[1])], @{@"device": @"invalid"}, nil, ^(NSData *data, NSInteger code, NSError *error) {
                assert(!error && data.length && code == 400); done = YES;
            });
            deadline = [NSDate dateWithTimeIntervalSinceNow:25];
            while (!done && deadline.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
            assert(done);
        }
        puts("License transport: framing, response bounds and HTTPS requirement passed");
    }
    return 0;
}
