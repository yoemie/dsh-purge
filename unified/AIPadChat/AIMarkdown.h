#import <UIKit/UIKit.h>
#import "AIMDTable.h"

typedef enum {
    AIMDBlockKindText = 0,
    AIMDBlockKindTable = 1
} AIMDBlockKind;

// One top-level block of a rendered markdown message: either a run of text
// (headings / paragraphs / lists / code) or a measured table.
@interface AIMDBlock : NSObject
@property (nonatomic, assign) AIMDBlockKind kind;
@property (nonatomic, retain) NSAttributedString *text;
@property (nonatomic, retain) AIMDTable *table;
@property (nonatomic, assign) CGSize size;
@end

@interface AIMarkdown : NSObject

+ (NSAttributedString *)renderMarkdown:(NSString *)text
                                  font:(UIFont *)baseFont
                             textColor:(UIColor *)textColor
                        secondaryColor:(UIColor *)secondaryColor
                           accentColor:(UIColor *)accentColor
                           codeBgColor:(UIColor *)codeBgColor
                         codeTextColor:(UIColor *)codeTextColor;

+ (NSAttributedString *)plainText:(NSString *)text font:(UIFont *)font color:(UIColor *)color;

// Renders markdown into top-level blocks; GFM pipe tables become AIMDTable blocks
// measured to fit maxWidth. Callers that cannot show tables can concatenate the
// text blocks or keep using renderMarkdown:.
+ (NSArray *)renderBlocks:(NSString *)text
                     font:(UIFont *)baseFont
                textColor:(UIColor *)textColor
           secondaryColor:(UIColor *)secondaryColor
              accentColor:(UIColor *)accentColor
              codeBgColor:(UIColor *)codeBgColor
            codeTextColor:(UIColor *)codeTextColor
                 maxWidth:(CGFloat)maxWidth;

@end
