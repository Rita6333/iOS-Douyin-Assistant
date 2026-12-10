// DKOriginalQualityAPI.m — 解析分享链接，保留视频、图集、实况与音频的资源类型。
#import "DKOriginalQualityAPI.h"
#import "DKKeys.h"
#import "DKMediaSaveDiagnostics.h"
#import "DKRuntimeLog.h"
#import <math.h>

static NSDictionary *DKParseDictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSString *DKParseString(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

static NSString *DKParseHTTPURL(id value) {
    NSString *text = [DKParseString(value) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSURLComponents *components = text.length ? [NSURLComponents componentsWithString:text] : nil;
    NSString *scheme = components.scheme.lowercaseString;
    if (!components.host.length || (![@"https" isEqual:scheme] && ![@"http" isEqual:scheme])) return nil;
    return components.URL.absoluteString;
}

NSString *DKParseAPIEndpoint(void) {
    NSString *endpoint = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyParseApiURL];
    endpoint = [endpoint stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return endpoint.length ? endpoint : @"https://parse.lxin.us.ci/?url=";
}

NSArray<NSString *> *DKParseAPIQualities(void) {
    return @[@"origin", @"1080p", @"720p", @"540p", @"480p"];
}

NSURL *DKParseAPIRequestURL(NSString *shareURL, NSString *quality) {
    NSString *source = DKParseHTTPURL(shareURL);
    NSString *endpoint = DKParseHTTPURL(DKParseAPIEndpoint());
    if (!source || !endpoint) return nil;
    NSString *selected = [quality stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    BOOL useDefault = !selected.length || [selected isEqual:@"default"];
    if (!useDefault && ![DKParseAPIQualities() containsObject:selected]) return nil;

    NSURLComponents *components = [NSURLComponents componentsWithString:endpoint];
    NSString *sourceParameter = @"url";
    BOOL hasURLParameter = NO;
    for (NSURLQueryItem *item in components.queryItems) {
        if ([item.name isEqual:@"url"]) hasURLParameter = YES;
    }
    NSURLQueryItem *last = components.queryItems.lastObject;
    if (!hasURLParameter && [endpoint hasSuffix:@"="] && last.name.length && !last.value.length
        && ![last.name isEqual:@"quality"]) sourceParameter = last.name;
    NSMutableArray<NSURLQueryItem *> *items = [NSMutableArray array];
    for (NSURLQueryItem *item in components.queryItems) {
        if (![item.name isEqual:sourceParameter] && ![item.name isEqual:@"quality"]) [items addObject:item];
    }
    [items addObject:[NSURLQueryItem queryItemWithName:sourceParameter value:source]];
    if (!useDefault) [items addObject:[NSURLQueryItem queryItemWithName:@"quality" value:selected]];
    components.queryItems = items;
    // NSURLComponents 允许查询值中的 + 原样出现，表单式服务端会把它解成空格。
    components.percentEncodedQuery = [components.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];
    return components.URL;
}

// 仅遍历明确的地址模型。调用方决定媒体类型，不扫描作者、头像等元数据。
static void DKParseCollectURLs(id value, NSMutableArray<NSString *> *urls, NSUInteger depth) {
    if (!value || value == NSNull.null || depth > 3) return;
    NSString *url = DKParseHTTPURL(value);
    if (url) {
        if (![urls containsObject:url]) [urls addObject:url];
        return;
    }
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) DKParseCollectURLs(item, urls, depth + 1);
        return;
    }
    NSDictionary *address = DKParseDictionary(value);
    for (NSString *key in @[@"urls", @"url_list", @"urlList", @"url"]) {
        DKParseCollectURLs(address[key], urls, depth + 1);
    }
}

static NSArray<NSString *> *DKParseURLs(id value) {
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    DKParseCollectURLs(value, urls, 0);
    return urls;
}

static NSArray<NSString *> *DKParseURLsForKeys(NSDictionary *dictionary, NSArray<NSString *> *keys) {
    NSMutableArray<NSString *> *urls = [NSMutableArray array];
    for (NSString *key in keys) DKParseCollectURLs(dictionary[key], urls, 0);
    return urls;
}

static NSNumber *DKParseDimension(NSDictionary *dictionary, NSString *key, NSString *alternate) {
    id value = dictionary[key] ?: dictionary[alternate];
    double number = [value respondsToSelector:@selector(doubleValue)] ? [value doubleValue] : 0;
    return isfinite(number) && number > 0 ? @(number) : nil;
}

static NSDictionary *DKParseAddress(NSArray<NSString *> *urls, NSDictionary *metadata) {
    if (!urls.count) return nil;
    NSMutableDictionary *address = [@{@"urls": urls} mutableCopy];
    NSNumber *width = DKParseDimension(metadata, @"width", @"w");
    NSNumber *height = DKParseDimension(metadata, @"height", @"h");
    if (width) address[@"w"] = width;
    if (height) address[@"h"] = height;
    return address;
}

static NSDictionary *DKParseVideo(id value) {
    NSDictionary *video = DKParseDictionary(value);
    NSMutableArray<NSString *> *urls = [DKParseURLs(value) mutableCopy];
    for (NSString *key in @[@"play", @"play_addr", @"playAddr", @"play_url", @"video_url", @"video_list"]) {
        DKParseCollectURLs(video[key], urls, 0);
    }
    NSDictionary *play = DKParseAddress(urls, video);
    return play ? @{@"play": play} : nil;
}

static NSDictionary *DKParseImageEntry(id value, id pairedVideo) {
    NSDictionary *image = DKParseDictionary(value);
    NSArray<NSString *> *urls = DKParseURLs(value);
    if (!urls.count) urls = DKParseURLsForKeys(image, @[@"image", @"image_url", @"imageURL", @"display_image", @"origin_image"]);
    id video = image[@"clip"] ?: image[@"video"] ?: image[@"live_video"] ?: image[@"liveVideo"] ?: image[@"video_url"] ?: pairedVideo;
    NSDictionary *clip = DKParseVideo(video);
    if (!urls.count && !clip) return nil;
    NSMutableDictionary *entry = [@{@"urls": urls ?: @[]} mutableCopy];
    NSArray *freeURLs = DKParseURLsForKeys(image, @[@"free", @"watermark_free", @"watermarkFreeUrlList"]);
    if (freeURLs.count) entry[@"free"] = freeURLs;
    if (clip) entry[@"clip"] = clip;
    id clipType = image[@"clipType"] ?: image[@"clip_type"];
    if ([clipType respondsToSelector:@selector(integerValue)]) entry[@"clipType"] = @([clipType integerValue]);
    else if (!urls.count && clip) entry[@"clipType"] = @4;
    if (urls.count && clip) entry[@"livePhotoType"] = @1;
    return entry;
}

static NSDictionary *DKParseAweme(NSDictionary *payload) {
    NSDictionary *nested = DKParseDictionary(payload[@"aweme_detail"]) ?: DKParseDictionary(payload[@"aweme"]);
    if (nested) payload = nested;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSMutableArray *images = [NSMutableArray array];
    id rawImages = payload[@"images"] ?: payload[@"pics"] ?: payload[@"image_list"];
    NSArray *sourceImages = [rawImages isKindOfClass:NSArray.class] ? rawImages : @[];
    NSArray *live = [payload[@"live"] isKindOfClass:NSArray.class] ? payload[@"live"] : @[];
    for (NSUInteger index = 0; index < sourceImages.count; index++) {
        id pairedVideo = index < live.count ? live[index] : nil;
        NSDictionary *entry = DKParseImageEntry(sourceImages[index], pairedVideo);
        if (entry) [images addObject:entry];
    }
    if (images.count) {
        result[@"type"] = @68;
        result[@"images"] = images;
    }

    NSDictionary *video = DKParseVideo(payload[@"video"]);
    NSMutableArray<NSString *> *videoURLs = [DKParseURLsForKeys(payload, @[@"url", @"video_url", @"play_url", @"video_list", @"play_addr"]) mutableCopy];
    for (NSString *url in DKParseDictionary(video[@"play"])[@"urls"]) {
        if (![videoURLs containsObject:url]) [videoURLs addObject:url];
    }
    NSMutableDictionary *normalizedVideo = [NSMutableDictionary dictionary];
    NSDictionary *play = DKParseAddress(videoURLs, DKParseDictionary(payload[@"video"]) ?: payload);
    if (play) normalizedVideo[@"play"] = play;
    NSArray *coverURLs = DKParseURLsForKeys(payload, @[@"cover", @"cover_url", @"coverUrl"]);
    if (!coverURLs.count) coverURLs = DKParseURLsForKeys(DKParseDictionary(payload[@"video"]), @[@"cover", @"cover_url", @"origin_cover"]);
    NSDictionary *cover = DKParseAddress(coverURLs, nil);
    if (cover) normalizedVideo[@"cover"] = cover;
    if (normalizedVideo.count) result[@"video"] = normalizedVideo;

    NSArray *musicURLs = DKParseURLsForKeys(payload, @[@"music", @"music_url", @"audio", @"audio_url"]);
    NSDictionary *music = DKParseDictionary(payload[@"music"]);
    if (!musicURLs.count) musicURLs = DKParseURLsForKeys(music, @[@"play", @"play_url", @"play_url_list"]);
    if (musicURLs.count) result[@"music"] = @{@"urls": musicURLs};
    NSString *title = DKParseString(payload[@"title"]) ?: DKParseString(payload[@"desc"]);
    if (title.length) result[@"title"] = title;
    NSString *quality = DKParseString(payload[@"quality"]);
    if (quality.length) result[@"quality"] = quality;
    if (!images.count && !play) return nil;
    return result;
}

static void DKParseFinish(void (^completion)(NSDictionary *, NSString *), NSDictionary *aweme, NSString *error) {
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{ completion(aweme, error); });
}

