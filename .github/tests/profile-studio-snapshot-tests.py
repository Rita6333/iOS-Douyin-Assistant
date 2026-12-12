#!/usr/bin/env python3
"""Exercise the native profile binding with Foundation/CoreGraphics view doubles."""
import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

SOURCE = Path(__file__).resolve().parents[2] / 'src/Features/ProfileStudio/DKProfileStudioSnapshot'

PREAMBLE = r'''
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <assert.h>

enum { UIViewContentModeScaleAspectFill = 2 };
@interface UIView : NSObject
@property(nonatomic, weak) UIView *superview;
@property(nonatomic, strong) NSMutableArray<UIView *> *subviews;
@property(nonatomic, strong) id window;
@property(nonatomic, copy) NSString *accessibilityLabel;
@property(nonatomic, copy) NSArray *gestureRecognizers;
@property(nonatomic) CGRect frame, bounds;
@property(nonatomic) BOOL hidden, userInteractionEnabled;
@property(nonatomic) NSInteger contentMode;
@property(nonatomic) CGFloat alpha, cornerRadius;
@property(nonatomic, readonly) UIView *layer;
@end
@implementation UIView
- (UIView *)layer { return self; }
- (BOOL)isDescendantOfView:(UIView *)other {
    for (UIView *node=self; node; node=node.superview) if (node==other) return YES;
    return NO;
}
- (CGRect)convertRect:(CGRect)rect toView:(UIView *)other {
    for (UIView *node=self; node && node!=other; node=node.superview)
        rect = CGRectOffset(rect,node.frame.origin.x,node.frame.origin.y);
    return rect;
}
@end
@interface UILabel : UIView
@property(nonatomic, copy) NSString *text;
@property(nonatomic, strong) NSAttributedString *attributedText;
@property(nonatomic) NSInteger numberOfLines;
@property(nonatomic) CGFloat pointSize, lineHeight;
@property(nonatomic, readonly) UILabel *font;
@end
@implementation UILabel
- (UILabel *)font { return self; }
@end
@interface UIControl : UIView
@property(nonatomic) BOOL enabled;
@property(nonatomic) NSUInteger allControlEvents;
@end
@implementation UIControl @end
@interface UIButton : UIControl
@property(nonatomic, copy) NSString *currentTitle;
@end
@implementation UIButton @end
@interface UIImageView : UIView
@property(nonatomic, strong) id image;
@end
@implementation UIImageView @end
#define DEFINE_VIEW(cls, base) @interface cls : base @end @implementation cls @end
DEFINE_VIEW(UIVisualEffectView,UIView)
DEFINE_VIEW(UICollectionViewCell,UIView)
DEFINE_VIEW(AWEProfileAvatarCollectionViewCellV2,UICollectionViewCell)
DEFINE_VIEW(AWEProfileHeaderNameAreaSectionCell_New,UICollectionViewCell)
DEFINE_VIEW(AWEProfileHeaderSocialStatisticCollectionViewCellV2,UICollectionViewCell)
DEFINE_VIEW(AWEProfileHeaderHomeShortcutCell,UICollectionViewCell)
DEFINE_VIEW(AWEProfileHeaderSignatureCell,UICollectionViewCell)
DEFINE_VIEW(AWEProfileHeaderNameLabelContainerView,UIView)
DEFINE_VIEW(DKProfileStudioIdentityView,UIView)
static BOOL mine = YES;
static BOOL DKProfileStudioIsOwnHeader(UIView *header) { return mine; }
static BOOL DKProfileStudioCanDescend(UIView *root, UIView *child) { return YES; }
'''

