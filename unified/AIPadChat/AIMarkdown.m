#import "AIMarkdown.h"

static UIFont *AIMDSystemFont(CGFloat size, BOOL bold, BOOL italic)
{
    if (bold && italic) {
        UIFont *f = [UIFont fontWithName:@"HelveticaNeue-BoldItalic" size:size];
        return f ? f : [UIFont boldSystemFontOfSize:size];
    }
    if (bold) {
        return [UIFont boldSystemFontOfSize:size];
    }
    if (italic) {
        UIFont *f = [UIFont fontWithName:@"HelveticaNeue-Italic" size:size];
        return f ? f : [UIFont systemFontOfSize:size];
    }
    return [UIFont systemFontOfSize:size];
}

static UIFont *AIMDMonoFont(CGFloat size)
{
    UIFont *f = [UIFont fontWithName:@"Courier" size:size];
    return f ? f : [UIFont systemFontOfSize:size];
}

static NSString *AIMDTrim(NSString *text)
{
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSMutableParagraphStyle *AIMDParagraph(CGFloat lineSpacing, CGFloat paragraphSpacing, CGFloat headIndent)
{
    NSMutableParagraphStyle *p = [[[NSMutableParagraphStyle alloc] init] autorelease];
    p.lineSpacing = lineSpacing;
    p.paragraphSpacing = paragraphSpacing;
    p.headIndent = headIndent;
    p.firstLineHeadIndent = headIndent;
    p.tailIndent = 0;
    p.lineBreakMode = NSLineBreakByWordWrapping;
    return p;
}

static void AIMDAppendChunk(NSMutableAttributedString *out, NSString *chunk, NSDictionary *attrs)
{
    if ([chunk length] == 0) {
        return;
    }
    NSAttributedString *as = [[NSAttributedString alloc] initWithString:chunk attributes:attrs];
    [out appendAttributedString:as];
    [as release];
}

static void AIMDFlushPlain(NSMutableAttributedString *out, NSString *text, NSUInteger from, NSUInteger to, CGFloat size, BOOL bold, BOOL italic, UIColor *color)
{
    if (to <= from) {
        return;
    }
    NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                           AIMDSystemFont(size, bold, italic), NSFontAttributeName,
                           color, NSForegroundColorAttributeName,
                           nil];
    AIMDAppendChunk(out, [text substringWithRange:NSMakeRange(from, to - from)], attrs);
}

