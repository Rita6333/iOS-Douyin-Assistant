#import "DKMessageStudio.h"
#import "DKMessageStudioDatePolicy.h"
#import "DY778Avatar.h"
#import "DY778Core.h"
#import <QuartzCore/QuartzCore.h>
#import <ImageIO/ImageIO.h>

static UIColor *DKStudioColor(CGFloat red, CGFloat green, CGFloat blue) { return [UIColor colorWithRed:red green:green blue:blue alpha:1]; }
static NSString *DKStudioString(id value, NSString *fallback) { return [value isKindOfClass:NSString.class] && [value length] ? value : fallback; }
static UIColor *DKStudioInk(void) { return UIColor.labelColor; }

@interface DKStudioGradientView : UIView
@property(nonatomic) BOOL card;
@property(nonatomic) BOOL active;
- (void)updatePalette;
@end
@implementation DKStudioGradientView
+ (Class)layerClass { return CAGradientLayer.class; }
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) { _active = YES; self.userInteractionEnabled = NO; [self updatePalette]; }
    return self;
}
- (void)setCard:(BOOL)card { _card = card; [self updatePalette]; }
- (void)setActive:(BOOL)active { _active = active; [self updatePalette]; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self updatePalette]; }
- (void)updatePalette {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    NSArray *colors;
    if (!self.active) { UIColor *surface = [(self.card ? UIColor.secondarySystemGroupedBackgroundColor : UIColor.systemBackgroundColor) resolvedColorWithTraitCollection:self.traitCollection]; colors = @[(id)surface.CGColor,(id)surface.CGColor]; }
    else if (dark) colors = self.card ? @[(id)DKStudioColor(.18,.17,.25).CGColor,(id)DKStudioColor(.13,.19,.27).CGColor] :
        @[(id)DKStudioColor(.10,.11,.17).CGColor,(id)DKStudioColor(.08,.12,.18).CGColor,(id)DKStudioColor(.11,.09,.14).CGColor];
    else colors = self.card ? @[(id)DKStudioColor(1,.95,.97).CGColor,(id)DKStudioColor(.91,.95,1).CGColor] :
        @[(id)DKStudioColor(.94,.97,1).CGColor,(id)DKStudioColor(.98,.95,1).CGColor,(id)DKStudioColor(1,.94,.96).CGColor];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    CAGradientLayer *gradient = (CAGradientLayer *)self.layer; gradient.colors = colors;
    gradient.startPoint = CGPointMake(0, 0); gradient.endPoint = CGPointMake(1, 1); [CATransaction commit];
}
@end
@interface DKStudioBackgroundView : DKStudioGradientView @end
@implementation DKStudioBackgroundView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(configChanged) name:DKMessageStudioChangedNotification object:nil];
        [self configChanged];
    } return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)configChanged {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self configChanged]; }); return; }
    id gradient = DKMessageStudioConfig()[@"gradient"]; self.active = !gradient || [gradient boolValue];
}
@end
UIView *DKMessageStudioMakeBackgroundView(void) {
    return [DKStudioBackgroundView new];
}

@interface DKStudioAvatarView : UIView
@property(nonatomic, strong) UIImageView *image;
@property(nonatomic, copy) NSString *binding;
@property(nonatomic, copy) NSString *source;
@property(nonatomic) NSUInteger generation;
- (void)load:(NSString *)source identity:(NSString *)identity currentAccount:(BOOL)current;
@end
@implementation DKStudioAvatarView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
        self.layer.borderWidth = 2.5; self.layer.borderColor = DKStudioColor(.94,.71,.81).CGColor;
        self.layer.shadowColor = DKStudioColor(.56,.55,.72).CGColor; self.layer.shadowOpacity = .12; self.layer.shadowRadius = 6; self.layer.shadowOffset = CGSizeMake(0, 3);
        _image = [UIImageView new]; _image.contentMode = UIViewContentModeScaleAspectFill; _image.clipsToBounds = YES;
        _image.tintColor = UIColor.tertiaryLabelColor; [self addSubview:_image]; self.isAccessibilityElement = YES;
    } return self;
}
- (void)layoutSubviews { [super layoutSubviews]; self.layer.cornerRadius = MIN(self.bounds.size.width,self.bounds.size.height)/2;
    self.image.frame = CGRectInset(self.bounds, 5, 5); self.image.layer.cornerRadius = MIN(self.image.bounds.size.width,self.image.bounds.size.height)/2; }
