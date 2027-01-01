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

#pragma mark - Markdown tables (GFM pipe tables)

#define AIMD_TABLE_MAX_COLUMNS 10
#define AIMD_TABLE_MAX_ROWS 200

static const CGFloat AIMDTablePadH = 6.0;
static const CGFloat AIMDTablePadV = 5.0;

static NSArray *AIMDSplitTableRow(NSString *line)
{
    NSMutableArray *cells = [NSMutableArray array];
    NSMutableString *cur = [[[NSMutableString alloc] init] autorelease];
    NSUInteger n = [line length];
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [line characterAtIndex:i];
        if (c == '\\' && i + 1 < n) {
            unichar next = [line characterAtIndex:i + 1];
            [cur appendFormat:@"%C%C", c, next];
            i++;
            continue;
        }
        if (c == '|') {
            [cells addObject:[[cur copy] autorelease]];
            [cur setString:@""];
            continue;
        }
        [cur appendFormat:@"%C", c];
    }
    [cells addObject:[[cur copy] autorelease]];

    NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSMutableArray *trimmed = [NSMutableArray arrayWithCapacity:[cells count]];
    for (NSString *s in cells) {
        [trimmed addObject:[s stringByTrimmingCharactersInSet:ws]];
    }
    NSString *tline = [line stringByTrimmingCharactersInSet:ws];
    if ([tline hasPrefix:@"|"] && [trimmed count] > 0 && [[trimmed objectAtIndex:0] length] == 0) {
        [trimmed removeObjectAtIndex:0];
    }
    if ([tline hasSuffix:@"|"] && [trimmed count] > 0 && [[trimmed lastObject] length] == 0) {
        [trimmed removeLastObject];
    }
    return trimmed;
}

static BOOL AIMDIsTableSeparatorLine(NSString *line)
{
    NSString *t = AIMDTrim(line);
    if ([t length] == 0) {
        return NO;
    }
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"|-: \t"];
    if ([[t stringByTrimmingCharactersInSet:allowed] length] > 0) {
        return NO;
    }
    if ([t rangeOfString:@"-"].location == NSNotFound) {
        return NO;
    }
    NSArray *cells = AIMDSplitTableRow(t);
    if ([cells count] == 0) {
        return NO;
    }
    for (NSString *cell in cells) {
        NSUInteger len = [cell length];
        if (len == 0) {
            return NO;
        }
        NSUInteger start = 0;
        NSUInteger end = len;
        if ([cell characterAtIndex:0] == ':') {
            start = 1;
        }
        if (end > start && [cell characterAtIndex:end - 1] == ':') {
            end -= 1;
        }
        if (end <= start) {
            return NO;
        }
        for (NSUInteger i = start; i < end; i++) {
            if ([cell characterAtIndex:i] != '-') {
                return NO;
            }
        }
    }
    return YES;
}

static NSTextAlignment AIMDTableAlignment(NSString *cell)
{
    BOOL left = [cell hasPrefix:@":"];
    BOOL right = [cell hasSuffix:@":"];
    if (left && right) {
        return NSTextAlignmentCenter;
    }
    if (right) {
        return NSTextAlignmentRight;
    }
    return NSTextAlignmentLeft;
}

static CGFloat AIMDMeasureTableWidth(NSAttributedString *as, CGFloat maxWidth)
{
    if ([as length] == 0) {
        return 0.0;
    }
    return [as boundingRectWithSize:CGSizeMake(maxWidth, CGFLOAT_MAX)
                            options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)
                            context:nil].size.width;
}

static CGFloat AIMDMeasureTableHeight(NSAttributedString *as, CGFloat maxWidth)
{
    if ([as length] == 0) {
        return 0.0;
    }
    return [as boundingRectWithSize:CGSizeMake(maxWidth, CGFLOAT_MAX)
                            options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)
                            context:nil].size.height;
}

