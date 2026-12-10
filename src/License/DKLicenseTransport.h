#ifndef DKLicenseTransport_h
#define DKLicenseTransport_h
#import <Foundation/Foundation.h>

// Dedicated HTTPS transport for IP access, with system trust and exact-host validation.
void DKLicensePostJSON(NSURL *url, NSDictionary *input, NSString *token,
                      void (^completion)(NSData *data, NSInteger status, NSError *error));
NSData *DKLicenseDecodeHTTPResponse(NSData *response, NSInteger *status, NSError **error);
#endif
