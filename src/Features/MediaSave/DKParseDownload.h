#ifndef DKParseDownload_h
#define DKParseDownload_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

// 从当前作品的分享链接解析媒体。画质选择与原画开关在发起请求时读取。
void DKParseDownloadAweme(id aweme, UIWindowScene *scene);

#ifdef __cplusplus
}
#endif

#endif
