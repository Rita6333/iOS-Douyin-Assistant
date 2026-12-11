#ifndef DKInsGlassView_h
#define DKInsGlassView_h

#import <UIKit/UIKit.h>

// DYins material adapter. The page retains its own content and touch handling.
@interface DKInsGlassView : UIView
@property(nonatomic, weak) UIView *flexSourceView;
@property(nonatomic, readonly) UIVisualEffectView *effectView;
@property(nonatomic, readonly) UIView *contentView;
- (void)configureDark:(BOOL)dark clearStyle:(BOOL)clear cornerRadius:(CGFloat)radius highlight:(BOOL)highlight;
- (void)setPressed:(BOOL)pressed;
@end

#endif