static void AIMDAppendInline(NSMutableAttributedString *out,
                             NSString *text,
                             CGFloat size,
                             BOOL bold,
                             BOOL italic,
                             UIColor *color,
                             UIColor *accent,
                             UIColor *codeBg,
                             UIColor *codeText)
{
    NSUInteger n = [text length];
    if (n == 0) {
        return;
    }
    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSCharacterSet *alnum = [NSCharacterSet alphanumericCharacterSet];
    NSUInteger i = 0;
    NSUInteger segStart = 0;
    while (i < n) {
        unichar c = [text characterAtIndex:i];

        // Backslash escape
        if (c == '\\' && i + 1 < n) {
            AIMDFlushPlain(out, text, segStart, i, size, bold, italic, color);
            unichar next = [text characterAtIndex:i + 1];
            NSString *esc = [NSString stringWithCharacters:&next length:1];
            AIMDFlushPlain(out, esc, 0, 1, size, bold, italic, color);
            i += 2;
            segStart = i;
            continue;
        }

        // Inline code
        if (c == '`') {
            NSRange search = NSMakeRange(i + 1, n - i - 1);
            NSRange close = [text rangeOfString:@"`" options:NSLiteralSearch range:search];
            if (close.location != NSNotFound) {
                AIMDFlushPlain(out, text, segStart, i, size, bold, italic, color);
                NSString *inner = [text substringWithRange:NSMakeRange(i + 1, close.location - i - 1)];
                if ([inner length] == 0) {
                    inner = @" ";
                }
                CGFloat codeSize = MAX(11.0, size - 1.0);
                NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                       AIMDMonoFont(codeSize), NSFontAttributeName,
                                       codeText ?: color, NSForegroundColorAttributeName,
                                       codeBg, NSBackgroundColorAttributeName,
                                       nil];
                AIMDAppendChunk(out, inner, attrs);
                i = close.location + 1;
                segStart = i;
                continue;
            }
        }

        // Bold / italic
        if (c == '*' || c == '_') {
            BOOL doubleMarker = (i + 1 < n && [text characterAtIndex:i + 1] == c);
            if (!(c == '_' && (i > 0 && [alnum characterIsMember:[text characterAtIndex:i - 1]]))) {
                NSString *marker = doubleMarker ? (c == '*' ? @"**" : @"__") : (c == '*' ? @"*" : @"_");
                NSUInteger markerLen = [marker length];
                if (i + markerLen < n) {
                    unichar after = [text characterAtIndex:i + markerLen];
                    if (![ws characterIsMember:after]) {
                        NSRange search = NSMakeRange(i + markerLen, n - i - markerLen);
                        NSRange close = [text rangeOfString:marker options:NSLiteralSearch range:search];
                        if (close.location != NSNotFound && close.location > i + markerLen) {
                            AIMDFlushPlain(out, text, segStart, i, size, bold, italic, color);
                            NSString *inner = [text substringWithRange:NSMakeRange(i + markerLen, close.location - i - markerLen)];
                            if (doubleMarker) {
                                AIMDAppendInline(out, inner, size, YES, italic, color, accent, codeBg, codeText);
                            } else {
                                AIMDAppendInline(out, inner, size, bold, YES, color, accent, codeBg, codeText);
                            }
                            i = close.location + markerLen;
                            segStart = i;
                            continue;
                        }
                    }
                }
            }
        }

        // Strikethrough
        if (c == '~' && i + 1 < n && [text characterAtIndex:i + 1] == '~') {
            if (i + 2 < n) {
                NSRange close = [text rangeOfString:@"~~" options:NSLiteralSearch range:NSMakeRange(i + 2, n - i - 2)];
                if (close.location != NSNotFound) {
                    AIMDFlushPlain(out, text, segStart, i, size, bold, italic, color);
                    NSString *inner = [text substringWithRange:NSMakeRange(i + 2, close.location - i - 2)];
                    NSMutableAttributedString *tmp = [[[NSMutableAttributedString alloc] init] autorelease];
                    AIMDAppendInline(tmp, inner, size, bold, italic, color, accent, codeBg, codeText);
                    [tmp addAttribute:NSStrikethroughStyleAttributeName value:[NSNumber numberWithInteger:NSUnderlineStyleSingle] range:NSMakeRange(0, [tmp length])];
                    [out appendAttributedString:tmp];
                    i = close.location + 2;
                    segStart = i;
                    continue;
                }
            }
        }

        // Markdown link [label](url)
        if (c == '[') {
            NSRange closeBracket = [text rangeOfString:@"]" options:NSLiteralSearch range:NSMakeRange(i + 1, n - i - 1)];
            if (closeBracket.location != NSNotFound && closeBracket.location + 1 < n &&
                [text characterAtIndex:closeBracket.location + 1] == '(') {
                NSRange closeParen = [text rangeOfString:@")" options:NSLiteralSearch range:NSMakeRange(closeBracket.location + 2, n - closeBracket.location - 2)];
                if (closeParen.location != NSNotFound) {
                    AIMDFlushPlain(out, text, segStart, i, size, bold, italic, color);
                    NSString *label = [text substringWithRange:NSMakeRange(i + 1, closeBracket.location - i - 1)];
                    NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                           AIMDSystemFont(size, bold, italic), NSFontAttributeName,
                                           accent, NSForegroundColorAttributeName,
                                           [NSNumber numberWithInteger:NSUnderlineStyleSingle], NSUnderlineStyleAttributeName,
                                           nil];
                    AIMDAppendChunk(out, [label length] ? label : @"链接", attrs);
                    i = closeParen.location + 1;
                    segStart = i;
                    continue;
                }
            }
        }

        // Bare URL
        if (c == 'h' && i + 7 < n) {
            NSString *rest = [text substringFromIndex:i];
            if ([rest hasPrefix:@"http://"] || [rest hasPrefix:@"https://"]) {
                BOOL boundaryOK = (i == 0);
                if (!boundaryOK) {
                    unichar prev = [text characterAtIndex:i - 1];
                    boundaryOK = [ws characterIsMember:prev] || prev == '(' || prev == '[' || prev == '<' ||
                                 prev == '"' || prev == '\'' || prev == 0x3002 || prev == 0xFF0C || prev == 0x3001;
                }
                if (boundaryOK) {
                    NSUInteger j = i;
                    while (j < n) {
                        unichar ch = [text characterAtIndex:j];
                        if ([ws characterIsMember:ch]) break;
                        if (ch == ')' || ch == ']' || ch == '>' || ch == '"' || ch == '\'' ||
                            ch == 0xFF09 || ch == 0x3011 || ch == 0x3002 || ch == 0xFF0C || ch == 0xFF1B ||
                            ch == 0x3001 || ch == 0x201D) {
                            break;
                        }
                        j++;
                    }
                    while (j > i) {
                        unichar last = [text characterAtIndex:j - 1];
                        if (last == '.' || last == ',' || last == ';' || last == ':' || last == '!' || last == '?') {
                            j--;
                        } else {
                            break;
                        }
                    }
                    if (j > i + 7) {
                        AIMDFlushPlain(out, text, segStart, i, size, bold, italic, color);
                        NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                               AIMDSystemFont(size, bold, italic), NSFontAttributeName,
                                               accent, NSForegroundColorAttributeName,
                                               [NSNumber numberWithInteger:NSUnderlineStyleSingle], NSUnderlineStyleAttributeName,
                                               nil];
                        AIMDAppendChunk(out, [text substringWithRange:NSMakeRange(i, j - i)], attrs);
                        i = j;
                        segStart = i;
                        continue;
                    }
                }
            }
        }

        i++;
    }
    AIMDFlushPlain(out, text, segStart, n, size, bold, italic, color);
}

