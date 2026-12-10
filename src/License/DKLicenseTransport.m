#import "DKLicenseTransport.h"
#import <Network/Network.h>
#import <Security/Security.h>
#import <CFNetwork/CFNetwork.h>

static NSError *DKTransportError(NSString *message) {
    return [NSError errorWithDomain:@"DKLicenseTransport" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

NSData *DKLicenseDecodeHTTPResponse(NSData *response, NSInteger *status, NSError **error) {
    CFHTTPMessageRef message = CFHTTPMessageCreateEmpty(kCFAllocatorDefault, false);
    BOOL valid = response.length <= 49152 && CFHTTPMessageAppendBytes(message, response.bytes, response.length)
        && CFHTTPMessageIsHeaderComplete(message);
    NSData *body = valid ? CFBridgingRelease(CFHTTPMessageCopyBody(message)) : nil;
    NSDictionary *headers = valid ? CFBridgingRelease(CFHTTPMessageCopyAllHeaderFields(message)) : nil;
    NSString *length;
    for (NSString *name in headers) {
        if ([name caseInsensitiveCompare:@"Transfer-Encoding"] == NSOrderedSame) valid = NO;
        if ([name caseInsensitiveCompare:@"Content-Length"] == NSOrderedSame) length = headers[name];
    }
    if (length && (![length length] || [length rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound
                   || length.longLongValue != (long long)body.length)) valid = NO;
    NSInteger code = CFHTTPMessageGetResponseStatusCode(message);
    CFRelease(message);
    if (!valid || !body || body.length > 32768 || code < 200 || code > 599) {
        if (error) *error = DKTransportError(@"验证服务响应格式有误");
        return nil;
    }
    if (status) *status = code;
    return body;
}

@interface DKLicenseTransport : NSObject
@property(nonatomic, strong) nw_connection_t connection;
@property(nonatomic, strong) dispatch_queue_t queue;
@property(nonatomic, strong) dispatch_source_t timer;
@property(nonatomic, strong) NSMutableData *response;
@property(nonatomic, strong) NSData *request;
@property(nonatomic, copy) void (^completion)(NSData *, NSInteger, NSError *);
@property(nonatomic) BOOL finished;
@end

@implementation DKLicenseTransport
- (void)finish:(NSError *)error {
    if (self.finished) return;
    self.finished = YES;
    NSInteger status = 0;
    NSData *body = !error ? DKLicenseDecodeHTTPResponse(self.response, &status, &error) : nil;
    void (^completion)(NSData *, NSInteger, NSError *) = self.completion;
    self.completion = nil;
    if (self.timer) { dispatch_source_cancel(self.timer); self.timer = nil; }
    if (self.connection) { nw_connection_set_state_changed_handler(self.connection, nil); nw_connection_cancel(self.connection); self.connection = nil; }
    dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(body, status, error); });
}
- (void)receive {
    if (self.finished) return;
    nw_connection_receive(self.connection, 1, 4096, ^(dispatch_data_t content, nw_content_context_t context, bool complete, nw_error_t error) {
        if (self.finished) return;
        if (content) dispatch_data_apply(content, ^bool(dispatch_data_t region, size_t offset, const void *buffer, size_t size) {
            [self.response appendBytes:buffer length:size]; return true;
        });
        if (self.response.length > 49152) { [self finish:DKTransportError(@"验证服务响应过大")]; return; }
        if (error) { [self finish:CFBridgingRelease(nw_error_copy_cf_error(error))]; return; }
        if (complete) { [self finish:nil]; return; }
        [self receive];
    });
}
- (void)start:(NSURL *)url input:(NSDictionary *)input token:(NSString *)token {
    self.queue = dispatch_queue_create("com.douyin-assistant.license.transport", DISPATCH_QUEUE_SERIAL);
    self.response = [NSMutableData data];
    NSString *host = url.host, *port = url.port.stringValue ?: @"443";
    NSData *json = [NSJSONSerialization dataWithJSONObject:input options:0 error:nil];
    if (![url.scheme isEqual:@"https"] || !host.length || url.user || url.password || !json || json.length > 8192
        || [url.absoluteString rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound
        || (token && (token.length != 43 || [token rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"].invertedSet].location != NSNotFound))) {
        [self finish:DKTransportError(@"验证服务配置有误")]; return;
    }
    NSString *authority = [host containsString:@":"] && ![host hasPrefix:@"["] ? [NSString stringWithFormat:@"[%@]", host] : host;
    if (url.port) authority = [authority stringByAppendingFormat:@":%@", port];
    NSString *path = url.path.length ? url.path : @"/";
    if (url.query) path = [path stringByAppendingFormat:@"?%@", url.query];
    // Connection-close HTTP/1.0 avoids chunked framing for these small JSON responses.
    NSMutableString *head = [NSMutableString stringWithFormat:@"POST %@ HTTP/1.0\r\nHost: %@\r\nContent-Type: application/json\r\nAccept: application/json\r\nConnection: close\r\nContent-Length: %lu\r\n", path, authority, (unsigned long)json.length];
    if (token) [head appendFormat:@"Authorization: Bearer %@\r\n", token];
    [head appendString:@"\r\n"];
    NSMutableData *request = [[head dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [request appendData:json]; self.request = request;
    dispatch_queue_t queue = self.queue;
    nw_parameters_t parameters = nw_parameters_create_secure_tcp(^(nw_protocol_options_t options) {
        sec_protocol_options_t tls = nw_tls_copy_sec_protocol_options(options);
        sec_protocol_options_set_min_tls_protocol_version(tls, tls_protocol_version_TLSv12);
        sec_protocol_options_set_verify_block(tls, ^(sec_protocol_metadata_t metadata, sec_trust_t trust, sec_protocol_verify_complete_t complete) {
            SecTrustRef systemTrust = sec_trust_copy_ref(trust);
            SecPolicyRef policy = SecPolicyCreateSSL(true, (__bridge CFStringRef)host);
            BOOL trusted = systemTrust && policy && SecTrustSetPolicies(systemTrust, policy) == errSecSuccess
                && SecTrustEvaluateWithError(systemTrust, NULL);
            if (policy) CFRelease(policy);
            if (systemTrust) CFRelease(systemTrust);
            complete(trusted);
        }, queue);
    }, NW_PARAMETERS_DEFAULT_CONFIGURATION);
    nw_endpoint_t endpoint = nw_endpoint_create_host(host.UTF8String, port.UTF8String);
    self.connection = nw_connection_create(endpoint, parameters);
    nw_connection_set_queue(self.connection, self.queue);
    self.timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, self.queue);
    dispatch_source_set_timer(self.timer, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), DISPATCH_TIME_FOREVER, NSEC_PER_SEC);
    dispatch_source_set_event_handler(self.timer, ^{ [self finish:DKTransportError(@"连接验证服务超时，请检查网络")]; });
    dispatch_resume(self.timer);
    nw_connection_set_state_changed_handler(self.connection, ^(nw_connection_state_t state, nw_error_t error) {
        if (self.finished) return;
        if (state == nw_connection_state_failed || state == nw_connection_state_cancelled) {
            [self finish:error ? CFBridgingRelease(nw_error_copy_cf_error(error)) : DKTransportError(@"验证连接已关闭")];
        } else if (state == nw_connection_state_ready) {
            NSData *data = self.request;
            dispatch_data_t bytes = dispatch_data_create(data.bytes, data.length, self.queue, ^{ (void)data; });
            nw_connection_send(self.connection, bytes, NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, true, ^(nw_error_t sendError) {
                if (sendError) [self finish:CFBridgingRelease(nw_error_copy_cf_error(sendError))];
                else [self receive];
            });
        }
    });
    nw_connection_start(self.connection);
}
@end

void DKLicensePostJSON(NSURL *url, NSDictionary *input, NSString *token, void (^completion)(NSData *, NSInteger, NSError *)) {
    DKLicenseTransport *transport = [DKLicenseTransport new];
    transport.completion = completion;
    [transport start:url input:input token:token];
}
