// DKOriginalQualityAPI.h — 抖音原画与多画质接口支持
#ifndef DKOriginalQualityAPI_h
#define DKOriginalQualityAPI_h

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

// 原画接口（302 重定向获取真实地址）
// URL: https://aweme.snssdk.com/aweme/v1/play/?video_id=<vid>&ratio=default&line=0
// 返回：302 Location（原画无水印视频地址）
NSString *DKGetOriginalQualityURL(NSString *videoID);

// 多画质接口（aweme detail）
// URL: https://www.douyin.com/aweme/v1/web/aweme/detail/
// 参数: aweme_id=<vid>
// 返回: item.play_addr.url_list[], item.bit_rate, item.FPS, item.width/height
NSDictionary *DKGetQualityList(NSString *videoID);

// 从 play_addr.url_list 选择指定画质或最高画质
// quality: @"4K"/@"2K"/@"1080p"/@"720p"/@"540p"/nil(最高)
// 返回: 匹配画质的 URL 或最高画质 URL
NSString *DKSelectQualityURL(NSArray *qualities, NSString *quality);

#ifdef __cplusplus
}
#endif

#endif