- (void)load:(NSString *)source identity:(NSString *)identity currentAccount:(BOOL)current {
    source = [source isKindOfClass:NSString.class] ? source : @"";
    NSString *binding = [NSString stringWithFormat:@"%@|%@|%d",identity ?: @"",source,current];
    if ([self.binding isEqual:binding]) return;
    self.binding = binding; self.source = source; NSUInteger generation = ++self.generation;
    // Replace the image view so a prior remote/current-account loader cannot overwrite a local selection.
    UIImageView *image = [UIImageView new]; image.contentMode = UIViewContentModeScaleAspectFill; image.clipsToBounds = YES;
    image.tintColor = UIColor.tertiaryLabelColor; image.image = [UIImage systemImageNamed:@"person.crop.circle.fill"];
    [self.image removeFromSuperview]; self.image = image; [self addSubview:image]; [self setNeedsLayout];
    if (!source.length) { if (current) DY778LoadCurrentAccountAvatar(image); return; }
    NSURL *url = [NSURL URLWithString:source];
    if ([@[@"http",@"https"] containsObject:url.scheme.lowercaseString]) { DY778LoadAvatar(image,source,binding); return; }
    NSString *path = url.isFileURL ? url.path : source.isAbsolutePath ? source : nil; if (!path.length) return;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
        if ([attributes fileSize] > 12 * 1024 * 1024) return;
        NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil]; if (!data.length || data.length > 12 * 1024 * 1024) return;
        CGImageSourceRef decoder = CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);
        CGImageRef thumbnail = decoder ? CGImageSourceCreateThumbnailAtIndex(decoder,0,(__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
            (id)kCGImageSourceCreateThumbnailWithTransform:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@320}) : NULL;
        UIImage *result = thumbnail ? [UIImage imageWithCGImage:thumbnail] : nil;
        if (thumbnail) CGImageRelease(thumbnail); if (decoder) CFRelease(decoder);
        dispatch_async(dispatch_get_main_queue(), ^{ if (weakSelf.generation == generation && weakSelf.image == image && result) image.image = result; });
    });
}
@end

@interface DKStudioPill : UIButton
@property(nonatomic, strong) UILabel *caption;
- (void)setCaption:(NSString *)caption selected:(BOOL)selected available:(BOOL)available;
@end
@implementation DKStudioPill
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.layer.cornerCurve = kCACornerCurveContinuous; self.layer.cornerRadius = 17;
        _caption = [UILabel new]; _caption.textAlignment = NSTextAlignmentCenter; _caption.numberOfLines = 1;
        _caption.adjustsFontForContentSizeCategory = YES; _caption.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        _caption.userInteractionEnabled = NO; [self addSubview:_caption];
    } return self;
}
- (void)layoutSubviews { [super layoutSubviews]; self.caption.frame = CGRectInset(self.bounds,10,5); }
- (void)setCaption:(NSString *)caption selected:(BOOL)selected available:(BOOL)available {
    self.caption.text = caption; self.enabled = available; self.selected = selected;
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    self.backgroundColor = selected ? (dark ? DKStudioColor(.32,.25,.39) : DKStudioColor(.97,.85,.91)) : UIColor.secondarySystemGroupedBackgroundColor;
    self.caption.textColor = available ? DKStudioInk() : UIColor.tertiaryLabelColor;
    self.accessibilityLabel = caption; self.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0) | (!available ? UIAccessibilityTraitNotEnabled : 0);
}
@end

