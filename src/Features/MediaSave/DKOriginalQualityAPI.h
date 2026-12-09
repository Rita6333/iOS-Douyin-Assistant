// DKOriginalQualityAPI.h — 异步解析接口与下载资源标准化。
#ifndef DKOriginalQualityAPI_h
#define DKOriginalQualityAPI_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

NSString *DKParseAPIEndpoint(void);
NSArray<NSString *> *DKParseAPIQualities(void);
// quality 为 nil 或 default 时使用接口默认画质，不发送 quality 参数。
NSURL *DKParseAPIRequestURL(NSString *shareURL, NSString *quality);
// completion 始终在主队列调用。aweme 使用 DKMediaResolver 的标准资源字典结构。
void DKParseAPIResolve(NSString *shareURL, NSString *quality,
                       void (^completion)(NSDictionary *aweme, NSString *error));

#ifdef __cplusplus
}
#endif

#endif
