// DKOriginalQualityAPI.m — 抖音原画与多画质接口实现
#import "DKOriginalQualityAPI.h"
#import "DKMediaSaveDiagnostics.h"

static NSString *const kDKOriginalQualityAPIURL = @"https://aweme.snssdk.com/aweme/v1/play/";
static NSString *const kDKQualityListAPIURL = @"https://www.douyin.com/aweme/v1/web/aweme/detail/";

// 原画接口：通过 302 重定向获取真实地址（无需 Cookie，但部分媒体需要 Referer）
NSString *DKGetOriginalQualityURL(NSString *videoID) {
    if (!videoID || videoID.length == 0) return nil;

    NSURLComponents *components = [[NSURLComponents alloc] init];
    components.scheme = @"https";
    components.host = @"aweme.snssdk.com";
    components.path = @"/aweme/v1/play/";
    components.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"video_id" value:videoID],
        [NSURLQueryItem queryItemWithName:@"ratio" value:@"default"],
        [NSURLQueryItem queryItemWithName:@"line" value:@"0"]
    ];

    NSURL *url = components.URL;
    if (!url) return nil;

    // 发送 HEAD 请求获取 302 Location
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"HEAD";
    [request setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
    // 部分媒体需要 Referer 才能正确重定向
    [request setValue:@"https://www.douyin.com" forHTTPHeaderField:@"Referer"];

    __block NSString *location = nil;
    __block BOOL finished = NO;

    NSURLSession *session = [NSURLSession sharedSession];
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            DKMediaSaveNote([NSString stringWithFormat:@"原画接口 HEAD 请求失败: %@", error.localizedDescription]);
            finished = YES;
            return;
        }

        NSHTTPURLResponse *httpResponse = (NSHTTPURLResponse *)response;
        if (httpResponse.statusCode == 302) {
            location = httpResponse.allHeaderFields[@"Location"];
        } else if (httpResponse.statusCode >= 200 && httpResponse.statusCode < 300) {
            // 某些情况直接返回 200 + Location 头
            location = httpResponse.allHeaderFields[@"Location"];
        }
        finished = YES;
    }];
    [task resume];

    // 同步等待结果（最长等待 15 秒）
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:15.0];
    while (!finished && [[NSDate date] compare:limit] == NSOrderedAscending) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, true);
    }

    return location;
}

// 多画质接口：获取所有 bit_rate 信息
NSDictionary *DKGetQualityList(NSString *videoID) {
    if (!videoID || videoID.length == 0) return nil;

    NSURLComponents *components = [[NSURLComponents alloc] init];
    components.scheme = @"https";
    components.host = @"www.douyin.com";
    components.path = @"/aweme/v1/web/aweme/detail/";
    components.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"aweme_id" value:videoID],
        [NSURLQueryItem queryItemWithName:@"aid" value:@"6383"],
        [NSURLQueryItem queryItemWithName:@"version_name" value:@"41.4.0"],
        [NSURLQueryItem queryItemWithName:@"version_code" value:@"414000"]
    ];

    NSURL *url = components.URL;
    if (!url) return nil;

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"GET";
    [request setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
    // 必须带 Origin 和 Referer 才能正常返回
    [request setValue:@"https://open.douyin.com" forHTTPHeaderField:@"Origin"];
    [request setValue:@"https://open.douyin.com" forHTTPHeaderField:@"Referer"];

    __block NSDictionary *result = nil;
    __block BOOL finished = NO;

    NSURLSession *session = [NSURLSession sharedSession];
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            DKMediaSaveNote([NSString stringWithFormat:@"多画质接口请求失败: %@", error.localizedDescription]);
            finished = YES;
            return;
        }

        NSHTTPURLResponse *httpResponse = (NSHTTPURLResponse *)response;
        if (httpResponse.statusCode != 200) {
            DKMediaSaveNote([NSString stringWithFormat:@"多画质接口 HTTP 状态码: %ld", (long)httpResponse.statusCode]);
            finished = YES;
            return;
        }

        @try {
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil];
            if ([json isKindOfClass:NSDictionary.class]) {
                NSDictionary *aweme = json[@"aweme"];
                if ([aweme isKindOfClass:NSDictionary.class]) {
                    // 提取关键信息
                    NSMutableDictionary *extracted = [NSMutableDictionary dictionary];

                    NSDictionary *playAddr = aweme[@"play_addr"];
                    if ([playAddr isKindOfClass:NSDictionary.class]) {
                        extracted[@"url_list"] = playAddr[@"url_list"];
                        extracted[@"data_size"] = playAddr[@"data_size"];
                        extracted[@"width"] = playAddr[@"width"];
                        extracted[@"height"] = playAddr[@"height"];
                    }

                    extracted[@"bit_rate"] = aweme[@"bit_rate"];
                    extracted[@"FPS"] = aweme[@"FPS"];
                    extracted[@"is_h265"] = aweme[@"is_h265"];
                    extracted[@"is_bytevc1"] = aweme[@"is_bytevc1"];
                    extracted[@"codec_type"] = aweme[@"codec_type"];

                    extracted[@"duration"] = aweme[@"duration"];
                    extracted[@"title"] = aweme[@"share_title"];

                    result = extracted;
                }
            }
        } @catch (__unused NSException *e) {
            DKMediaSaveNote(@"多画质接口 JSON 解析失败");
        }
        finished = YES;
    }];
    [task resume];

    // 同步等待结果（最长等待 15 秒）
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:15.0];
    while (!finished && [[NSDate date] compare:limit] == NSOrderedAscending) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, true);
    }

    return result ?: @{};
}

// 从qualities中选择指定画质或最高画质的URL
// qualities: 从DKGetQualityList返回的url_list数组
// quality: @"4K"/@"2K"/@"1080p"/@"720p"/@"540p"/nil(最高)
NSString *DKSelectQualityURL(NSArray<NSDictionary *> *qualities, NSString *quality) {
    if (!qualities || qualities.count == 0) return nil;

    // 如果指定了画质，尝试精确匹配
    if (quality.length > 0) {
        for (NSDictionary *item in qualities) {
            NSString *url = nil;
            if ([item isKindOfClass:NSString.class]) {
                url = (NSString *)item;
            } else if ([item isKindOfClass:NSDictionary.class]) {
                url = item[@"url"];
            }
            if (url.length == 0) continue;

            // 粗略匹配：检查 URL 是否包含画质标识
            NSString *lowerURL = [url lowercaseString];
            if ([quality isEqualToString:@"4K"]) {
                if ([lowerURL containsString:@"4k"] || [lowerURL containsString:@"2160"]) return url;
            } else if ([quality isEqualToString:@"2K"]) {
                if ([lowerURL containsString:@"2k"] || [lowerURL containsString:@"1440"]) return url;
            } else if ([quality isEqualToString:@"1080p"]) {
                if ([lowerURL containsString:@"1080"] || [lowerURL containsString:@"full"]) return url;
            } else if ([quality isEqualToString:@"720p"]) {
                if ([lowerURL containsString:@"720"]) return url;
            } else if ([quality isEqualToString:@"540p"]) {
                if ([lowerURL containsString:@"540"]) return url;
            }
        }
    }

    // 默认返回第一个 URL（通常是最高画质）
    id first = qualities.firstObject;
    if ([first isKindOfClass:NSString.class]) return (NSString *)first;
    if ([first isKindOfClass:NSDictionary.class]) return first[@"url"];

    return nil;
}