static NSArray *AIMDBuildTableRowCells(NSArray *rawCells,
                                       NSUInteger colCount,
                                       NSArray *alignments,
                                       BOOL isHeader,
                                       CGFloat tableSize,
                                       UIColor *textColor,
                                       UIColor *accentColor,
                                       UIColor *codeBg,
                                       UIColor *codeText)
{
    UIFont *font = AIMDSystemFont(tableSize, isHeader, NO);
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:colCount];
    for (NSUInteger c = 0; c < colCount; c++) {
        NSString *raw = (c < [rawCells count]) ? [rawCells objectAtIndex:c] : @"";
        NSMutableAttributedString *cell = [[[NSMutableAttributedString alloc] init] autorelease];
        if ([raw length] == 0) {
            NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                                   font, NSFontAttributeName,
                                   textColor, NSForegroundColorAttributeName,
                                   nil];
            AIMDAppendChunk(cell, @" ", attrs);
        } else {
            AIMDAppendInline(cell, raw, tableSize, isHeader, NO, textColor, accentColor, codeBg, codeText);
        }
        NSTextAlignment alignment = NSTextAlignmentLeft;
        if (c < [alignments count]) {
            alignment = (NSTextAlignment)[[alignments objectAtIndex:c] integerValue];
        }
        NSMutableParagraphStyle *ps = [[[NSMutableParagraphStyle alloc] init] autorelease];
        ps.alignment = alignment;
        ps.lineBreakMode = NSLineBreakByWordWrapping;
        ps.lineSpacing = 1.0;
        if ([cell length] > 0) {
            [cell addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, [cell length])];
        }
        [result addObject:cell];
    }
    return result;
}

