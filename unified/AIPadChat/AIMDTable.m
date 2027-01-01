#import "AIMDTable.h"

static const CGFloat AIMDTableCellPadH = 6.0;
static const CGFloat AIMDTableCellPadV = 5.0;

@implementation AIMDTable

- (void)dealloc
{
    [_columnWidths release];
    [_rowHeights release];
    [_headerCells release];
    [_bodyRows release];
    [_borderColor release];
    [_headerFillColor release];
    [_alternateFillColor release];
    [super dealloc];
}

@end

@interface AIMDTableView ()
- (UIColor *)fillColorForRow:(NSUInteger)row;
@end

@implementation AIMDTableView

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}

- (AIMDTable *)table
{
    return _table;
}

- (void)setTable:(AIMDTable *)table
{
    if (_table != table) {
        [_table release];
        _table = [table retain];
        [self setNeedsDisplay];
    }
}

- (void)dealloc
{
    [_table release];
    [super dealloc];
}

- (UIColor *)fillColorForRow:(NSUInteger)row
{
    AIMDTable *t = self.table;
    if (row == 0) {
        return t.headerFillColor;
    }
    if ((row % 2) == 0) {
        return t.alternateFillColor;
    }
    return nil;
}

- (void)drawRect:(CGRect)rect
{
    AIMDTable *t = self.table;
    if (!t || t.columnCount == 0) {
        return;
    }
    NSArray *colWidths = t.columnWidths;
    NSArray *rowHeights = t.rowHeights;
    if ([colWidths count] == 0 || [rowHeights count] == 0) {
        return;
    }
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) {
        return;
    }

    // Row backgrounds (header + zebra striping).
    CGFloat y = 0.0;
    for (NSUInteger r = 0; r < [rowHeights count]; r++) {
        CGFloat rh = [[rowHeights objectAtIndex:r] doubleValue];
        UIColor *fill = [self fillColorForRow:r];
        if (fill) {
            CGContextSetFillColorWithColor(ctx, [fill CGColor]);
            CGContextFillRect(ctx, CGRectMake(0.0, y, t.width, rh));
        }
        y += rh;
    }

    // Grid lines, crisp on both 1x and 2x screens.
    CGFloat scale = [[UIScreen mainScreen] scale];
    if (scale < 1.0) {
        scale = 1.0;
    }
    CGFloat lineWidth = 1.0 / scale;
    CGFloat inset = lineWidth / 2.0;
    if (t.borderColor) {
        CGContextSetStrokeColorWithColor(ctx, [t.borderColor CGColor]);
        CGContextSetLineWidth(ctx, lineWidth);
        y = 0.0;
        for (NSUInteger r = 0; r <= [rowHeights count]; r++) {
            CGFloat ly = (r == 0) ? inset : (r == [rowHeights count] ? t.height - inset : y + inset);
            CGContextMoveToPoint(ctx, inset, ly);
            CGContextAddLineToPoint(ctx, t.width - inset, ly);
            CGContextStrokePath(ctx);
            if (r < [rowHeights count]) {
                y += [[rowHeights objectAtIndex:r] doubleValue];
            }
        }
        CGFloat x = 0.0;
        for (NSUInteger c = 0; c <= [colWidths count]; c++) {
            CGFloat lx = (c == 0) ? inset : (c == [colWidths count] ? t.width - inset : x + inset);
            CGContextMoveToPoint(ctx, lx, inset);
            CGContextAddLineToPoint(ctx, lx, t.height - inset);
            CGContextStrokePath(ctx);
            if (c < [colWidths count]) {
                x += [[colWidths objectAtIndex:c] doubleValue];
            }
        }
    }

    // Cell text.
    NSStringDrawingOptions opts = (NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading);
    y = 0.0;
    for (NSUInteger r = 0; r < [rowHeights count]; r++) {
        CGFloat rh = [[rowHeights objectAtIndex:r] doubleValue];
        NSArray *cells = (r == 0) ? t.headerCells : [t.bodyRows objectAtIndex:r - 1];
        CGFloat x = 0.0;
        for (NSUInteger c = 0; c < [colWidths count]; c++) {
            CGFloat cw = [[colWidths objectAtIndex:c] doubleValue];
            if (c < [cells count]) {
                NSAttributedString *cell = [cells objectAtIndex:c];
                if ([cell length] > 0 && cw > 2.0 && rh > 2.0) {
                    CGRect cellRect = CGRectMake(x + AIMDTableCellPadH, y + AIMDTableCellPadV,
                                                  cw - AIMDTableCellPadH * 2.0, rh - AIMDTableCellPadV * 2.0);
                    CGContextSaveGState(ctx);
                    CGContextClipToRect(ctx, CGRectMake(x + lineWidth, y + lineWidth,
                                                        MAX(0.0, cw - lineWidth * 2.0),
                                                        MAX(0.0, rh - lineWidth * 2.0)));
                    [cell drawWithRect:cellRect options:opts context:nil];
                    CGContextRestoreGState(ctx);
                }
            }
            x += cw;
        }
        y += rh;
    }
}

@end