@interface DKMessageStudioHeaderView ()
@property(nonatomic, copy) NSDictionary *config;
@property(nonatomic, strong) UILabel *heading;
@property(nonatomic, strong) UILabel *subheading;
@property(nonatomic, strong) UIButton *settings;
@property(nonatomic, strong) UIScrollView *friendScroll;
@property(nonatomic, copy) NSArray<UIView *> *friendTiles;
@property(nonatomic, strong) DKStudioGradientView *anniversary;
@property(nonatomic, strong) DKStudioAvatarView *selfAvatarView;
@property(nonatomic, strong) DKStudioAvatarView *peerAvatarView;
@property(nonatomic, strong) UILabel *selfLabel;
@property(nonatomic, strong) UILabel *peerLabel;
@property(nonatomic, strong) UILabel *heart;
@property(nonatomic, strong) UILabel *badge;
@property(nonatomic, strong) UILabel *day;
@property(nonatomic, strong) UILabel *start;
@property(nonatomic, strong) UIButton *anniversaryHit;
@property(nonatomic, strong) UIView *meeting;
@property(nonatomic, strong) UIImageView *meetingIcon;
@property(nonatomic, strong) UILabel *meetingTitle;
@property(nonatomic, strong) UILabel *meetingSubtitle;
@property(nonatomic, strong) UIButton *meetingHit;
@property(nonatomic, strong) UIScrollView *filterScroll;
@property(nonatomic, strong) NSArray<DKStudioPill *> *pills;
@property(nonatomic, strong) UILabel *filterHelp;
@property(nonatomic, copy) NSArray<NSNumber *> *counts;
@property(nonatomic) BOOL compatible;
@property(nonatomic) NSUInteger availableFilters;
@property(nonatomic) NSInteger filter;
@end

