// Foundation 回归：宿主原位复用数据、可变 URL 和任务模型写入不能改变已展开菜单的作品。
#import <Foundation/Foundation.h>
#import <stdio.h>
#import <stdlib.h>
#import "DKQuickMediaSnapshot.h"
#import "DKMediaSaveItem.h"

static void Check(BOOL passed, NSString *message) {
    if (!passed) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
}

static NSString *FirstURL(DKQuickMediaSnapshot *snapshot, DKQuickMediaAction action) {
    return [snapshot itemsForAction:action].firstObject.primary.firstObject.urls.firstObject;
}

int main(void) {
    @autoreleasepool {
        DKQuickMediaSnapshot *snapshot;
        __weak NSDictionary *releasedSource;
        @autoreleasepool {
            NSMutableString *videoURL = [@"https://example.test/work-a.mp4" mutableCopy];
            NSMutableString *coverURL = [@"https://example.test/work-a.jpg" mutableCopy];
            NSMutableString *musicURL = [@"https://example.test/work-a.mp3" mutableCopy];
            NSMutableString *text = [@"作品 A #话题" mutableCopy];
            NSMutableString *description = [@"作品 A 的相册描述" mutableCopy];
            NSMutableDictionary *source = [@{
                @"type": @0,
                @"video": @{@"play": @{@"urls": @[videoURL]}, @"cover": @{@"urls": @[coverURL]}},
                @"music": @{@"urls": @[musicURL]}
            } mutableCopy];
            releasedSource = source;
            snapshot = [[DKQuickMediaSnapshot alloc] initWithResolvedAweme:source text:text albumDescription:description];

            [videoURL setString:@"https://example.test/work-b.mp4"];
            [coverURL setString:@"https://example.test/work-b.jpg"];
            [musicURL setString:@"https://example.test/work-b.mp3"];
            [text setString:@"作品 B"];
            [description setString:@"作品 B 的相册描述"];
            [source removeAllObjects];

            Check([FirstURL(snapshot, DKQuickMediaActionVideo) isEqual:@"https://example.test/work-a.mp4"], @"video keeps the captured URL after native string mutation");
            Check([FirstURL(snapshot, DKQuickMediaActionCover) isEqual:@"https://example.test/work-a.jpg"], @"cover keeps the captured URL");
            Check([FirstURL(snapshot, DKQuickMediaActionAudio) isEqual:@"https://example.test/work-a.mp3"], @"audio keeps the captured URL");
            Check([[snapshot itemsForAction:DKQuickMediaActionVideo].firstObject.music.firstObject.urls.firstObject isEqual:@"https://example.test/work-a.mp3"], @"video fallback soundtrack is frozen too");
            Check([snapshot.text isEqual:@"作品 A #话题"] && [snapshot.albumDescription isEqual:@"作品 A 的相册描述"], @"text and metadata do not follow reused native strings");
        }
        Check(releasedSource == nil, @"snapshot does not retain the source dictionary or native model graph");
        for (NSInteger action = DKQuickMediaActionVideo; action <= DKQuickMediaActionCover; action++) {
            Check(DKQuickMediaActionAvailable(snapshot, (DKQuickMediaAction)action), @"captured video exposes its four applicable actions");
        }
        Check([DKQuickMediaActionTitle(snapshot, DKQuickMediaActionVideo) isEqual:@"下载视频"], @"captured video title is stable");

        DKMediaSaveItem *taskItem = [snapshot itemsForAction:DKQuickMediaActionVideo].firstObject;
        taskItem.kind = DKMediaKindAudio;
        taskItem.primary.firstObject.urls = @[@"https://example.test/task-replacement.mp4"];
        taskItem.music = @[];
        DKMediaSaveItem *nextTaskItem = [snapshot itemsForAction:DKQuickMediaActionVideo].firstObject;
        Check(nextTaskItem.kind == DKMediaKindVideo && nextTaskItem.music.count > 0
            && [nextTaskItem.primary.firstObject.urls.firstObject isEqual:@"https://example.test/work-a.mp4"], @"mutating a submitted task cannot mutate snapshot resources");

        NSMutableString *photoURL = [@"https://example.test/album-a.jpg" mutableCopy];
        NSMutableString *pairedURL = [@"https://example.test/album-a.mov" mutableCopy];
        NSMutableArray *images = [NSMutableArray arrayWithObject:@{
            @"urls": @[photoURL], @"clip": @{@"play": @{@"urls": @[pairedURL]}}
        }];
        DKQuickMediaSnapshot *album = [[DKQuickMediaSnapshot alloc] initWithResolvedAweme:@{@"type": @68, @"images": images}
            text:nil albumDescription:nil];
        [photoURL setString:@"https://example.test/album-b.jpg"];
        [pairedURL setString:@"https://example.test/album-b.mov"];
        [images removeAllObjects];
        DKMediaSaveItem *albumItem = [album itemsForAction:DKQuickMediaActionVideo].firstObject;
        Check(albumItem.kind == DKMediaKindLivePhoto && [albumItem.paired.firstObject.urls.firstObject isEqual:@"https://example.test/album-a.mov"], @"album live-photo pairs keep the original clip URL");
        Check([albumItem.primary.firstObject.urls.firstObject isEqual:@"https://example.test/album-a.jpg"], @"album photos survive mutable source-list reuse");
        Check([DKQuickMediaActionTitle(album, DKQuickMediaActionVideo) isEqual:@"下载图集"], @"album title keeps the captured media type");
        Check(!DKQuickMediaActionAvailable(album, DKQuickMediaActionCover), @"unsupported album cover action stays unavailable");

        DKQuickMediaSnapshot *empty = [[DKQuickMediaSnapshot alloc] initWithResolvedAweme:@{} text:nil albumDescription:nil];
        for (NSInteger action = DKQuickMediaActionVideo; action <= DKQuickMediaActionCover; action++) {
            Check(!DKQuickMediaActionAvailable(empty, (DKQuickMediaAction)action)
                && !DKQuickMediaActionAvailable(nil, (DKQuickMediaAction)action), @"empty or missing capture never enables a media action");
        }
        Check(!DKQuickMediaActionAvailable(snapshot, (DKQuickMediaAction)999)
            && [snapshot itemsForAction:(DKQuickMediaAction)999].count == 0, @"unknown action cannot obtain media");
        puts("Quick media snapshot tests passed");
    }
    return 0;
}
