#import <UIKit/UIKit.h>

@interface AIMarkdown : NSObject

+ (NSAttributedString *)renderMarkdown:(NSString *)text
                                  font:(UIFont *)baseFont
                             textColor:(UIColor *)textColor
                        secondaryColor:(UIColor *)secondaryColor
                           accentColor:(UIColor *)accentColor
                           codeBgColor:(UIColor *)codeBgColor
                         codeTextColor:(UIColor *)codeTextColor;

+ (NSAttributedString *)plainText:(NSString *)text font:(UIFont *)font color:(UIColor *)color;

@end