static AIMDTable *AIMDBuildTable(NSArray *headerRaw,
                                 NSArray *sepRaw,
                                 NSArray *bodyRowsRaw,
                                 CGFloat baseSize,
                                 UIColor *textColor,
                                 UIColor *accentColor,
                                 UIColor *codeBg,
                                 UIColor *codeText,
                                 CGFloat maxWidth)
{
    if ([headerRaw count] == 0) {
        return nil;
    }
    NSUInteger colCount = [headerRaw count];
    if ([sepRaw count] > colCount) {
        colCount = [sepRaw count];
    }
    for (NSArray *row in bodyRowsRaw) {
        if ([row count] > colCount) {
            colCount = [row count];
        }
    }
    if (colCount > AIMD_TABLE_MAX_COLUMNS) {
        colCount = AIMD_TABLE_MAX_COLUMNS;
    }
    if (colCount == 0) {
        return nil;
    }

    NSMutableArray *alignments = [NSMutableArray arrayWithCapacity:colCount];
    for (NSUInteger c = 0; c < colCount; c++) {
        NSTextAlignment al = NSTextAlignmentLeft;
        if (c < [sepRaw count]) {
            al = AIMDTableAlignment([sepRaw objectAtIndex:c]);
        }
        [alignments addObject:[NSNumber numberWithInteger:(NSInteger)al]];
    }

    CGFloat tableSize = MAX(13.0, baseSize - 1.0);
    NSArray *headerCells = AIMDBuildTableRowCells(headerRaw, colCount, alignments, YES, tableSize, textColor, accentColor, codeBg, codeText);
    NSMutableArray *bodyRows = [NSMutableArray arrayWithCapacity:[bodyRowsRaw count]];
    for (NSArray *rawRow in bodyRowsRaw) {
        [bodyRows addObject:AIMDBuildTableRowCells(rawRow, colCount, alignments, NO, tableSize, textColor, accentColor, codeBg, codeText)];
    }

    // Natural single-line column widths (content + cell padding).
    CGFloat naturals[AIMD_TABLE_MAX_COLUMNS];
    CGFloat naturalSum = 0.0;
    for (NSUInteger c = 0; c < colCount; c++) {
        CGFloat w = ceilf(AIMDMeasureTableWidth([headerCells objectAtIndex:c], CGFLOAT_MAX));
        for (NSArray *row in bodyRows) {
            NSAttributedString *cell = [row objectAtIndex:c];
            w = MAX(w, ceilf(AIMDMeasureTableWidth(cell, CGFLOAT_MAX)));
        }
        w += AIMDTablePadH * 2.0 + 2.0;
        if (w < 28.0) {
            w = 28.0;
        }
        naturals[c] = w;
        naturalSum += w;
    }

    CGFloat limit = MAX(120.0, maxWidth);
    CGFloat widthsD[AIMD_TABLE_MAX_COLUMNS];
    if (naturalSum <= limit) {
        for (NSUInteger c = 0; c < colCount; c++) {
            widthsD[c] = naturals[c];
        }
    } else {
        CGFloat mins[AIMD_TABLE_MAX_COLUMNS];
        CGFloat minSum = 0.0;
        for (NSUInteger c = 0; c < colCount; c++) {
            // Keep short columns (e.g. two-character Chinese headers) at their natural
            // width; only squeeze wide columns.
            mins[c] = MIN(naturals[c], 64.0);
            minSum += mins[c];
        }
        if (minSum >= limit) {
            for (NSUInteger c = 0; c < colCount; c++) {
                widthsD[c] = naturals[c] * (limit / naturalSum);
            }
        } else {
            BOOL fixed[AIMD_TABLE_MAX_COLUMNS];
            for (NSUInteger c = 0; c < colCount; c++) {
                widthsD[c] = mins[c];
                fixed[c] = NO;
            }
            for (NSUInteger iter = 0; iter < colCount + 1; iter++) {
                CGFloat fixedSum = 0.0;
                CGFloat freeNat = 0.0;
                for (NSUInteger c = 0; c < colCount; c++) {
                    if (fixed[c]) {
                        fixedSum += widthsD[c];
                    } else {
                        freeNat += naturals[c];
                    }
                }
                if (freeNat <= 0.0) {
                    break;
                }
                CGFloat scale = (limit - fixedSum) / freeNat;
                BOOL changed = NO;
                for (NSUInteger c = 0; c < colCount; c++) {
                    if (!fixed[c]) {
                        CGFloat w = naturals[c] * scale;
                        if (w <= mins[c]) {
                            widthsD[c] = mins[c];
                            fixed[c] = YES;
                            changed = YES;
                        } else {
                            widthsD[c] = w;
                        }
                    }
                }
                if (!changed) {
                    break;
                }
            }
        }
    }

    CGFloat rawSum = 0.0;
    for (NSUInteger c = 0; c < colCount; c++) {
        rawSum += widthsD[c];
    }
    NSInteger target = (NSInteger)floor(MIN(rawSum, limit) + 0.0001);
    if (target < (NSInteger)colCount) {
        target = (NSInteger)colCount;
    }
    NSMutableArray *colWidths = [NSMutableArray arrayWithCapacity:colCount];
    NSInteger assigned = 0;
    NSInteger widestIndex = 0;
    CGFloat widest = -1.0;
    for (NSUInteger c = 0; c < colCount; c++) {
        NSInteger wi = (NSInteger)floor(widthsD[c]);
        if (wi < 1) {
            wi = 1;
        }
        [colWidths addObject:[NSNumber numberWithInteger:wi]];
        assigned += wi;
        if (widthsD[c] > widest) {
            widest = widthsD[c];
            widestIndex = (NSInteger)c;
        }
    }
    NSInteger diff = target - assigned;
    while (diff > 0) {
        NSInteger wi = [[colWidths objectAtIndex:(NSUInteger)widestIndex] integerValue] + 1;
        [colWidths replaceObjectAtIndex:(NSUInteger)widestIndex withObject:[NSNumber numberWithInteger:wi]];
        diff--;
    }
    while (diff < 0) {
        NSInteger picked = -1;
        NSInteger maxW = 1;
        for (NSUInteger c = 0; c < colCount; c++) {
            NSInteger wi = [[colWidths objectAtIndex:c] integerValue];
            if (wi > maxW) {
                maxW = wi;
                picked = (NSInteger)c;
            }
        }
        if (picked < 0) {
            break;
        }
        [colWidths replaceObjectAtIndex:(NSUInteger)picked withObject:[NSNumber numberWithInteger:maxW - 1]];
        diff++;
    }

    NSInteger sumW = 0;
    for (NSNumber *n in colWidths) {
        sumW += [n integerValue];
    }

    // Row heights: header first, then body rows.
    CGFloat minRowH = ceilf(tableSize * 1.35) + AIMDTablePadV * 2.0;
    NSMutableArray *rowHeights = [NSMutableArray arrayWithCapacity:[bodyRows count] + 1];
    CGFloat totalH = 0.0;
    for (NSInteger r = -1; r < (NSInteger)[bodyRows count]; r++) {
        NSArray *row = (r < 0) ? headerCells : [bodyRows objectAtIndex:(NSUInteger)r];
        CGFloat rowH = minRowH;
        for (NSUInteger c = 0; c < colCount; c++) {
            CGFloat cw = (CGFloat)[[colWidths objectAtIndex:c] integerValue];
            CGFloat contentW = cw - AIMDTablePadH * 2.0;
            if (contentW < 10.0) {
                contentW = 10.0;
            }
            CGFloat h = ceilf(AIMDMeasureTableHeight([row objectAtIndex:c], contentW)) + AIMDTablePadV * 2.0 + 1.0;
            if (h > rowH) {
                rowH = h;
            }
        }
        [rowHeights addObject:[NSNumber numberWithDouble:rowH]];
        totalH += rowH;
    }

    AIMDTable *table = [[[AIMDTable alloc] init] autorelease];
    table.columnCount = colCount;
    table.width = (CGFloat)sumW;
    table.height = totalH;
    table.columnWidths = colWidths;
    table.rowHeights = rowHeights;
    table.headerCells = headerCells;
    table.bodyRows = bodyRows;
    table.borderColor = [textColor colorWithAlphaComponent:0.32];
    table.headerFillColor = [accentColor colorWithAlphaComponent:0.16];
    table.alternateFillColor = [textColor colorWithAlphaComponent:0.045];
    return table;
}