RUNNER = r'''
static id View(Class cls, UIView *parent, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    UIView *v = [cls new]; v.subviews = [NSMutableArray array]; v.alpha=1; v.userInteractionEnabled=YES;
    v.frame=CGRectMake(x,y,w,h); v.bounds=CGRectMake(0,0,w,h);
    v.superview=parent; [parent.subviews addObject:v]; return v;
}
static UILabel *Label(UIView *parent, NSString *text, CGFloat y) {
    UILabel *v=View(UILabel.class,parent,0,y,60,18);
    v.text=text; v.numberOfLines=1; v.pointSize=15; v.lineHeight=18; return v;
}
int main(void) {
    @autoreleasepool {
        UIView *header=View(UIView.class,nil,0,0,393,498); header.window=[NSObject new];
        UIView *avatar=View(AWEProfileAvatarCollectionViewCellV2.class,header,0,95,130,120);
        UIImageView *image=View(UIImageView.class,avatar,14,10,100,100);
        UIView *name=View(AWEProfileHeaderNameAreaSectionCell_New.class,header,130,95,260,120);
        UILabel *nick=Label(View(AWEProfileHeaderNameLabelContainerView.class,name,0,0,210,30),@"雨",0);
        UILabel *account=Label(name,@"抖音号：123",40);
        Label(name,@"音乐人",22);
        UIView *stats=View(AWEProfileHeaderSocialStatisticCollectionViewCellV2.class,header,0,230,280,60);
        NSArray *captions=@[@"获赞",@"互关",@"关注",@"粉丝"];
        for (NSInteger i=3;i>=0;i--) {
            UIView *group=View(UIView.class,stats,i*70,0,70,54);
            Label(group,captions[i],24); Label(group,@(i+10).stringValue,0);
        }
        UIView *edit=View(AWEProfileHeaderHomeShortcutCell.class,header,280,230,100,60);
        UIView *target=View(UIView.class,edit,0,0,90,48);
        target.gestureRecognizers=@[[NSObject new]]; Label(target,@"编辑主页",0);
        UIView *overlay=View(DKProfileStudioIdentityView.class,header,0,0,390,300);
        View(AWEProfileAvatarCollectionViewCellV2.class,overlay,0,0,120,120);
        UIView *other=View(UICollectionViewCell.class,header,0,300,390,30);
        DKProfileStudioSnapshot *s=[DKProfileStudioSnapshot captureHeader:header];
        assert(s.avatar == image && !s.avatar.image && !s.badge && s.name == nick && s.account == account);
        assert(!s.edit && s.editTarget == target && s.sources.count == 4 && ![s.sources containsObject:other]);
        assert(s.statGroups.count == 4);
        for (NSUInteger i=0;i<4;i++) {
            assert([s.statTitles[i].text isEqual:captions[i]]);
            assert([s.statValues[i].text isEqual:@(i+10).stringValue]);
            assert([s.statTitles[i] isDescendantOfView:s.statGroups[i]]);
        }
        image.image=[NSObject new];
        UIControl *badge=View(UIButton.class,avatar,84,80,30,30);
        assert([DKProfileStudioSnapshot captureHeader:header].badge == badge && s.avatar.image == image.image);
        other.frame=CGRectMake(0,225,390,30);
        assert(![DKProfileStudioSnapshot captureHeader:header]);
        other.hidden=YES;
        assert([DKProfileStudioSnapshot captureHeader:header]);
        UIView *signature=View(AWEProfileHeaderSignatureCell.class,header,0,296,390,40);
        UILabel *bio=Label(signature,@"个人简介",0);
        assert([DKProfileStudioSnapshot captureHeader:header].bio == bio);
        Label(signature,@"其他内容",20);
        s=[DKProfileStudioSnapshot captureHeader:header];
        assert(s && !s.bio && ![s.sources containsObject:signature]);
        mine=NO;
        assert(![DKProfileStudioSnapshot captureHeader:header]);
    }
    return 0;
}
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--emit-only', type=Path)
    args = parser.parse_args()
    blocks = [SOURCE.with_suffix(ext).read_text(encoding='utf-8') for ext in ['.h', '.m']]
    source = PREAMBLE + '\n'.join(line for block in blocks for line in block.splitlines()
                                  if not line.startswith('#import')) + RUNNER
    if args.emit_only:
        args.emit_only.write_text(source, encoding='utf-8')
        return
    if sys.platform != 'darwin':
        parser.error('runtime execution requires macOS; use --emit-only PATH for syntax checks')
    with tempfile.TemporaryDirectory(prefix='profile-snapshot-') as directory:
        path = Path(directory)
        fixture, exe = path / 'fixture.m', path / 'fixture'
        fixture.write_text(source, encoding='utf-8')
        subprocess.run(['clang', '-fobjc-arc', '-fblocks', '-framework', 'Foundation', '-framework',
                        'CoreGraphics', str(fixture), '-o', str(exe)], check=True)
        subprocess.run([str(exe)], check=True)


if __name__ == '__main__':
    main()