static UILabel *DKStudioLabel(UIFontTextStyle style, UIColor *color) {
    UILabel *label = [UILabel new]; label.font = [UIFont preferredFontForTextStyle:style]; label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color; label.numberOfLines = 0; return label;
}
@implementation DKMessageStudioHeaderView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor; _friends = @[]; _counts = @[];
        _heading = DKStudioLabel(UIFontTextStyleLargeTitle,DKStudioInk()); _heading.text = @"消息"; [self addSubview:_heading];
        _subheading = DKStudioLabel(UIFontTextStyleSubheadline,UIColor.secondaryLabelColor); _subheading.text = @"把在意的人，放在身边"; [self addSubview:_subheading];
        _settings = [UIButton buttonWithType:UIButtonTypeSystem]; [_settings setImage:[UIImage systemImageNamed:@"gearshape"] forState:UIControlStateNormal];
        _settings.tintColor = DKStudioInk(); _settings.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor; _settings.layer.cornerRadius = 22;
        _settings.accessibilityLabel = @"消息页样式设置"; [_settings addTarget:self action:@selector(settingsTap) forControlEvents:UIControlEventTouchUpInside]; [self addSubview:_settings];
        _friendScroll = [UIScrollView new]; _friendScroll.showsHorizontalScrollIndicator = NO; [self addSubview:_friendScroll];
        _anniversary = [DKStudioGradientView new]; _anniversary.card = YES; _anniversary.userInteractionEnabled = YES;
        _anniversary.layer.cornerRadius = 26; _anniversary.layer.cornerCurve = kCACornerCurveContinuous; _anniversary.clipsToBounds = YES;
        _anniversary.layer.borderWidth = .5; _anniversary.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:.2].CGColor; [self addSubview:_anniversary];
        _selfAvatarView = [DKStudioAvatarView new]; _peerAvatarView = [DKStudioAvatarView new]; _peerAvatarView.layer.borderColor = DKStudioColor(.66,.79,.96).CGColor;
        [_anniversary addSubview:_selfAvatarView]; [_anniversary addSubview:_peerAvatarView];
        _selfLabel = DKStudioLabel(UIFontTextStyleSubheadline,DKStudioInk()); _peerLabel = DKStudioLabel(UIFontTextStyleSubheadline,DKStudioInk());
        _selfLabel.textAlignment = _peerLabel.textAlignment = NSTextAlignmentCenter; [_anniversary addSubview:_selfLabel]; [_anniversary addSubview:_peerLabel];
        _heart = DKStudioLabel(UIFontTextStyleTitle2,DKStudioColor(.83,.42,.57)); _heart.text = @"♡"; _heart.textAlignment = NSTextAlignmentCenter; _heart.isAccessibilityElement = NO; [_anniversary addSubview:_heart];
        _badge = DKStudioLabel(UIFontTextStyleCaption1,DKStudioInk()); _badge.textAlignment = NSTextAlignmentCenter; _badge.layer.cornerRadius = 12; _badge.clipsToBounds = YES; [_anniversary addSubview:_badge];
        _day = DKStudioLabel(UIFontTextStyleLargeTitle,DKStudioInk()); _day.textAlignment = NSTextAlignmentCenter; [_anniversary addSubview:_day];
        _start = DKStudioLabel(UIFontTextStyleCaption1,UIColor.secondaryLabelColor); _start.textAlignment = NSTextAlignmentCenter; [_anniversary addSubview:_start];
        _anniversaryHit = [UIButton buttonWithType:UIButtonTypeCustom]; [_anniversaryHit addTarget:self action:@selector(settingsTap) forControlEvents:UIControlEventTouchUpInside]; [_anniversary addSubview:_anniversaryHit];
        _anniversary.accessibilityElements = @[_anniversaryHit];
        _meeting = [UIView new]; _meeting.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor; _meeting.layer.cornerRadius = 20; _meeting.layer.cornerCurve = kCACornerCurveContinuous; [self addSubview:_meeting];
        _meetingIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"calendar.badge.clock"]]; _meetingIcon.tintColor = DKStudioColor(.68,.47,.68); _meetingIcon.contentMode = UIViewContentModeScaleAspectFit; [_meeting addSubview:_meetingIcon];
        _meetingTitle = DKStudioLabel(UIFontTextStyleSubheadline,DKStudioInk()); _meetingTitle.text = @"下次见面"; [_meeting addSubview:_meetingTitle];
        _meetingSubtitle = DKStudioLabel(UIFontTextStyleFootnote,UIColor.secondaryLabelColor); [_meeting addSubview:_meetingSubtitle];
        _meetingHit = [UIButton buttonWithType:UIButtonTypeCustom]; [_meetingHit addTarget:self action:@selector(settingsTap) forControlEvents:UIControlEventTouchUpInside]; [_meeting addSubview:_meetingHit];
        _meeting.accessibilityElements = @[_meetingHit];
        _filterScroll = [UIScrollView new]; _filterScroll.showsHorizontalScrollIndicator = NO; [self addSubview:_filterScroll];
        NSMutableArray *pills = [NSMutableArray array]; for (NSInteger index = 0; index < 4; index++) {
            DKStudioPill *pill = [DKStudioPill new]; pill.tag = index; [pill addTarget:self action:@selector(filterTap:) forControlEvents:UIControlEventTouchUpInside]; [_filterScroll addSubview:pill]; [pills addObject:pill];
        } _pills = pills;
        _filterHelp = DKStudioLabel(UIFontTextStyleCaption1,UIColor.secondaryLabelColor); [self addSubview:_filterHelp];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(contentSizeChanged) name:UIContentSizeCategoryDidChangeNotification object:nil];
        [self applyConfig:@{}];
    } return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)contentSizeChanged { [self setNeedsLayout]; [self invalidateIntrinsicContentSize]; }
