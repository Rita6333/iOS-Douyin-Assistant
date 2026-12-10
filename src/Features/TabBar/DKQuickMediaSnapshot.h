// DKQuickMediaSnapshot.h — 菜单展开时冻结的作品资源，独立于可复用的宿主模型。
#ifndef DKQuickMediaSnapshot_h
#define DKQuickMediaSnapshot_h

#import <Foundation/Foundation.h>
@class DKMediaSaveItem;

typedef NS_ENUM(NSInteger, DKQuickMediaAction) {
    DKQuickMediaActionVideo = 0,
    DKQuickMediaActionAudio,
    DKQuickMediaActionCopyText,
    DKQuickMediaActionCover,
};

NS_ASSUME_NONNULL_BEGIN
@interface DKQuickMediaSnapshot : NSObject
@property (nonatomic, readonly, copy, nullable) NSString *text;
@property (nonatomic, readonly, copy, nullable) NSString *albumDescription;
@property (nonatomic, readonly) BOOL isAlbum;
- (instancetype)initWithResolvedAweme:(NSDictionary *)resolved text:(nullable NSString *)text
                    albumDescription:(nullable NSString *)albumDescription;
- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;
// 返回任务专用副本，不暴露快照内部可变保存模型。
- (NSArray<DKMediaSaveItem *> *)itemsForAction:(DKQuickMediaAction)action;
@end

#ifdef __cplusplus
extern "C" {
#endif
NSString *DKQuickMediaActionTitle(DKQuickMediaSnapshot * _Nullable snapshot, DKQuickMediaAction action);
BOOL DKQuickMediaActionAvailable(DKQuickMediaSnapshot * _Nullable snapshot, DKQuickMediaAction action);
#ifdef __cplusplus
}
#endif
NS_ASSUME_NONNULL_END
#endif
