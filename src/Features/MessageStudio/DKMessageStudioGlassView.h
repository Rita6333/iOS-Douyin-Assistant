#ifndef DKMessageStudioGlassView_h
#define DKMessageStudioGlassView_h

#import <UIKit/UIKit.h>

// Message-page material: native Clear/Regular glass on iOS 26, with the
// existing five-layer material retained on earlier systems.
@interface DKMessageStudioGlassView : UIView
@property(nonatomic, weak) UIView *flexSourceView;
@property(nonatomic, readonly) UIVisualEffectView *effectView;
@property(nonatomic, readonly) UIView *contentView;
- (void)configureDark:(BOOL)dark clearStyle:(BOOL)clear cornerRadius:(CGFloat)radius highlight:(BOOL)highlight;
- (void)setPressed:(BOOL)pressed;
@end

#endif