- (void)settingsTap { if (self.openSettings) self.openSettings(); }
- (void)filterTap:(DKStudioPill *)button { [self setFilter:button.tag]; if (self.filterChanged) self.filterChanged(self.filter); }
- (void)setFilter:(NSInteger)filter {
    NSInteger next = filter >= 0 && filter <= 3 && (filter == 0 || (self.availableFilters & (1u << filter))) ? filter : 0;
    if (_filter == next) return; _filter = next; [self updatePills];
}
- (void)setCounts:(NSArray<NSNumber *> *)counts compatible:(BOOL)compatible {
    [self setCounts:counts availableFilters:compatible ? 15 : 1];
}
- (void)setCounts:(NSArray<NSNumber *> *)counts availableFilters:(NSUInteger)available {
    if ([self.counts isEqual:counts] && self.availableFilters == (available | 1u)) return;
    _counts = [counts isKindOfClass:NSArray.class] ? [counts copy] : @[]; _availableFilters = available | 1u; _compatible = available == 15;
    if (!(_availableFilters & (1u << _filter))) _filter = 0; [self updatePills]; [self setNeedsLayout];
}
- (void)updatePills {
    NSArray *titles = @[@"全部",@"未读",@"置顶",@"群聊"];
    for (NSUInteger index = 0; index < self.pills.count; index++) {
        id count = index < self.counts.count ? self.counts[index] : nil;
        NSString *number = [count isKindOfClass:NSNumber.class] ? ([count longLongValue] > 999 ? @"999+" : @(MAX(0,[count longLongValue])).stringValue) : @"";
        BOOL available = (self.availableFilters & (1u << index)) != 0;
        NSString *title = available && number.length ? [NSString stringWithFormat:@"%@  %@",titles[index],number] : titles[index];
        [self.pills[index] setCaption:title selected:index == (NSUInteger)self.filter available:available];
    }
    if ((self.availableFilters & 14) == 0) self.filterHelp.text = @"当前版本暂不支持分类筛选，仍显示全部原生会话";
    else if (self.availableFilters != 15) self.filterHelp.text = @"部分分类暂不可用；未核对的原生条目会保留显示";
    else self.filterHelp.text = @"筛选保留原生会话，未核对的条目继续显示";
}
- (void)setFriends:(NSArray<NSDictionary *> *)friends {
    _friends = [friends isKindOfClass:NSArray.class] ? [friends copy] : @[];
    for (UIView *view in self.friendTiles) [view removeFromSuperview];
    NSMutableArray *tiles = [NSMutableArray array];
    for (id person in _friends) {
        if (![person isKindOfClass:NSDictionary.class]) continue;
        UIView *tile = [UIView new]; tile.userInteractionEnabled = NO;
        DKStudioAvatarView *avatar = [DKStudioAvatarView new]; avatar.tag = 1; [avatar load:person[@"avatar"] identity:DKStudioString(person[@"name"],@"") currentAccount:NO]; [tile addSubview:avatar];
        UILabel *name = DKStudioLabel(UIFontTextStyleCaption1,DKStudioInk()); name.text = DKStudioString(person[@"name"],@"好友"); name.textAlignment = NSTextAlignmentCenter; name.tag = 2; [tile addSubview:name]; [self.friendScroll addSubview:tile]; [tiles addObject:tile];
    }
    self.friendTiles = tiles;
    [self setNeedsLayout]; [self invalidateIntrinsicContentSize];
}
- (void)applyConfig:(NSDictionary *)config {
    self.config = [config isKindOfClass:NSDictionary.class] ? [config copy] : @{};
    NSString *identity = DKStudioString(self.config[@"account"],DY778CurrentAccountID());
    [self.selfAvatarView load:self.config[@"selfAvatar"] identity:[identity stringByAppendingString:@"/self"] currentAccount:YES];
    [self.peerAvatarView load:self.config[@"peerAvatar"] identity:[identity stringByAppendingString:@"/peer"] currentAccount:NO];
    self.selfLabel.text = DKStudioString(self.config[@"selfName"],@"我"); self.peerLabel.text = DKStudioString(self.config[@"peerName"],@"对方");
    self.selfAvatarView.accessibilityLabel = self.selfLabel.text; self.peerAvatarView.accessibilityLabel = self.peerLabel.text;
    self.badge.text = DKStudioString(self.config[@"title"],@"相恋纪念"); self.badge.backgroundColor = [UIColor.secondarySystemGroupedBackgroundColor colorWithAlphaComponent:.72];
    self.anniversary.hidden = ![self.config[@"anniversaryEnabled"] boolValue]; self.meeting.hidden = ![self.config[@"meetingEnabled"] boolValue];
    self.anniversary.active = !self.config[@"gradient"] || [self.config[@"gradient"] boolValue];
    BOOL avatars = !self.config[@"showAvatars"] || [self.config[@"showAvatars"] boolValue];
    self.selfAvatarView.hidden = self.peerAvatarView.hidden = self.selfLabel.hidden = self.peerLabel.hidden = self.heart.hidden = !avatars;
    [self updateNow]; [self updatePills]; [self setNeedsLayout]; [self invalidateIntrinsicContentSize];
}
- (void)updateNow {
    NSDate *now = NSDate.date; NSTimeZone *zone = NSTimeZone.localTimeZone;
    NSString *day = DKMessageStudioAnniversaryText(self.config[@"anniversaryDate"],now,zone);
    NSString *date = DKStudioString(self.config[@"anniversaryDate"],@"");
    NSString *start = DKMessageStudioParseDate(date,zone) ? [date stringByAppendingString:@" · 从这一天开始"] : @"轻点设置，记录属于你们的日子";
    NSString *meeting = DKMessageStudioMeetingText(self.config[@"meetingDate"],now,zone);
    BOOL changed = ![self.day.text isEqual:day] || ![self.meetingSubtitle.text isEqual:meeting] || ![self.start.text isEqual:start];
    if (changed) { self.day.text = day; self.meetingSubtitle.text = meeting; self.start.text = start; }
    self.anniversaryHit.accessibilityLabel = [NSString stringWithFormat:@"%@与%@，%@，%@，%@，编辑纪念日",self.selfLabel.text,self.peerLabel.text,self.badge.text,self.day.text,self.start.text];
    self.meetingHit.accessibilityLabel = [NSString stringWithFormat:@"下次见面，%@，编辑日期",self.meetingSubtitle.text];
    if (changed) [self setNeedsLayout];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self updatePills]; [self setNeedsLayout]; }
