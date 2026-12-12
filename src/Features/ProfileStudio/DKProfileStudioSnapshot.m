#import "DKProfileStudioSnapshot.h"
#import "DKProfileStudioScope.h"
#include <math.h>

static CGRect DKPSSRect(UIView *view, UIView *parent) {
    return [view convertRect:view.bounds toView:parent];
}

static NSString *DKPSSText(UILabel *label) {
    return [(label.text ?: label.attributedText.string) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

// Only inspect visible native branches. A transparent presentation mask on a
// source cell is deliberately ignored so subsequent captures see the same data.
static NSArray<UIView *> *DKPSSTree(UIView *root, BOOL stopAtCells) {
    NSMutableArray<UIView *> *views = [NSMutableArray arrayWithObject:root];
    for (NSUInteger i = 0; i < views.count; i++) {
        UIView *view = views[i];
        if ((stopAtCells && view != root && [view isKindOfClass:UICollectionViewCell.class]) ||
            [view isKindOfClass:UILabel.class] || [view isKindOfClass:UIVisualEffectView.class]) continue;
        for (UIView *child in view.subviews) {
            if (child.hidden || child.alpha <= .01 || [NSStringFromClass(child.class) hasPrefix:@"DK"] ||
                !DKProfileStudioCanDescend(root, child)) continue;
            if (views.count >= 600) return nil;
            [views addObject:child];
        }
    }
    return views;
}

static BOOL DKPSSAccountText(NSString *text) {
    return [text hasPrefix:@"抖音号"] || [text hasPrefix:@"抖音ID"];
}

static BOOL DKPSSEditText(NSString *text) {
    return [text isEqualToString:@"编辑主页"] || [text isEqualToString:@"编辑资料"] || [text isEqualToString:@"编辑"];
}

static UIView *DKPSSEditTarget(UICollectionViewCell *cell) {
    UIView *fallback = nil;
    for (UIView *view in DKPSSTree(cell, NO)) {
        NSString *title = nil;
        if ([view isKindOfClass:UILabel.class]) title = DKPSSText((id)view);
        else if ([view isKindOfClass:UIButton.class]) title = ((UIButton *)view).currentTitle;
        if (!DKPSSEditText(title) && !DKPSSEditText(view.accessibilityLabel)) continue;
        for (UIView *node = view; node && node != cell.superview; node = node.superview) {
            if (!node.userInteractionEnabled) continue;
            if ([node isKindOfClass:UIControl.class] && ((UIControl *)node).enabled &&
                ((UIControl *)node).allControlEvents) return node;
            if (node.gestureRecognizers.count) return node;
        }
        // Some native shortcut cells forward selection via their collection.
        fallback = cell;
    }
    return fallback;
}

static UIView *DKPSSStatGroup(UILabel *title, UILabel *value, UIView *limit) {
    for (UIView *ancestor = title.superview; ancestor; ancestor = ancestor.superview) {
        if ([value isDescendantOfView:ancestor]) return ancestor;
        if (ancestor == limit) break;
    }
    return nil;
}

static UILabel *DKPSSStandaloneBio(UIView *cell) {
    NSString *name = NSStringFromClass(cell.class);
    if (![name hasPrefix:@"AWEProfileHeader"] || (![name containsString:@"Signature"] &&
        ![name containsString:@"Bio"] && ![name containsString:@"Introduction"] &&
        ![name containsString:@"Description"])) return nil;
    UILabel *text = nil;
    for (UIView *view in DKPSSTree(cell, NO)) {
        if ([view isKindOfClass:UIControl.class] || [view isKindOfClass:UIImageView.class]) return nil;
        if (![view isKindOfClass:UILabel.class] || !DKPSSText((id)view).length) continue;
        if (text) return nil;
        text = (id)view;
    }
    return text;
}

@implementation DKProfileStudioSnapshot
- (BOOL)captureAvatar:(UIView *)cell {
    NSArray<UIView *> *tree = DKPSSTree(cell, NO);
    CGFloat best = 0;
    for (UIView *view in tree) {
        if (![view isKindOfClass:UIImageView.class]) continue;
        CGFloat w = CGRectGetWidth(view.bounds), h = CGRectGetHeight(view.bounds);
        if (w < 40 || h < 40 || fabs(w - h) > w * .2) continue;
        // Prefer the round portrait inside a decorative story ring. The
        // image itself may arrive later, so never require image != nil.
        CGFloat score = w;
        if ([NSStringFromClass(view.class) containsString:@"Avatar"]) score += 100;
        if (view.layer.cornerRadius >= w * .4 || view.superview.layer.cornerRadius >= w * .4) score += 50;
        if (view.contentMode == UIViewContentModeScaleAspectFill) score += 30;
        if (score > best) { _avatar = (id)view; best = score; }
    }
    if (!_avatar) return NO;
    CGRect portrait = DKPSSRect(_avatar, cell);
    for (UIView *view in tree) {
        if (![view isKindOfClass:UIControl.class] || !view.userInteractionEnabled) continue;
        CGRect bounds = DKPSSRect(view, cell);
        if (CGRectGetWidth(bounds) < 12 || CGRectGetWidth(bounds) > CGRectGetWidth(portrait) * .6 ||
            CGRectGetMidX(bounds) <= CGRectGetMidX(portrait) || CGRectGetMidY(bounds) <= CGRectGetMidY(portrait) ||
            !CGRectIntersectsRect(bounds, portrait)) continue;
        _badge = view;
        break;
    }
    return YES;
}

- (BOOL)captureName:(UIView *)cell {
    NSArray<UIView *> *tree = DKPSSTree(cell, NO);
    UIView *line = nil;
    Class nameLine = NSClassFromString(@"AWEProfileHeaderNameLabelContainerView");
    for (UIView *view in tree) if ([view isKindOfClass:nameLine]) { line = view; break; }
    CGFloat best = 0;
    for (UIView *view in tree) {
        if (![view isKindOfClass:UILabel.class] || CGRectIsEmpty(view.bounds)) continue;
        UILabel *label = (id)view;
        NSString *text = DKPSSText(label);
        if (!text.length) continue;
        if (DKPSSAccountText(text)) { _account = label; continue; }
        if (DKPSSEditText(text)) continue;
        BOOL inName = line && [label isDescendantOfView:line];
        CGFloat score = label.font.pointSize + (inName ? 100 : 0);
        if (score > best || (score == best && CGRectGetMinY(DKPSSRect(label, cell)) < CGRectGetMinY(DKPSSRect(_name, cell)))) {
            best = score; _name = label;
        }
    }
    if (!_name) return NO;
    // A multiline biography can already belong to the native name block.
    for (UIView *view in tree) {
        if (![view isKindOfClass:UILabel.class] || view == _name || view == _account || CGRectIsEmpty(view.bounds)) continue;
        UILabel *label = (id)view;
        if (label.numberOfLines == 1 || !DKPSSText(label).length ||
            CGRectGetMinY(DKPSSRect(label, cell)) < CGRectGetMaxY(DKPSSRect(_account ?: _name, cell)) - 1) continue;
        if (CGRectGetHeight(label.bounds) >= label.font.lineHeight * 1.35) { _bio = label; break; }
    }
    return YES;
}

- (BOOL)captureStatistics:(NSArray<UIView *> *)cells header:(UIView *)header {
    NSArray<NSString *> *captions = @[@"获赞", @"互关", @"关注", @"粉丝"];
    NSMutableDictionary<NSString *, UILabel *> *titles = [NSMutableDictionary dictionary];
    NSMutableArray<UILabel *> *numbers = [NSMutableArray array];
    for (UIView *cell in cells) for (UIView *view in DKPSSTree(cell, NO)) {
        if (![view isKindOfClass:UILabel.class] || CGRectIsEmpty(view.bounds)) continue;
        UILabel *label = (id)view;
        NSString *text = DKPSSText(label);
        if (!text.length) continue;
        if ([captions containsObject:text]) {
            if (titles[text]) return NO;
            titles[text] = label;
        } else if ([text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location != NSNotFound ||
                   [text isEqualToString:@"-"] || [text isEqualToString:@"--"]) [numbers addObject:label];
    }
    if (titles.count != 4 || numbers.count < 4) return NO;
    _statTitles = [titles.allValues sortedArrayUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGFloat x = CGRectGetMidX(DKPSSRect(a, header)), y = CGRectGetMidX(DKPSSRect(b, header));
        return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
    }];
    NSMutableArray<UIView *> *groups = [NSMutableArray arrayWithCapacity:4];
    NSMutableArray<UILabel *> *values = [NSMutableArray arrayWithCapacity:4];
    for (UILabel *title in _statTitles) {
        UIView *owner = nil;
        for (UIView *cell in cells) if ([title isDescendantOfView:cell]) { owner = cell; break; }
        CGRect caption = DKPSSRect(title, header);
        UILabel *match = nil;
        CGFloat best = CGFLOAT_MAX;
        for (UILabel *number in numbers) {
            if (![number isDescendantOfView:owner]) continue;
            CGRect bounds = DKPSSRect(number, header);
            CGFloat distance = fabs(CGRectGetMidX(bounds) - CGRectGetMidX(caption));
            if (CGRectGetMidY(bounds) > CGRectGetMidY(caption) + 1 || distance > CGRectGetWidth(header.bounds) / 10) continue;
            if (distance < best) { match = number; best = distance; }
        }
        if (!match) return NO;
        UIView *group = DKPSSStatGroup(title, match, owner);
        if (!group) return NO;
        // Flat label pairs sometimes have a shared row parent. In this case
        // the caption's center is the safe hit point for that column.
        for (UILabel *other in _statTitles) {
            if (other != title && [other isDescendantOfView:group]) { group = title; break; }
        }
        [groups addObject:group]; [values addObject:match]; [numbers removeObjectIdenticalTo:match];
    }
    _statValues = [values copy]; _statGroups = [groups copy];
    return YES;
}

+ (instancetype)captureHeader:(UIView *)header {
    if (!NSThread.isMainThread || !header.window || !DKProfileStudioIsOwnHeader(header)) return nil;
    Class avatarClass = NSClassFromString(@"AWEProfileAvatarCollectionViewCellV2");
    Class nameClass = NSClassFromString(@"AWEProfileHeaderNameAreaSectionCell_New");
    Class statsClass = NSClassFromString(@"AWEProfileHeaderSocialStatisticCollectionViewCellV2");
    Class editClass = NSClassFromString(@"AWEProfileHeaderHomeShortcutCell");
    UICollectionViewCell *avatar = nil, *name = nil, *edit = nil;
    NSMutableArray<UIView *> *stats = [NSMutableArray array];
    NSMutableArray<UIView *> *otherCells = [NSMutableArray array];
    for (UIView *view in DKPSSTree(header, YES)) {
        if (![view isKindOfClass:UICollectionViewCell.class] || CGRectIsEmpty(view.bounds)) continue;
        if ([view isKindOfClass:avatarClass]) { if (avatar) return nil; avatar = (id)view; }
        else if ([view isKindOfClass:nameClass]) { if (name) return nil; name = (id)view; }
        else if ([view isKindOfClass:statsClass]) [stats addObject:view];
        else if ([view isKindOfClass:editClass]) { if (edit) return nil; edit = (id)view; }
        else [otherCells addObject:view];
    }
    if (!avatar || !name || !stats.count || stats.count > 4) return nil;
    DKProfileStudioSnapshot *result = [self new];
    if (![result captureAvatar:avatar] || ![result captureName:name] || ![result captureStatistics:stats header:header]) return nil;
    NSMutableArray<UIView *> *sources = [NSMutableArray arrayWithObjects:avatar, name, nil];
    [sources addObjectsFromArray:stats];
    if (edit) {
        result->_editTarget = DKPSSEditTarget(edit);
        if ([result.editTarget isKindOfClass:UIControl.class]) result->_edit = (id)result.editTarget;
        if (result.editTarget) [sources addObject:edit];
        else [otherCells addObject:edit];
    }
    CGRect region = CGRectNull;
    for (UIView *source in sources) region = CGRectUnion(region, DKPSSRect(source, header));
    if (CGRectIsEmpty(region) || !isfinite(region.size.height)) return nil;
    // The renderer spans the entire header width, including any margins
    // between the shortcut and the statistics row.
    region.origin.x = CGRectGetMinX(header.bounds);
    region.size.width = CGRectGetWidth(header.bounds);
    UIView *bioCell = nil;
    if (!result.bio) for (UIView *cell in otherCells) {
        CGRect rect = DKPSSRect(cell, header);
        CGFloat gap = CGRectGetMinY(rect) - CGRectGetMaxY(region);
        if (gap < -1 || gap > 16 || CGRectGetHeight(rect) > 80) continue;
        UILabel *bio = DKPSSStandaloneBio(cell);
        if (!bio) continue;
        CGRect extended = CGRectUnion(region, rect);
        BOOL separate = YES;
        for (UIView *other in otherCells)
            if (other != cell && CGRectIntersectsRect(CGRectInset(extended, 1, 1), DKPSSRect(other, header))) { separate = NO; break; }
        if (!separate) continue;
        result->_bio = bio; bioCell = cell; [sources addObject:cell]; break;
    }
    for (UIView *cell in otherCells) {
        if (cell == bioCell) continue;
        CGRect rect = DKPSSRect(cell, header);
        if (CGRectIntersectsRect(CGRectInset(region, 1, 1), rect)) return nil;
    }
    result->_sources = [sources copy];
    return result;
}
@end
