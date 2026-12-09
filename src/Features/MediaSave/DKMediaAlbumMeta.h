#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

NSString * _Nullable DKMediaBuildAlbumDescription(id _Nullable aweme);
void DKMediaLibrarySetPendingAlbumDescription(NSString * _Nullable desc);
NSString * _Nullable DKMediaLibraryConsumePendingAlbumDescription(void);
NSData * _Nullable DKMediaEmbedDescriptionInImageData(NSData *data, NSString * _Nullable uti, NSString *description);
void DKMediaExportVideoWithDescription(NSURL *sourceURL, NSString *description, void (^completion)(NSURL * _Nullable tempURL));

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
