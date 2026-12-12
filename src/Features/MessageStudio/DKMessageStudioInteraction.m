#import "DKMessageStudioInteraction.h"
#import "DKMessageStudio.h"
#import "DKMessageStudioGlassView.h"
#import "DKMessageStudioRowPolicy.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"

static BOOL DKStudioInteractionTitle(UILabel *label) {
    NSString *text = label.text ?: label.attributedText.string;
    return [text isEqualToString:@"互动消息"] || [text isEqualToString:@"互动信息"];
}

static BOOL DKStudioInteractionVisible(UIView *view) {
    return view && !view.hidden && view.alpha > .01 && DKAdjustFadeFactor(view) > .01;
}

// Look for a row title, never a substring in a message preview. Each search
// stays inside the native cell or the message page's non-table chrome.
static UILabel *DKStudioInteractionFindTitle(UIView *view, UIView *row, NSUInteger *budget) {
    if (!*budget) return nil;
    (*budget)--;
    if (!DKStudioInteractionVisible(view) || [view isKindOfClass:DKMessageStudioHeaderView.class] ||
        [view isKindOfClass:DKMessageStudioGlassView.class] || [view isKindOfClass:UIVisualEffectView.class] ||
        [view isKindOfClass:UIImageView.class] || [view isKindOfClass:UIScrollView.class] ||
        [view isKindOfClass:UITableViewCell.class] || [view isKindOfClass:UICollectionViewCell.class]) return nil;
    if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        if (!DKStudioInteractionTitle(label)) return nil;
        if (row) {
            CGRect rect = [label convertRect:label.bounds toView:row];
            if (CGRectIsEmpty(rect) || !CGRectIntersectsRect(rect,row.bounds) ||
                CGRectGetMidY(rect) > CGRectGetMidY(row.bounds) + 1) return nil;
        }
        return label;
    }
    for (UIView *child in view.subviews) {
        if (!*budget) break;
        UILabel *match = DKStudioInteractionFindTitle(child, row, budget);
        if (match) return match;
    }
    return nil;
}

static UIView *DKStudioInteractionContainer(UILabel *title, UIView *limit, CGFloat width) {
    UIView *candidate = nil;
    for (UIView *view = title.superview; view; view = view.superview) {
        if ([view isKindOfClass:UIScrollView.class] || !DKStudioInteractionVisible(view)) break;
        if (DKMessageStudioEntrySize(view.bounds.size.width,view.bounds.size.height,width)) {
            candidate = view;
            if ([view isKindOfClass:UIControl.class] || view.gestureRecognizers.count) break;
        }
        if (view == limit || view.bounds.size.height > 128) break;
    }
    return candidate;
}

@interface DKMessageStudioInteraction ()
@property(nonatomic, weak) UITableViewCell *row;
@property(nonatomic, weak) UIView *entry;
@property(nonatomic, weak) UILabel *title;
@property(nonatomic, strong) DKMessageStudioGlassView *glass;
@end

@implementation DKMessageStudioInteraction
- (BOOL)enabled { return DKPrefDisplayMode(DKKeyMessageInteractionMode) == DKDisplayModeShow; }
+ (BOOL)hasInteractionTitleInCell:(UITableViewCell *)cell {
    NSUInteger budget = 48;
    return DKStudioInteractionFindTitle(cell.contentView, cell.contentView, &budget) != nil;
}
- (void)mountIn:(UIView *)content source:(UIView *)source dark:(BOOL)dark clearStyle:(BOOL)clear {
    if (!self.glass) {
        self.glass = [DKMessageStudioGlassView new];
        self.glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }
    if (self.glass.superview != content) {
        self.glass.flexSourceView = source;
        [content insertSubview:self.glass atIndex:0];
    }
    [self.glass configureDark:dark clearStyle:clear cornerRadius:20 highlight:YES];
    [self layoutIn:content];
}
- (void)layoutIn:(UIView *)content {
    CGRect frame = CGRectInset(content.bounds, 12, 2);
    if (CGRectIsEmpty(frame)) frame = CGRectZero;
    if (!CGRectEqualToRect(self.glass.frame,frame)) self.glass.frame = frame;
}
- (void)attachRow:(UITableViewCell *)cell dark:(BOOL)dark clearStyle:(BOOL)clear {
    self.row = cell;
    [self mountIn:cell.contentView source:cell dark:dark clearStyle:clear];
}
- (void)layoutRow:(UITableViewCell *)cell {
    if (self.row == cell) [self layoutIn:cell.contentView];
}
- (void)releaseRow:(UITableViewCell *)cell {
    if (self.row != cell) return;
    self.row = nil;
    [self.glass removeFromSuperview];
}
- (UIView *)refreshEntryInHost:(UIView *)host table:(UITableView *)table nativeHeader:(UIView *)header
                        dark:(BOOL)dark clearStyle:(BOOL)clear {
    if (!self.enabled) { [self detach]; return nil; }
    if (self.row && [self.row isDescendantOfView:table]) return nil;
    self.row = nil;
    if (!host) host = table;
    CGFloat width = table.bounds.size.width;
    UIView *entry = self.entry;
    if (![entry isDescendantOfView:host] || ![self.title isDescendantOfView:entry] ||
        !DKStudioInteractionVisible(self.title) || !DKStudioInteractionTitle(self.title) ||
        !DKMessageStudioEntrySize(entry.bounds.size.width,entry.bounds.size.height,width)) {
        NSUInteger budget = 160;
        UIView *body = [header isKindOfClass:UITableViewCell.class] ? ((UITableViewCell *)header).contentView : header;
        UILabel *title = DKStudioInteractionFindTitle(body,nil,&budget);
        // Some versions mount this entry outside the table or in a section header.
        if (!title) {
            for (UIView *view in table.subviews) {
                if ([view isKindOfClass:UITableViewCell.class] || view == table.tableHeaderView ||
                    (![view isKindOfClass:UITableViewHeaderFooterView.class] &&
                     !DKMessageStudioEntrySize(view.bounds.size.width,view.bounds.size.height,width))) continue;
                title = DKStudioInteractionFindTitle(view,nil,&budget);
                if (title) break;
            }
        }
        if (!title) title = DKStudioInteractionFindTitle(host,nil,&budget);
        entry = DKStudioInteractionContainer(title,host,width);
        self.title = title;
        self.entry = entry;
    }
    if (!DKStudioInteractionVisible(entry) || ![entry isDescendantOfView:host]) {
        [self.glass removeFromSuperview]; return nil;
    }
    [self mountIn:entry source:entry dark:dark clearStyle:clear];
    return entry;
}
- (void)detach {
    [self.glass removeFromSuperview];
    self.row = nil; self.entry = nil; self.title = nil;
}
@end
