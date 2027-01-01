#import "MessageCell.h"
#import "AIMessage.h"
#import "AIUtilities.h"
#import "AITheme.h"
#import "AIConfig.h"
#import "AIMarkdown.h"
#import <QuartzCore/QuartzCore.h>

@interface AICellBlockLayout : NSObject
@property (nonatomic, assign) AIMDBlockKind kind;
@property (nonatomic, assign) CGRect frame;
@property (nonatomic, retain) NSAttributedString *text;
@property (nonatomic, retain) AIMDTable *table;
@end

@implementation AICellBlockLayout
- (void)dealloc
{
    [_text release];
    [_table release];
    [super dealloc];
}
@end

@interface AICellLayout : NSObject
@property (nonatomic, assign) CGRect bubbleFrame;
@property (nonatomic, assign) CGRect imageFrame;
@property (nonatomic, assign) CGRect reasoningFrame;
@property (nonatomic, assign) CGRect toolFrame;
@property (nonatomic, assign) CGRect textFrame;
@property (nonatomic, assign) CGRect timeFrame;
@property (nonatomic, assign) BOOL hasImage;
@property (nonatomic, assign) BOOL hasReasoning;
@property (nonatomic, assign) BOOL hasTool;
@property (nonatomic, assign) BOOL hasText;
@property (nonatomic, assign) BOOL hasBlocks;
@property (nonatomic, assign) BOOL isUser;
@property (nonatomic, assign) BOOL isToolResult;
@property (nonatomic, assign) CGFloat totalHeight;
@property (nonatomic, retain) NSAttributedString *reasoningText;
@property (nonatomic, retain) NSAttributedString *toolText;
@property (nonatomic, retain) NSAttributedString *messageText;
@property (nonatomic, retain) NSArray *messageBlocks;
@property (nonatomic, copy) NSString *timeString;
@end