static void AIMDFlushTextBlock(NSMutableArray *blocks,
                               NSMutableArray *textLines,
                               UIFont *baseFont,
                               UIColor *textColor,
                               UIColor *secondaryColor,
                               UIColor *accentColor,
                               UIColor *codeBg,
                               UIColor *codeText,
                               CGFloat maxWidth)
{
    while ([textLines count] > 0 && [AIMDTrim([textLines lastObject]) length] == 0) {
        [textLines removeLastObject];
    }
    while ([textLines count] > 0 && [AIMDTrim([textLines objectAtIndex:0]) length] == 0) {
        [textLines removeObjectAtIndex:0];
    }
    if ([textLines count] == 0) {
        return;
    }
    NSString *chunk = [textLines componentsJoinedByString:@"\n"];
    NSAttributedString *attr = [AIMarkdown renderMarkdown:chunk
                                                     font:baseFont
                                                textColor:textColor
                                           secondaryColor:secondaryColor
                                              accentColor:accentColor
                                              codeBgColor:codeBg
                                            codeTextColor:codeText];
    if ([attr length] == 0) {
        return;
    }
    CGSize sz = [attr boundingRectWithSize:CGSizeMake(maxWidth, CGFLOAT_MAX)
                                   options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)
                                   context:nil].size;
    AIMDBlock *block = [[[AIMDBlock alloc] init] autorelease];
    block.kind = AIMDBlockKindText;
    block.text = attr;
    block.size = CGSizeMake(MIN(ceilf(sz.width), maxWidth), ceilf(sz.height));
    [blocks addObject:block];
}

@implementation AIMDBlock

- (void)dealloc
{
    [_text release];
    [_table release];
    [super dealloc];
}

@end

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