static void AIMDAppendLine(NSMutableAttributedString *out, NSMutableAttributedString *line, NSMutableParagraphStyle *para, UIColor *newlineColor)
{
    if ([line length] > 0) {
        NSMutableAttributedString *m = [[NSMutableAttributedString alloc] initWithAttributedString:line];
        [m addAttribute:NSParagraphStyleAttributeName value:para range:NSMakeRange(0, [m length])];
        [out appendAttributedString:m];
        [m release];
    }
    NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                           para, NSParagraphStyleAttributeName,
                           newlineColor, NSForegroundColorAttributeName,
                           nil];
    AIMDAppendChunk(out, @"\n", attrs);
}

static void AIMDAppendBlankLine(NSMutableAttributedString *out, NSMutableParagraphStyle *para, UIColor *color)
{
    NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                           para, NSParagraphStyleAttributeName,
                           color, NSForegroundColorAttributeName,
                           nil];
    AIMDAppendChunk(out, @"\n", attrs);
}

static void AIMDAppendCodeBlock(NSMutableAttributedString *out, NSArray *codeLines, CGFloat baseSize, UIColor *codeBg, UIColor *codeText)
{
    CGFloat codeSize = MAX(11.0, baseSize - 2.0);
    UIFont *mono = AIMDMonoFont(codeSize);
    NSMutableParagraphStyle *cp = AIMDParagraph(2.0, 2.0, 10.0);
    NSArray *linesToRender = [codeLines count] ? codeLines : [NSArray arrayWithObject:@""];
    for (NSString *cl in linesToRender) {
        NSMutableAttributedString *clAtt = [[[NSMutableAttributedString alloc] init] autorelease];
        NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                               mono, NSFontAttributeName,
                               codeText, NSForegroundColorAttributeName,
                               codeBg, NSBackgroundColorAttributeName,
                               nil];
        AIMDAppendChunk(clAtt, [cl length] ? cl : @" ", attrs);
        AIMDAppendLine(out, clAtt, cp, codeText);
    }
}

@implementation AIMarkdown