@implementation AICellLayout
- (void)dealloc
{
    [_reasoningText release];
    [_toolText release];
    [_messageText release];
    [_messageBlocks release];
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
@property (nonatomic, retain) UILabel *toolLabel;
@property (nonatomic, retain) UILabel *messageLabel;
@property (nonatomic, retain) UILabel *timeLabel;
@property (nonatomic, retain) UIImageView *bubbleImageView;
@property (nonatomic, retain) NSMutableArray *blockTextLabels;
@property (nonatomic, retain) NSMutableArray *blockTableViews;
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

        self.toolLabel = [[[UILabel alloc] initWithFrame:CGRectZero] autorelease];
        self.toolLabel.backgroundColor = [UIColor clearColor];
        self.toolLabel.numberOfLines = 0;
        self.toolLabel.lineBreakMode = NSLineBreakByWordWrapping;
        self.toolLabel.hidden = YES;
        [self.bubbleView addSubview:self.toolLabel];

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

        self.blockTextLabels = [NSMutableArray array];
        self.blockTableViews = [NSMutableArray array];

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
    BOOL isToolResult = [message.role isEqualToString:@"tool"];
    NSString *text = message.text ?: @"";
    NSString *reasoning = message.reasoning ?: @"";
    BOOL hasImage = [message.imageBase64 length] > 0;

    NSString *toolKeySource = @"";
    if (isToolResult) {
        toolKeySource = [NSString stringWithFormat:@"T-%@", message.toolName ?: @""];
    } else if (!isUser && [message.toolCalls count]) {
        NSMutableString *toolSummary = [NSMutableString string];
        for (NSDictionary *call in message.toolCalls) {
            [toolSummary appendFormat:@"%@|%@|%@\n",
             [call objectForKey:@"id"] ?: @"",
             [call objectForKey:@"name"] ?: @"",
             [call objectForKey:@"arguments"] ?: @""];
        }
        toolKeySource = toolSummary;
    }
    NSInteger roleCode = isUser ? 1 : (isToolResult ? 2 : 3);

    long long dateStamp = (long long)[(message.date ?: [NSDate date]) timeIntervalSince1970];
    NSString *styleKey = [NSString stringWithFormat:@"%d-%d-%d-%d-%ld-%.0f-%lu-%lu-%lu-%lu-%lu-%lu-%lld",
                          (int)theme.themeId, (int)config.fontSizeIndex, (int)config.showReasoning,
                          (int)hasImage, (long)roleCode, (double)tableWidth,
                          (unsigned long)[toolKeySource hash], (unsigned long)[toolKeySource length],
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
    layout.isToolResult = isToolResult;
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

    // --- Tool call / tool result block ---
    CGFloat toolWidth = 0.0;
    CGFloat toolHeight = 0.0;
    if (isToolResult || (!isUser && [message.toolCalls count])) {
        CGFloat toolSize = MAX(12.0, baseSize - 3.0);
        UIFont *toolHeaderFont = [UIFont boldSystemFontOfSize:toolSize];
        UIFont *toolBodyFont = [UIFont fontWithName:@"Menlo" size:MAX(11.0, toolSize - 1.0)];
        if (!toolBodyFont) {
            toolBodyFont = [UIFont systemFontOfSize:MAX(11.0, toolSize - 1.0)];
        }
        UIColor *toolBodyColor = isToolResult ? codeText : theme.textSecondary;
        NSDictionary *toolHeaderAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                         toolHeaderFont, NSFontAttributeName,
                                         theme.accent, NSForegroundColorAttributeName,
                                         nil];
        NSDictionary *toolBodyAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                       toolBodyFont, NSFontAttributeName,
                                       toolBodyColor, NSForegroundColorAttributeName,
                                       nil];
        NSMutableAttributedString *tText = [[[NSMutableAttributedString alloc] init] autorelease];
        if (isToolResult) {
            NSString *name = [message.toolName length] ? message.toolName : @"tool";
            NSString *header = [NSString stringWithFormat:@"工具结果 · %@\n", name];
            NSAttributedString *headerAttr = [[NSAttributedString alloc] initWithString:header attributes:toolHeaderAttrs];
            [tText appendAttributedString:headerAttr];
            [headerAttr release];
            NSString *body = text;
            if ([body length] > 1500) {
                body = [[body substringToIndex:1500] stringByAppendingString:@"\n…（结果较长，已截断显示）"];
            }
            if ([body length]) {
                NSAttributedString *bodyAttr = [[NSAttributedString alloc] initWithString:body attributes:toolBodyAttrs];
                [tText appendAttributedString:bodyAttr];
                [bodyAttr release];
            }
        } else {
            BOOL first = YES;
            for (NSDictionary *call in message.toolCalls) {
                NSString *name = [call objectForKey:@"name"];
                NSString *args = [call objectForKey:@"arguments"];
                if ([name length] == 0) {
                    name = @"…";
                }
                if (!first) {
                    NSAttributedString *sep = [[NSAttributedString alloc] initWithString:@"\n" attributes:toolBodyAttrs];
                    [tText appendAttributedString:sep];
                    [sep release];
                }
                first = NO;
                NSString *header = [NSString stringWithFormat:@"调用工具 · %@\n", name];
                NSAttributedString *headerAttr = [[NSAttributedString alloc] initWithString:header attributes:toolHeaderAttrs];
                [tText appendAttributedString:headerAttr];
                [headerAttr release];
                NSString *shown = [args length] ? args : @"…";
                if ([shown length] > 400) {
                    shown = [[shown substringToIndex:400] stringByAppendingString:@"…"];
                }
                NSAttributedString *bodyAttr = [[NSAttributedString alloc] initWithString:shown attributes:toolBodyAttrs];
                [tText appendAttributedString:bodyAttr];
                [bodyAttr release];
            }
        }
        if ([tText length]) {
            CGSize toolSizeMeasured = [tText boundingRectWithSize:CGSizeMake(textLimit, CGFLOAT_MAX)
                                                          options:drawingOptions
                                                          context:nil].size;
            toolWidth = ceilf(toolSizeMeasured.width);
            toolHeight = ceilf(toolSizeMeasured.height) + 4.0;
            layout.toolText = tText;
            layout.hasTool = YES;
        }
    }

    // --- Message text (markdown) ---
    NSString *displayText = isToolResult ? @"" : text;
    BOOL placeholder = NO;
    if ([text length] == 0 && !hasImage && !isUser && !isToolResult && !layout.hasTool) {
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
        if (placeholder) {
            NSAttributedString *attr = [AIMarkdown plainText:displayText font:baseFont color:theme.textSecondary];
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
        } else {
            NSArray *blocks = [AIMarkdown renderBlocks:displayText
                                                  font:baseFont
                                             textColor:textColor
                                        secondaryColor:(isUser ? textColor : theme.textSecondary)
                                           accentColor:linkColor
                                           codeBgColor:codeBg
                                         codeTextColor:codeText
                                              maxWidth:textLimit];
            BOOL hasTable = NO;
            for (AIMDBlock *b in blocks) {
                if (b.kind == AIMDBlockKindTable) {
                    hasTable = YES;
                    break;
                }
            }
            if (hasTable) {
                NSMutableArray *blockLayouts = [NSMutableArray arrayWithCapacity:[blocks count]];
                CGFloat cy = 0.0;
                CGFloat maxW = 0.0;
                BOOL firstBlock = YES;
                for (AIMDBlock *b in blocks) {
                    if (!firstBlock) {
                        cy += 8.0;
                    }
                    firstBlock = NO;
                    AICellBlockLayout *bl = [[[AICellBlockLayout alloc] init] autorelease];
                    bl.kind = b.kind;
                    if (b.kind == AIMDBlockKindTable) {
                        bl.table = b.table;
                    } else {
                        bl.text = b.text;
                    }
                    bl.frame = CGRectMake(0.0, cy, b.size.width, b.size.height);
                    if (b.size.width > maxW) {
                        maxW = b.size.width;
                    }
                    cy += b.size.height;
                    [blockLayouts addObject:bl];
                }
                textWidth = ceilf(MIN(maxW, textLimit));
                textHeight = ceilf(cy) + 2.0;
                if (textHeight < baseSize + 4.0) {
                    textHeight = baseSize + 6.0;
                }
                layout.messageBlocks = blockLayouts;
                layout.hasBlocks = YES;
                layout.hasText = YES;
            } else {
                NSAttributedString *attr = nil;
                for (AIMDBlock *b in blocks) {
                    if (b.kind == AIMDBlockKindText && [b.text length] > 0) {
                        attr = b.text;
                        break;
                    }
                }
                if (!attr) {
                    attr = [AIMarkdown plainText:@"" font:baseFont color:textColor];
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
        }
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
    if (layout.hasTool) contentWidth = MAX(contentWidth, toolWidth);
    if (hasImage) contentWidth = MAX(contentWidth, imageWidth);
    if (contentWidth > textLimit) contentWidth = textLimit;

    CGFloat bubbleWidth = contentWidth + pad * 2.0;
    CGFloat y = pad;
    if (layout.hasReasoning) {
        layout.reasoningFrame = CGRectMake(pad, y, contentWidth, reasoningHeight);
        y += reasoningHeight;
        if (hasText || layout.hasTool || hasImage) y += 6.0;
    }
    if (layout.hasTool) {
        layout.toolFrame = CGRectMake(pad, y, contentWidth, toolHeight);
        y += toolHeight;
        if (hasText || hasImage) y += 6.0;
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
    if (!layout.hasReasoning && !layout.hasTool && !hasImage && !hasText) {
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

- (UILabel *)blockLabelAtIndex:(NSUInteger)index
{
    while ([self.blockTextLabels count] <= index) {
        UILabel *label = [[[UILabel alloc] initWithFrame:CGRectZero] autorelease];
        label.backgroundColor = [UIColor clearColor];
        label.numberOfLines = 0;
        label.lineBreakMode = NSLineBreakByWordWrapping;
        label.userInteractionEnabled = NO;
        [self.bubbleView addSubview:label];
        [self.blockTextLabels addObject:label];
    }
    return [self.blockTextLabels objectAtIndex:index];
}

- (AIMDTableView *)blockTableViewAtIndex:(NSUInteger)index
{
    while ([self.blockTableViews count] <= index) {
        AIMDTableView *tableView = [[[AIMDTableView alloc] initWithFrame:CGRectZero] autorelease];
        tableView.userInteractionEnabled = NO;
        [self.bubbleView addSubview:tableView];
        [self.blockTableViews addObject:tableView];
    }
    return [self.blockTableViews objectAtIndex:index];
}

- (void)configureWithMessage:(AIMessage *)message tableWidth:(CGFloat)tableWidth
{
    AICellLayout *layout = [[self class] layoutForMessage:message tableWidth:tableWidth];
    AITheme *theme = [AITheme current];

    self.bubbleView.frame = layout.bubbleFrame;
    if (layout.isUser) {
        self.bubbleView.backgroundColor = theme.userBubble;
        self.bubbleView.layer.borderWidth = 0.0;
    } else if (layout.isToolResult) {
        self.bubbleView.backgroundColor = theme.codeBackground;
        self.bubbleView.layer.borderWidth = 1.0;
        self.bubbleView.layer.borderColor = [theme.bubbleBorder CGColor];
    } else {
        self.bubbleView.backgroundColor = theme.assistantBubble;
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

    self.toolLabel.hidden = !layout.hasTool;
    if (layout.hasTool) {
        self.toolLabel.attributedText = layout.toolText;
        self.toolLabel.frame = layout.toolFrame;
    } else {
        self.toolLabel.attributedText = nil;
        self.toolLabel.frame = CGRectZero;
    }

    BOOL showPlainLabel = (layout.hasText && !layout.hasBlocks);
    self.messageLabel.hidden = !showPlainLabel;
    if (showPlainLabel) {
        self.messageLabel.attributedText = layout.messageText;
        self.messageLabel.frame = layout.textFrame;
    } else {
        self.messageLabel.attributedText = nil;
        self.messageLabel.frame = CGRectZero;
    }

    NSUInteger textBlockIndex = 0;
    NSUInteger tableBlockIndex = 0;
    if (layout.hasBlocks) {
        for (AICellBlockLayout *bl in layout.messageBlocks) {
            CGRect blockFrame = CGRectOffset(bl.frame, layout.textFrame.origin.x, layout.textFrame.origin.y);
            if (bl.kind == AIMDBlockKindTable) {
                AIMDTableView *tableView = [self blockTableViewAtIndex:tableBlockIndex++];
                tableView.table = bl.table;
                tableView.frame = blockFrame;
                tableView.hidden = NO;
                [tableView setNeedsDisplay];
            } else {
                UILabel *label = [self blockLabelAtIndex:textBlockIndex++];
                label.attributedText = bl.text;
                label.frame = blockFrame;
                label.hidden = NO;
            }
        }
    }
    for (NSUInteger i = textBlockIndex; i < [self.blockTextLabels count]; i++) {
        UILabel *label = [self.blockTextLabels objectAtIndex:i];
        label.attributedText = nil;
        label.frame = CGRectZero;
        label.hidden = YES;
    }
    for (NSUInteger i = tableBlockIndex; i < [self.blockTableViews count]; i++) {
        AIMDTableView *tableView = [self.blockTableViews objectAtIndex:i];
        tableView.table = nil;
        tableView.frame = CGRectZero;
        tableView.hidden = YES;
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
    [_toolLabel release];
    [_messageLabel release];
    [_timeLabel release];
    [_bubbleImageView release];
    [_blockTextLabels release];
    [_blockTableViews release];
    [super dealloc];
}

@end
