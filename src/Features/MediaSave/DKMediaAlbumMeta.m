#import "DKMediaAlbumMeta.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *gDKPendingAlbumDescription = nil;
static NSTimeInterval gDKPendingAlbumDescriptionSetAt = 0.0;

static NSString *DKSafeStr(id obj, NSString *key) {
    if (!obj) return nil;
    @try {
        id v = [obj valueForKey:key];
        return ([v isKindOfClass:NSString.class] && ((NSString *)v).length > 0) ? (NSString *)v : nil;
    } @catch (__unused NSException *e) {
        return nil;
    }
}

NSString * _Nullable DKMediaBuildAlbumDescription(id _Nullable aweme) {
    if (!aweme || !DKPrefBool(DKKeySaveAlbumDescription)) return nil;
    NSMutableArray<NSString *> *fields = [NSMutableArray array];

    id author = nil;
    @try { author = [aweme valueForKey:@"author"]; } @catch (__unused NSException *e) {}
    NSString *nickname = DKSafeStr(author, @"nickname");
    if (nickname) [fields addObject:[NSString stringWithFormat:@"抖音作者：%@", nickname]];

    NSString *displayID = DKSafeStr(author, @"uniqueIDForShow") ?: DKSafeStr(author, @"shortID");
    if (displayID) [fields addObject:[NSString stringWithFormat:@"作者 ID：%@", displayID]];

    NSString *secUid = DKSafeStr(author, @"secUid");
    if (secUid) [fields addObject:[NSString stringWithFormat:@"作者主页：https://www.douyin.com/user/%@", secUid]];

    NSString *caption = DKSafeStr(aweme, @"caption") ?: DKSafeStr(aweme, @"descriptionString");
    if (caption) [fields addObject:[NSString stringWithFormat:@"作品文案：%@", caption]];

    NSString *shareURL = DKSafeStr(aweme, @"shareURL");
    if (shareURL) {
        NSRange q = [shareURL rangeOfString:@"?"];
        NSString *compact = q.location != NSNotFound ? [shareURL substringToIndex:q.location] : shareURL;
        [fields addObject:[NSString stringWithFormat:@"作品链接：%@", compact]];
    }

    @try {
        id ts = [aweme valueForKey:@"createTime"];
        if ([ts respondsToSelector:@selector(doubleValue)] && [ts doubleValue] > 0) {
            NSTimeInterval sec = [ts doubleValue];
            if (sec > 1e12) sec /= 1000.0;
            static NSDateFormatter *fmt = nil;
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                fmt = [NSDateFormatter new];
                fmt.dateFormat = @"yyyy-MM-dd HH:mm:ss";
                fmt.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            });
            [fields addObject:[NSString stringWithFormat:@"发布时间：%@", [fmt stringFromDate:[NSDate dateWithTimeIntervalSince1970:sec]]]];
        }
    } @catch (__unused NSException *e) {
    }

    return fields.count > 0 ? [fields componentsJoinedByString:@"\n"] : nil;
}

void DKMediaLibrarySetPendingAlbumDescription(NSString * _Nullable desc) {
    if (desc.length == 0) {
        gDKPendingAlbumDescription = nil;
        gDKPendingAlbumDescriptionSetAt = 0.0;
        return;
    }
    gDKPendingAlbumDescription = [desc copy];
    gDKPendingAlbumDescriptionSetAt = CFAbsoluteTimeGetCurrent();
}

NSString * _Nullable DKMediaLibraryConsumePendingAlbumDescription(void) {
    if (!DKPrefBool(DKKeySaveAlbumDescription) || gDKPendingAlbumDescription.length == 0) {
        gDKPendingAlbumDescription = nil;
        return nil;
    }
    if ((CFAbsoluteTimeGetCurrent() - gDKPendingAlbumDescriptionSetAt) > 60.0) {
        gDKPendingAlbumDescription = nil;
        return nil;
    }
    return gDKPendingAlbumDescription;
}

