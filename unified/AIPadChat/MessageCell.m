#import "MessageCell.h"
#import "AIMessage.h"
#import "AIUtilities.h"
#import "AITheme.h"
#import "AIConfig.h"
#import "AIMarkdown.h"
#import <QuartzCore/QuartzCore.h>

@interface AICellLayout : NSObject
@property (nonatomic, assign) CGRect bubbleFrame;
@property (nonatomic, assign) CGRect imageFrame;
@property (nonatomic, assign) CGRect reasoningFrame;
@property (nonatomic, assign) CGRect textFrame;
@property (nonatomic, assign) CGRect timeFrame;
@property (nonatomic, assign) BOOL hasImage;
@property (nonatomic, assign) BOOL hasReasoning;
@property (nonatomic, assign) BOOL hasText;
@property (nonatomic, assign) BOOL isUser;
@property (nonatomic, assign) CGFloat totalHeight;
@property (nonatomic, retain) NSAttributedString *reasoningText;
@property (nonatomic, retain) NSAttributedString *messageText;
@property (nonatomic, copy) NSString *timeString;
@end

@implementation AICellLayout
- (void)dealloc
{
    [_reasoningText release];
    [_messageText release];
    [_timeString release];
    [super dealloc];
}
@end

static NSMutableDictionary *AIMessageLayoutCache(void)
{
    static NSMutableDictionary *cache = nil;
    if (!cache) {
        cache = [[NSMutableDictionary alloc] init];
    }
    return cache;
}

@interface MessageCell ()
@property (nonatomic, retain) UIView *bubbleView;
@property (nonatomic, retain) UILabel *reasoningLabel;
@property (nonatomic, retain) UILabel *messageLabel;
@property (nonatomic, retain) UILabel *timeLabel;
@property (nonatomic, retain) UIImageView *bubbleImageView;
@end

@implementation MessageCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];

        self.bubbleView = [[[UIView alloc] initWithFrame:CGRectZero] autorelease];
        self.bubbleView.layer.cornerRadius = 12.0;
        self.bubbleView.layer.masksToBounds = YES;
        [self.contentView addSubview:self.bubbleView];

        self.reasoningLabel = [[[UILabel alloc] initWithFrame:CGRectZero] autorelease];
        self.reasoningLabel.backgroundColor = [UIColor clearColor];
        self.reasoningLabel.numberOfLines = 0;
        self.reasoningLabel.lineBreakMode = NSLineBreakByWordWrapping;
        self.reasoningLabel.hidden = YES;
        [self.bubbleView addSubview:self.reasoningLabel];

        self.messageLabel = [[[UILabel alloc] initWithFrame:CGRectZero] autorelease];
        self.messageLabel.backgroundColor = [UIColor clearColor];
        self.messageLabel.numberOfLines = 0;
        self.messageLabel.lineBreakMode = NSLineBreakByWordWrapping;
        [self.bubbleView addSubview:self.messageLabel];

        self.bubbleImageView = [[[UIImageView alloc] initWithFrame:CGRectZero] autorelease];
        self.bubbleImageView.contentMode = UIViewContentModeScaleAspectFill;
        self.bubbleImageView.clipsToBounds = YES;
        self.bubbleImageView.layer.cornerRadius = 8.0;
        [self.bubbleView addSubview:self.bubbleImageView];

        self.timeLabel = [[[UILabel alloc] initWithFrame:CGRectZero] autorelease];
        self.timeLabel.backgroundColor = [UIColor clearColor];
        self.timeLabel.font = [UIFont systemFontOfSize:11.0];
        [self.contentView addSubview:self.timeLabel];
    }
    return self;
}