void DKParseAPIResolve(NSString *shareURL, NSString *quality, void (^completion)(NSDictionary *, NSString *)) {
    NSURL *url = DKParseAPIRequestURL(shareURL, quality);
    if (!url) {
        DKRuntimeLogEvent(@"parser", @"invalid_request", @{});
        DKParseFinish(completion, nil, @"解析接口地址、分享链接或画质无效");
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:20.0];
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    DKRuntimeLogEvent(@"parser", @"request_started", @{@"quality": [DKParseAPIQualities() containsObject:quality] ? quality : @"default"});
    DKMediaSaveNote([NSString stringWithFormat:@"解析接口请求，画质 %@", quality.length ? quality : @"默认"]);
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *networkError) {
        if (networkError) {
            DKRuntimeLogEvent(@"parser", @"network_failed", @{@"domain": networkError.domain, @"code": @(networkError.code)});
            DKMediaSaveNote([NSString stringWithFormat:@"解析接口网络错误 %ld", (long)networkError.code]);
            DKParseFinish(completion, nil, networkError.code == NSURLErrorTimedOut ? @"解析接口请求超时" : @"解析接口网络请求失败");
            return;
        }
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (status < 200 || status >= 300) {
            DKRuntimeLogEvent(@"parser", @"http_failed", @{@"status": @(status)});
            DKMediaSaveNote([NSString stringWithFormat:@"解析接口 HTTP %ld", (long)status]);
            DKParseFinish(completion, nil, [NSString stringWithFormat:@"解析接口返回 HTTP %ld", (long)status]);
            return;
        }
        NSDictionary *json = data.length ? DKParseDictionary([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) : nil;
        if (!json) {
            DKRuntimeLogEvent(@"parser", @"invalid_json", @{@"bytes": @(data.length)});
            DKParseFinish(completion, nil, @"解析接口返回格式无效");
            return;
        }
        id code = json[@"code"];
        if ([code respondsToSelector:@selector(integerValue)] && [code integerValue] != 200 && [code integerValue] != 0) {
            DKRuntimeLogEvent(@"parser", @"business_failed", @{@"code": @([code integerValue])});
            DKMediaSaveNote([NSString stringWithFormat:@"解析接口业务状态 %ld", (long)[code integerValue]]);
            DKParseFinish(completion, nil, DKParseString(json[@"msg"]) ?: @"解析接口未能解析该作品");
            return;
        }
        NSDictionary *payload = DKParseDictionary(json[@"data"]) ?: json;
        NSDictionary *aweme = DKParseAweme(payload);
        DKRuntimeLogEvent(@"parser", @"request_finished", @{@"success": @(aweme != nil), @"images": @([aweme[@"images"] count]), @"video": @(aweme[@"video"] != nil)});
        DKMediaSaveNote(aweme ? @"解析接口资源标准化完成" : @"解析接口没有可用媒体地址");
        DKParseFinish(completion, aweme, aweme ? nil : @"解析接口未返回可用下载链接");
    }] resume];
}
