#import <UIKit/UIKit.h>

// Rendered markdown table: column widths / row heights are already measured in points
// for the target width, so drawing is a simple grid + attributed cell text pass.
@interface AIMDTable : NSObject
@property (nonatomic, assign) CGFloat width;
@property (nonatomic, assign) CGFloat height;
@property (nonatomic, assign) NSUInteger columnCount;
@property (nonatomic, retain) NSArray *columnWidths;      // NSNumber (CGFloat, integer points)
@property (nonatomic, retain) NSArray *rowHeights;        // NSNumber (CGFloat); header first, then body rows
@property (nonatomic, retain) NSArray *headerCells;       // NSAttributedString per column
@property (nonatomic, retain) NSArray *bodyRows;          // NSArray of NSArray of NSAttributedString
@property (nonatomic, retain) UIColor *borderColor;
@property (nonatomic, retain) UIColor *headerFillColor;
@property (nonatomic, retain) UIColor *alternateFillColor;
@end

@interface AIMDTableView : UIView {
    AIMDTable *_table;
}
@property (nonatomic, retain) AIMDTable *table;
@end