- (CGFloat)textHeight:(UILabel *)label width:(CGFloat)width { return ceil([label sizeThatFits:CGSizeMake(MAX(1,width),CGFLOAT_MAX)].height); }
- (CGFloat)layoutContentWidth:(CGFloat)width apply:(BOOL)apply {
    CGFloat margin = width < 360 ? 16 : 20, content = MAX(1,width - margin*2), y = 16;
    CGFloat headingHeight = MAX(44,[self textHeight:self.heading width:content-58]);
    if (apply) { self.heading.frame = CGRectMake(margin,y,content-58,headingHeight); self.settings.frame = CGRectMake(width-margin-44,y,44,44); }
    y += headingHeight + 1; CGFloat subHeight = [self textHeight:self.subheading width:content];
    if (apply) self.subheading.frame = CGRectMake(margin,y,content,subHeight); y += subHeight + 18;
    BOOL friends = self.friendTiles.count > 0; self.friendScroll.hidden = !friends;
    if (friends) {
        CGFloat nameHeight = ceil([UIFont preferredFontForTextStyle:UIFontTextStyleCaption1].lineHeight * 2), rowHeight = 60 + 6 + nameHeight;
        if (apply) {
            self.friendScroll.frame = CGRectMake(margin,y,content,rowHeight);
            CGFloat x = 0; for (UIView *tile in self.friendTiles) { tile.frame = CGRectMake(x,0,72,rowHeight); [tile viewWithTag:1].frame = CGRectMake(6,0,60,60); [tile viewWithTag:2].frame = CGRectMake(0,66,72,nameHeight); x += 82; }
            self.friendScroll.contentSize = CGSizeMake(MAX(content,self.friendTiles.count*82-10),rowHeight);
        } y += rowHeight + 18;
    }
    if (!self.anniversary.hidden) {
        CGFloat inner = content-32, cardY = 18; BOOL avatars = !self.selfAvatarView.hidden;
        if (avatars) {
            CGFloat avatar = 62, nameWidth = MAX(1,(inner-20)/2), names = MAX([self textHeight:self.selfLabel width:nameWidth],[self textHeight:self.peerLabel width:nameWidth]);
            if (apply) {
                CGFloat center = content/2, offset = (nameWidth+20)/2;
                self.selfAvatarView.frame = CGRectMake(center-offset-avatar/2,cardY,avatar,avatar); self.peerAvatarView.frame = CGRectMake(center+offset-avatar/2,cardY,avatar,avatar);
                self.heart.frame = CGRectMake(center-20,cardY+12,40,38);
                self.selfLabel.frame = CGRectMake(16,cardY+avatar+6,nameWidth,names); self.peerLabel.frame = CGRectMake(content-16-nameWidth,cardY+avatar+6,nameWidth,names);
            } cardY += avatar+6+names+14;
        }
        CGFloat badge = MAX(25,[self textHeight:self.badge width:inner-12]+10), days = [self textHeight:self.day width:inner], start = [self textHeight:self.start width:inner];
        if (apply) {
            self.badge.frame = CGRectMake(20,cardY,content-40,badge); self.day.frame = CGRectMake(16,cardY+badge+8,inner,days);
            self.start.frame = CGRectMake(16,cardY+badge+8+days+5,inner,start);
        } CGFloat height = cardY+badge+8+days+5+start+20;
        if (apply) { self.anniversary.frame = CGRectMake(margin,y,content,height); self.anniversaryHit.frame = self.anniversary.bounds; }
        y += height+12;
    }
    if (!self.meeting.hidden) {
        CGFloat textWidth = content-70, title = [self textHeight:self.meetingTitle width:textWidth], subtitle = [self textHeight:self.meetingSubtitle width:textWidth];
        CGFloat height = MAX(74,title+subtitle+30);
        if (apply) { self.meeting.frame = CGRectMake(margin,y,content,height); self.meetingIcon.frame = CGRectMake(17,(height-28)/2,28,28);
            self.meetingTitle.frame = CGRectMake(58,13,textWidth,title); self.meetingSubtitle.frame = CGRectMake(58,17+title,textWidth,subtitle); self.meetingHit.frame = self.meeting.bounds; }
        y += height+18;
    }
    CGFloat pillHeight = MAX(44,ceil([UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline].lineHeight)+16), x = 0;
    if (apply) {
        self.filterScroll.frame = CGRectMake(margin,y,content,pillHeight);
        for (DKStudioPill *pill in self.pills) { CGFloat pillWidth = MAX(68,ceil([pill.caption sizeThatFits:CGSizeMake(CGFLOAT_MAX,pillHeight)].width)+26); pill.frame = CGRectMake(x,0,pillWidth,pillHeight); x+=pillWidth+8; }
        self.filterScroll.contentSize = CGSizeMake(MAX(content,x-8),pillHeight);
    } y += pillHeight;
    if (self.filterHelp.text.length) { CGFloat help = [self textHeight:self.filterHelp width:content]; if (apply) self.filterHelp.frame = CGRectMake(margin,y+8,content,help); y += help+8; }
    else if (apply) self.filterHelp.frame = CGRectZero;
    return y+16;
}
- (CGFloat)preferredHeightForWidth:(CGFloat)width { return [self layoutContentWidth:MAX(1,width) apply:NO]; }
- (void)layoutSubviews { [super layoutSubviews]; [self layoutContentWidth:self.bounds.size.width apply:YES]; }
- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric,[self preferredHeightForWidth:self.bounds.size.width > 0 ? self.bounds.size.width : 320]); }
@end