NSData * _Nullable DKMediaEmbedDescriptionInImageData(NSData *data, NSString * _Nullable uti, NSString *description) {
    if (data.length == 0 || description.length == 0) return nil;
    if ([uti containsString:@"gif"]) return nil;

    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!source) return nil;
    CFStringRef sourceType = CGImageSourceGetType(source);
    if (!sourceType || CFStringFind(sourceType, CFSTR("gif"), kCFCompareCaseInsensitive).location != kCFNotFound) {
        CFRelease(source);
        return nil;
    }

    NSMutableData *outData = [NSMutableData data];
    CGImageDestinationRef dest = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)outData, sourceType, 1, NULL);
    if (!dest) {
        CFRelease(source);
        return nil;
    }

    NSDictionary *existing = (__bridge_transfer NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, 0, NULL);
    NSMutableDictionary *props = [NSMutableDictionary dictionaryWithDictionary:existing ?: @{}];

    NSMutableDictionary *tiff = [NSMutableDictionary dictionaryWithDictionary:[props[(NSString *)kCGImagePropertyTIFFDictionary] isKindOfClass:NSDictionary.class] ? props[(NSString *)kCGImagePropertyTIFFDictionary] : @{}];
    tiff[(NSString *)kCGImagePropertyTIFFImageDescription] = description;
    props[(NSString *)kCGImagePropertyTIFFDictionary] = tiff;

    NSMutableDictionary *exif = [NSMutableDictionary dictionaryWithDictionary:[props[(NSString *)kCGImagePropertyExifDictionary] isKindOfClass:NSDictionary.class] ? props[(NSString *)kCGImagePropertyExifDictionary] : @{}];
    exif[(NSString *)kCGImagePropertyExifUserComment] = description;
    props[(NSString *)kCGImagePropertyExifDictionary] = exif;

    NSMutableDictionary *iptc = [NSMutableDictionary dictionaryWithDictionary:[props[(NSString *)kCGImagePropertyIPTCDictionary] isKindOfClass:NSDictionary.class] ? props[(NSString *)kCGImagePropertyIPTCDictionary] : @{}];
    iptc[(NSString *)kCGImagePropertyIPTCCaptionAbstract] = description;
    props[(NSString *)kCGImagePropertyIPTCDictionary] = iptc;

    CGImageDestinationAddImageFromSource(dest, source, 0, (__bridge CFDictionaryRef)props);
    BOOL ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    CFRelease(source);
    return (ok && outData.length > 0) ? [outData copy] : nil;
}

void DKMediaExportVideoWithDescription(NSURL *sourceURL, NSString *description, void (^completion)(NSURL * _Nullable tempURL)) {
    if (!sourceURL || description.length == 0) {
        completion(nil);
        return;
    }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:sourceURL options:nil];
    AVAssetExportSession *session = [AVAssetExportSession exportSessionWithAsset:asset presetName:AVAssetExportPresetPassthrough];
    if (!session) {
        completion(nil);
        return;
    }

    NSURL *tempURL = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[NSString stringWithFormat:@"dk_meta_%@.mp4", NSUUID.UUID.UUIDString]];
    AVMutableMetadataItem *item = [AVMutableMetadataItem metadataItem];
    item.keySpace = AVMetadataKeySpaceCommon;
    item.key = AVMetadataCommonKeyDescription;
    item.value = description;

    NSMutableArray<AVMetadataItem *> *items = [NSMutableArray arrayWithArray:asset.metadata ?: @[]];
    [items addObject:item];
    session.metadata = items;
    session.outputURL = tempURL;
    session.outputFileType = AVFileTypeMPEG4;
    [session exportAsynchronouslyWithCompletionHandler:^{
        if (session.status == AVAssetExportSessionStatusCompleted) {
            completion(tempURL);
        } else {
            [NSFileManager.defaultManager removeItemAtURL:tempURL error:nil];
            completion(nil);
        }
    }];
}