+ (NSArray *)renderBlocks:(NSString *)text
                     font:(UIFont *)baseFont
                textColor:(UIColor *)textColor
           secondaryColor:(UIColor *)secondaryColor
              accentColor:(UIColor *)accentColor
              codeBgColor:(UIColor *)codeBgColor
            codeTextColor:(UIColor *)codeTextColor
                 maxWidth:(CGFloat)maxWidth
{
    NSMutableArray *blocks = [NSMutableArray array];
    if ([text length] == 0) {
        return blocks;
    }
    if (maxWidth < 80.0) {
        maxWidth = 80.0;
    }
    CGFloat baseSize = baseFont ? baseFont.pointSize : 17.0;
    NSString *norm = [text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    norm = [norm stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    NSArray *lines = [norm componentsSeparatedByString:@"\n"];
    NSUInteger count = [lines count];
    NSMutableArray *textLines = [NSMutableArray array];
    BOOL inCode = NO;
    BOOL afterTable = NO;
    NSUInteger idx = 0;

    while (idx < count) {
        NSString *line = [lines objectAtIndex:idx];
        NSString *trimmed = AIMDTrim(line);

        if (inCode) {
            [textLines addObject:line];
            if ([trimmed hasPrefix:@"```"]) {
                inCode = NO;
            }
            idx++;
            continue;
        }
        if ([trimmed hasPrefix:@"```"]) {
            inCode = YES;
            afterTable = NO;
            [textLines addObject:line];
            idx++;
            continue;
        }

        // GFM pipe table: header row + delimiter row with matching cell counts.
        if (idx + 1 < count && ![trimmed hasPrefix:@">"] && [line rangeOfString:@"|"].location != NSNotFound) {
            NSString *nextLine = [lines objectAtIndex:idx + 1];
            if (AIMDIsTableSeparatorLine(nextLine)) {
                NSArray *headerRaw = AIMDSplitTableRow(line);
                NSArray *sepRaw = AIMDSplitTableRow(nextLine);
                if ([headerRaw count] > 0 && [headerRaw count] == [sepRaw count]) {
                    AIMDFlushTextBlock(blocks, textLines, baseFont, textColor, secondaryColor, accentColor, codeBgColor, codeTextColor, maxWidth);
                    [textLines removeAllObjects];

                    NSMutableArray *bodyRowsRaw = [NSMutableArray array];
                    NSUInteger j = idx + 2;
                    while (j < count && [bodyRowsRaw count] < AIMD_TABLE_MAX_ROWS) {
                        NSString *bline = [lines objectAtIndex:j];
                        NSString *bt = AIMDTrim(bline);
                        if ([bt length] == 0 || [bt hasPrefix:@"```"] || [bt hasPrefix:@">"]) {
                            break;
                        }
                        if ([bline rangeOfString:@"|"].location == NSNotFound) {
                            break;
                        }
                        NSArray *cells = AIMDSplitTableRow(bline);
                        if ([cells count] == 0) {
                            break;
                        }
                        [bodyRowsRaw addObject:cells];
                        j++;
                    }

                    AIMDTable *table = AIMDBuildTable(headerRaw, sepRaw, bodyRowsRaw, baseSize, textColor, accentColor, codeBgColor, codeTextColor, maxWidth);
                    if (table) {
                        AIMDBlock *block = [[[AIMDBlock alloc] init] autorelease];
                        block.kind = AIMDBlockKindTable;
                        block.table = table;
                        block.size = CGSizeMake(table.width, table.height);
                        [blocks addObject:block];
                    }
                    afterTable = YES;
                    idx = j;
                    continue;
                }
            }
        }

        if (afterTable && [trimmed length] == 0) {
            idx++;
            continue;
        }
        if ([trimmed length] > 0) {
            afterTable = NO;
        }
        [textLines addObject:line];
        idx++;
    }

    AIMDFlushTextBlock(blocks, textLines, baseFont, textColor, secondaryColor, accentColor, codeBgColor, codeTextColor, maxWidth);
    return blocks;
}

@end
