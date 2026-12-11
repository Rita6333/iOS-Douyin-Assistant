#ifndef DKInsFauxLiquidGlassView_h
#define DKInsFauxLiquidGlassView_h

#import <UIKit/UIKit.h>

// DYins 1.1.1's five-layer faux material. Blur is supplied by its containing view.
@interface DKInsFauxLiquidGlassView : UIView
- (void)configureDark:(BOOL)dark clearStyle:(BOOL)clear cornerRadius:(CGFloat)radius highlight:(BOOL)highlight;
- (void)setPressed:(BOOL)pressed;
@end

#endif