+ (AICellLayout *)layoutForMessage:(AIMessage *)message tableWidth:(CGFloat)tableWidth
{
    if (tableWidth <= 0.0) {
        tableWidth = 768.0;
    }
    AIConfig *config = [AIConfig sharedConfig];
    AITheme *theme = [AITheme current];
    BOOL isUser = [message.role isEqualToString:@"user"];
    NSString *text = message.text ?: @"";
    NSString *reasoning = message.reasoning ?: @"";
    BOOL hasImage = [message.imageBase64 length] > 0;

    long long dateStamp = (long long)[(message.date ?: [NSDate date]) timeIntervalSince1970];
    NSString *styleKey = [NSString stringWithFormat:@"%d-%d-%d-%d-%d-%.0f-%lu-%lu-%lu-%lu-%lld",
                          (int)theme.themeId, (int)config.fontSizeIndex, (int)config.showReasoning,
                          (int)hasImage, (int)isUser, (double)tableWidth,
                          (unsigned long)[text hash], (unsigned long)[text length],
                          (unsigned long)[reasoning hash], (unsigned long)[reasoning length],
                          dateStamp];
    NSString *pointerKey = [NSString stringWithFormat:@"%p", message];
    NSMutableDictionary *cache = AIMessageLayoutCache();
    NSDictionary *perMessage = [cache objectForKey:pointerKey];
    AICellLayout *cached = nil;
    if ([perMessage isKindOfClass:[NSDictionary class]]) {
        cached = [perMessage objectForKey:styleKey];
    }
    if (cached) {
        return cached;
    }

    AICellLayout *layout = [[[AICellLayout alloc] init] autorelease];
    layout.isUser = isUser;
    layout.hasImage = hasImage;

    CGFloat pad = 12.0;
    CGFloat maxBubbleWidth = floorf(tableWidth * (isUser ? 0.68 : 0.78));
    if (maxBubbleWidth > tableWidth - 28.0) {
        maxBubbleWidth = tableWidth - 28.0;
    }
    if (maxBubbleWidth < 160.0) {
        maxBubbleWidth = MAX(120.0, tableWidth - 28.0);
    }
    CGFloat textLimit = maxBubbleWidth - pad * 2.0;
    if (textLimit < 80.0) {
        textLimit = 80.0;
    }

    CGFloat baseSize = [config messageFontSize];
    UIFont *baseFont = [UIFont systemFontOfSize:baseSize];
    UIColor *textColor = isUser ? theme.userBubbleText : theme.assistantBubbleText;
    UIColor *linkColor = isUser ? theme.userBubbleText : theme.accent;
    UIColor *codeBg = isUser ? [UIColor colorWithWhite:0.0 alpha:0.22] : theme.codeBackground;
    UIColor *codeText = isUser ? theme.userBubbleText : theme.codeText;
    NSStringDrawingOptions drawingOptions = (NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading);

    // --- Reasoning block (Qwen / DeepSeek thinking content) ---
    BOOL showReasoning = (!isUser && config.showReasoning && [reasoning length] > 0);
    CGFloat reasoningWidth = 0.0;
    CGFloat reasoningHeight = 0.0;
    if (showReasoning) {
        CGFloat rSize = MAX(12.0, baseSize - 3.0);
        UIFont *rFont = [UIFont systemFontOfSize:rSize];
        NSMutableAttributedString *rText = [[[NSMutableAttributedString alloc] init] autorelease];
        NSDictionary *headerAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                     [UIFont boldSystemFontOfSize:rSize], NSFontAttributeName,
                                     theme.accent, NSForegroundColorAttributeName,
                                     nil];
        NSAttributedString *header = [[NSAttributedString alloc] initWithString:@"思考过程\n" attributes:headerAttrs];
        [rText appendAttributedString:header];
        [header release];
        NSAttributedString *body = [AIMarkdown renderMarkdown:reasoning
                                                        font:rFont
                                                   textColor:theme.textSecondary
                                              secondaryColor:theme.textSecondary
                                                 accentColor:theme.accent
                                                 codeBgColor:theme.codeBackground
                                               codeTextColor:theme.codeText];
        [rText appendAttributedString:body];
        CGSize rsz = [rText boundingRectWithSize:CGSizeMake(textLimit, CGFLOAT_MAX)
                                         options:drawingOptions
                                         context:nil].size;
        reasoningWidth = ceilf(rsz.width);
        reasoningHeight = ceilf(rsz.height) + 2.0;
        layout.reasoningText = rText;
        layout.hasReasoning = YES;
    }

    // --- Message text (markdown) ---
    NSString *displayText = text;
    BOOL placeholder = NO;
    if ([text length] == 0 && !hasImage && !isUser) {
        if (showReasoning) {
            displayText = @"";
        } else {
            displayText = @"正在输出...";
            placeholder = YES;
        }
    }
    BOOL hasText = [displayText length] > 0;
    CGFloat textWidth = 0.0;
    CGFloat textHeight = 0.0;
    if (hasText) {
        NSAttributedString *attr = nil;
        if (placeholder) {
            attr = [AIMarkdown plainText:displayText font:baseFont color:theme.textSecondary];
        } else {
            attr = [AIMarkdown renderMarkdown:displayText
                                         font:baseFont
                                    textColor:textColor
                               secondaryColor:(isUser ? textColor : theme.textSecondary)
                                  accentColor:linkColor
                                  codeBgColor:codeBg
                                codeTextColor:codeText];
        }
        CGSize tsz = [attr boundingRectWithSize:CGSizeMake(textLimit, CGFLOAT_MAX)
                                        options:drawingOptions
                                        context:nil].size;
        textWidth = ceilf(tsz.width);
        textHeight = ceilf(tsz.height) + 2.0;
        if (textHeight < baseSize + 4.0) {
            textHeight = baseSize + 6.0;
        }
        layout.messageText = attr;
        layout.hasText = YES;
    }

    // --- Image ---
    CGFloat imageWidth = 0.0;
    CGFloat imageHeight = 0.0;
    if (hasImage) {
        imageHeight = 180.0;
        imageWidth = MIN(260.0, textLimit);
        if (imageWidth < 120.0) {
            imageWidth = textLimit;
        }
    }

    CGFloat contentWidth = 40.0;
    if (hasText) contentWidth = MAX(contentWidth, textWidth);
    if (layout.hasReasoning) contentWidth = MAX(contentWidth, reasoningWidth);
    if (hasImage) contentWidth = MAX(contentWidth, imageWidth);
    if (contentWidth > textLimit) contentWidth = textLimit;

    CGFloat bubbleWidth = contentWidth + pad * 2.0;
    CGFloat y = pad;
    if (layout.hasReasoning) {
        layout.reasoningFrame = CGRectMake(pad, y, contentWidth, reasoningHeight);
        y += reasoningHeight;
        if (hasText) y += 6.0;
    }
    if (hasImage) {
        layout.imageFrame = CGRectMake(pad, y, imageWidth, imageHeight);
        y += imageHeight;
        if (hasText) y += 8.0;
    }
    if (hasText) {
        layout.textFrame = CGRectMake(pad, y, contentWidth, textHeight);
        y += textHeight;
    }
    if (!layout.hasReasoning && !hasImage && !hasText) {
        y += 22.0;
    }
    CGFloat bubbleHeight = y + pad;
    CGFloat x = isUser ? (tableWidth - bubbleWidth - 14.0) : 14.0;
    if (x < 8.0) x = 8.0;
    layout.bubbleFrame = CGRectMake(x, 8.0, bubbleWidth, bubbleHeight);

    NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
    [formatter setDateFormat:@"HH:mm"];
    NSString *timeString = [formatter stringFromDate:message.date ?: [NSDate date]];
    layout.timeString = timeString;
    CGSize timeSize = [timeString sizeWithFont:[UIFont systemFontOfSize:11.0]];
    CGFloat timeX = isUser ? (tableWidth - timeSize.width - 18.0) : 18.0;
    layout.timeFrame = CGRectMake(timeX, CGRectGetMaxY(layout.bubbleFrame) + 2.0, timeSize.width + 2.0, 14.0);
    layout.totalHeight = CGRectGetMaxY(layout.bubbleFrame) + 2.0 + 14.0 + 6.0;

    // Keep only the newest layout per message object so streaming does not accumulate
    // hundreds of attributed strings on low-memory devices.
    if ([cache count] > 300 && ![cache objectForKey:pointerKey]) {
        [cache removeAllObjects];
    }
    NSMutableDictionary *entry = [NSMutableDictionary dictionary];
    [entry setObject:layout forKey:styleKey];
    [cache setObject:entry forKey:pointerKey];
    return layout;
}