+ (NSAttributedString *)plainText:(NSString *)text font:(UIFont *)font color:(UIColor *)color
{
    if ([text length] == 0 || !font) {
        return [[[NSAttributedString alloc] init] autorelease];
    }
    NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                           font, NSFontAttributeName,
                           color, NSForegroundColorAttributeName,
                           nil];
    NSAttributedString *as = [[NSAttributedString alloc] initWithString:text attributes:attrs];
    return [as autorelease];
}

+ (NSAttributedString *)renderMarkdown:(NSString *)text
                                  font:(UIFont *)baseFont
                             textColor:(UIColor *)textColor
                        secondaryColor:(UIColor *)secondaryColor
                           accentColor:(UIColor *)accentColor
                           codeBgColor:(UIColor *)codeBgColor
                         codeTextColor:(UIColor *)codeTextColor
{
    NSMutableAttributedString *out = [[[NSMutableAttributedString alloc] init] autorelease];
    if ([text length] == 0) {
        return out;
    }
    CGFloat baseSize = baseFont ? baseFont.pointSize : 17.0;
    NSString *norm = [text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    norm = [norm stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    NSArray *lines = [norm componentsSeparatedByString:@"\n"];
    NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];

    BOOL inCode = NO;
    NSMutableArray *codeLines = [NSMutableArray array];

    NSUInteger count = [lines count];
    NSUInteger idx;
    for (idx = 0; idx < count; idx++) {
        NSString *line = [lines objectAtIndex:idx];
        NSString *trimmed = AIMDTrim(line);

        if (inCode) {
            if ([trimmed hasPrefix:@"```"]) {
                AIMDAppendCodeBlock(out, codeLines, baseSize, codeBgColor, codeTextColor);
                [codeLines removeAllObjects];
                inCode = NO;
                if (idx + 1 < count) {
                    AIMDAppendBlankLine(out, AIMDParagraph(2.0, 2.0, 0.0), textColor);
                }
            } else {
                [codeLines addObject:line];
            }
            continue;
        }

        if ([trimmed hasPrefix:@"```"]) {
            inCode = YES;
            [codeLines removeAllObjects];
            continue;
        }

        if ([line length] == 0) {
            AIMDAppendBlankLine(out, AIMDParagraph(3.0, 3.0, 0.0), textColor);
            continue;
        }

        // Heading
        NSUInteger hashCount = 0;
        while (hashCount < [line length] && hashCount < 7 && [line characterAtIndex:hashCount] == '#') {
            hashCount++;
        }
        if (hashCount > 0 && hashCount <= 6 &&
            (hashCount == [line length] || [line characterAtIndex:hashCount] == ' ')) {
            NSString *content = [line substringFromIndex:hashCount];
            content = AIMDTrim(content);
            CGFloat headingSize = baseSize;
            if (hashCount == 1) headingSize += 5.0;
            else if (hashCount == 2) headingSize += 3.0;
            else if (hashCount == 3) headingSize += 2.0;
            else headingSize += 1.0;
            NSMutableParagraphStyle *hp = AIMDParagraph(2.0, 3.0, 0.0);
            NSMutableAttributedString *hl = [[[NSMutableAttributedString alloc] init] autorelease];
            AIMDAppendInline(hl, content, headingSize, YES, NO, textColor, accentColor, codeBgColor, codeTextColor);
            AIMDAppendLine(out, hl, hp, textColor);
            continue;
        }

        // Horizontal rule
        if ([trimmed isEqualToString:@"---"] || [trimmed isEqualToString:@"***"] || [trimmed isEqualToString:@"___"]) {
            NSMutableAttributedString *hl = [[[NSMutableAttributedString alloc] init] autorelease];
            NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                   AIMDSystemFont(MAX(11.0, baseSize - 3.0), NO, NO), NSFontAttributeName,
                                   secondaryColor, NSForegroundColorAttributeName,
                                   nil];
            AIMDAppendChunk(hl, @"────────────────", attrs);
            AIMDAppendLine(out, hl, AIMDParagraph(2.0, 3.0, 0.0), secondaryColor);
            continue;
        }

        // Blockquote
        if ([trimmed hasPrefix:@">"]) {
            NSString *content = [trimmed substringFromIndex:1];
            if ([content hasPrefix:@" "]) {
                content = [content substringFromIndex:1];
            }
            NSMutableAttributedString *ql = [[[NSMutableAttributedString alloc] init] autorelease];
            NSDictionary *barAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                      AIMDSystemFont(baseSize, YES, NO), NSFontAttributeName,
                                      accentColor, NSForegroundColorAttributeName,
                                      nil];
            AIMDAppendChunk(ql, @"│ ", barAttrs);
            AIMDAppendInline(ql, content, baseSize, NO, NO, secondaryColor, accentColor, codeBgColor, codeTextColor);
            AIMDAppendLine(out, ql, AIMDParagraph(3.0, 2.0, 8.0), secondaryColor);
            continue;
        }

        // Lists
        NSUInteger k = 0;
        while (k < [line length] && ([line characterAtIndex:k] == ' ' || [line characterAtIndex:k] == '\t')) {
            k++;
        }
        NSInteger indentLevel = (NSInteger)(k / 2);
        if (indentLevel > 3) {
            indentLevel = 3;
        }
        if (k < [line length]) {
            unichar c = [line characterAtIndex:k];
            BOOL bullet = (c == '-' || c == '*' || c == '+') &&
                          k + 1 < [line length] &&
                          [ws characterIsMember:[line characterAtIndex:k + 1]];
            if (bullet) {
                NSString *content = [line substringFromIndex:k + 2];
                NSMutableAttributedString *bl = [[[NSMutableAttributedString alloc] init] autorelease];
                NSDictionary *markerAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                             AIMDSystemFont(baseSize, YES, NO), NSFontAttributeName,
                                             accentColor, NSForegroundColorAttributeName,
                                             nil];
                AIMDAppendChunk(bl, @"• ", markerAttrs);
                AIMDAppendInline(bl, content, baseSize, NO, NO, textColor, accentColor, codeBgColor, codeTextColor);
                AIMDAppendLine(out, bl, AIMDParagraph(3.0, 1.0, 12.0 + indentLevel * 16.0), textColor);
                continue;
            }
            if (c >= '0' && c <= '9') {
                NSUInteger d = k;
                while (d < [line length] && [line characterAtIndex:d] >= '0' && [line characterAtIndex:d] <= '9') {
                    d++;
                }
                if (d < [line length] &&
                    ([line characterAtIndex:d] == '.' || [line characterAtIndex:d] == ')') &&
                    d + 1 < [line length] &&
                    [ws characterIsMember:[line characterAtIndex:d + 1]]) {
                    NSString *marker = [line substringWithRange:NSMakeRange(k, d - k + 1)];
                    NSString *content = [line substringFromIndex:d + 2];
                    NSMutableAttributedString *ol = [[[NSMutableAttributedString alloc] init] autorelease];
                    NSDictionary *markerAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                                 AIMDSystemFont(baseSize, YES, NO), NSFontAttributeName,
                                                 accentColor, NSForegroundColorAttributeName,
                                                 nil];
                    AIMDAppendChunk(ol, [marker stringByAppendingString:@" "], markerAttrs);
                    AIMDAppendInline(ol, content, baseSize, NO, NO, textColor, accentColor, codeBgColor, codeTextColor);
                    AIMDAppendLine(out, ol, AIMDParagraph(3.0, 1.0, 12.0 + indentLevel * 16.0), textColor);
                    continue;
                }
            }
        }

        // Paragraph
        NSMutableAttributedString *pl = [[[NSMutableAttributedString alloc] init] autorelease];
        AIMDAppendInline(pl, line, baseSize, NO, NO, textColor, accentColor, codeBgColor, codeTextColor);
        AIMDAppendLine(out, pl, AIMDParagraph(3.0, 3.0, 0.0), textColor);
    }

    if (inCode && [codeLines count]) {
        AIMDAppendCodeBlock(out, codeLines, baseSize, codeBgColor, codeTextColor);
    }

    if ([out length] > 0 && [[out string] hasSuffix:@"\n"]) {
        [out deleteCharactersInRange:NSMakeRange([out length] - 1, 1)];
    }
    return out;
}

@end
