#import "DKQuickMediaSnapshot.h"
#import "DKMediaSelect.h"

static NSArray<DKMediaCandidate *> *DKQuickFrozenCandidates(NSArray<DKMediaCandidate *> *source) {
    NSMutableArray<DKMediaCandidate *> *frozen = [NSMutableArray array];
    for (DKMediaCandidate *candidate in source) {
        NSMutableArray<NSString *> *urls = [NSMutableArray array];
        for (NSString *url in candidate.urls) [urls addObject:[url copy]];
        [frozen addObject:[DKMediaCandidate candidateWithURLs:[urls copy] tag:[candidate.tag copy]]];
    }
    return [frozen copy];
}

static NSArray<DKMediaSaveItem *> *DKQuickFrozenItems(NSArray<DKMediaSaveItem *> *source) {
    NSMutableArray<DKMediaSaveItem *> *frozen = [NSMutableArray array];
    for (DKMediaSaveItem *item in source) {
        DKMediaSaveItem *copy = [DKMediaSaveItem itemWithKind:item.kind primary:DKQuickFrozenCandidates(item.primary)];
        copy.paired = DKQuickFrozenCandidates(item.paired);
        copy.music = DKQuickFrozenCandidates(item.music);
        [frozen addObject:copy];
    }
    return [frozen copy];
}

@interface DKQuickMediaSnapshot ()
@property (nonatomic, readonly, copy) NSDictionary<NSNumber *, NSArray<DKMediaSaveItem *> *> *actionItems;
- (BOOL)hasContentForAction:(DKQuickMediaAction)action;
@end

@implementation DKQuickMediaSnapshot
- (instancetype)initWithResolvedAweme:(NSDictionary *)resolved text:(NSString *)text
                    albumDescription:(NSString *)albumDescription {
    if ((self = [super init])) {
        _text = [text copy];
        _albumDescription = [albumDescription copy];
        _isAlbum = DKSelectAwemeIsAlbum(resolved);
        DKMediaSaveItem *video = _isAlbum ? nil : DKSelectAwemeMain(resolved);
        DKMediaSaveItem *audio = DKSelectAwemeMusic(resolved);
        DKMediaSaveItem *cover = DKSelectAwemeCover(resolved);
        _actionItems = @{
            @(DKQuickMediaActionVideo): DKQuickFrozenItems(_isAlbum ? DKSelectAlbumItems(resolved, YES) : video ? @[video] : @[]),
            @(DKQuickMediaActionAudio): DKQuickFrozenItems(audio ? @[audio] : @[]),
            @(DKQuickMediaActionCover): DKQuickFrozenItems(cover ? @[cover] : @[])
        };
    }
    return self;
}

- (NSArray<DKMediaSaveItem *> *)itemsForAction:(DKQuickMediaAction)action {
    return DKQuickFrozenItems(self.actionItems[@(action)] ?: @[]);
}

- (BOOL)hasContentForAction:(DKQuickMediaAction)action {
    return action == DKQuickMediaActionCopyText ? self.text.length > 0 : self.actionItems[@(action)].count > 0;
}
@end

NSString *DKQuickMediaActionTitle(DKQuickMediaSnapshot *snapshot, DKQuickMediaAction action) {
    switch (action) {
        case DKQuickMediaActionVideo: return snapshot.isAlbum ? @"下载图集" : @"下载视频";
        case DKQuickMediaActionAudio: return @"下载音频";
        case DKQuickMediaActionCopyText: return @"复制文案";
        case DKQuickMediaActionCover: return @"下载封面";
        default: return @"作品操作";
    }
}

BOOL DKQuickMediaActionAvailable(DKQuickMediaSnapshot *snapshot, DKQuickMediaAction action) {
    return [snapshot hasContentForAction:action];
}