+ (CGFloat)heightForMessage:(AIMessage *)message tableWidth:(CGFloat)tableWidth
{
    return [self layoutForMessage:message tableWidth:tableWidth].totalHeight;
}

- (void)configureWithMessage:(AIMessage *)message tableWidth:(CGFloat)tableWidth
{
    AICellLayout *layout = [[self class] layoutForMessage:message tableWidth:tableWidth];
    AITheme *theme = [AITheme current];

    self.bubbleView.frame = layout.bubbleFrame;
    self.bubbleView.backgroundColor = layout.isUser ? theme.userBubble : theme.assistantBubble;
    if (layout.isUser) {
        self.bubbleView.layer.borderWidth = 0.0;
    } else {
        self.bubbleView.layer.borderWidth = 1.0;
        self.bubbleView.layer.borderColor = [theme.bubbleBorder CGColor];
    }

    self.reasoningLabel.hidden = !layout.hasReasoning;
    if (layout.hasReasoning) {
        self.reasoningLabel.attributedText = layout.reasoningText;
        self.reasoningLabel.frame = layout.reasoningFrame;
    } else {
        self.reasoningLabel.attributedText = nil;
        self.reasoningLabel.frame = CGRectZero;
    }

    self.messageLabel.hidden = !layout.hasText;
    if (layout.hasText) {
        self.messageLabel.attributedText = layout.messageText;
        self.messageLabel.frame = layout.textFrame;
    } else {
        self.messageLabel.attributedText = nil;
        self.messageLabel.frame = CGRectZero;
    }

    if (layout.hasImage) {
        NSData *data = AIDataFromBase64String(message.imageBase64);
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        self.bubbleImageView.image = image;
        self.bubbleImageView.hidden = NO;
        self.bubbleImageView.frame = layout.imageFrame;
    } else {
        self.bubbleImageView.image = nil;
        self.bubbleImageView.hidden = YES;
        self.bubbleImageView.frame = CGRectZero;
    }

    self.timeLabel.text = layout.timeString;
    self.timeLabel.textColor = theme.textSecondary;
    self.timeLabel.frame = layout.timeFrame;
}

- (void)dealloc
{
    [_bubbleView release];
    [_reasoningLabel release];
    [_messageLabel release];
    [_timeLabel release];
    [_bubbleImageView release];
    [super dealloc];
}

@end
