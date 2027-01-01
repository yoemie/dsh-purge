#import <UIKit/UIKit.h>

typedef enum {
    AIThemeLight = 0,
    AIThemeDark = 1,
    AIThemeOcean = 2,
    AIThemeCyber = 3,
    AIThemeForest = 4
} AIThemeId;

@interface AITheme : NSObject

@property (nonatomic, assign) AIThemeId themeId;
@property (nonatomic, assign) BOOL isDark;

@property (nonatomic, retain) UIColor *background;
@property (nonatomic, retain) UIColor *surface;
@property (nonatomic, retain) UIColor *barText;
@property (nonatomic, retain) UIColor *textPrimary;
@property (nonatomic, retain) UIColor *textSecondary;
@property (nonatomic, retain) UIColor *accent;
@property (nonatomic, retain) UIColor *onAccent;
@property (nonatomic, retain) UIColor *userBubble;
@property (nonatomic, retain) UIColor *userBubbleText;
@property (nonatomic, retain) UIColor *assistantBubble;
@property (nonatomic, retain) UIColor *assistantBubbleText;
@property (nonatomic, retain) UIColor *bubbleBorder;
@property (nonatomic, retain) UIColor *inputBackground;
@property (nonatomic, retain) UIColor *inputText;
@property (nonatomic, retain) UIColor *inputBorder;
@property (nonatomic, retain) UIColor *codeBackground;
@property (nonatomic, retain) UIColor *codeText;
@property (nonatomic, retain) UIColor *buttonBackground;
@property (nonatomic, retain) UIColor *separator;

+ (AITheme *)current;
+ (AITheme *)themeWithId:(AIThemeId)themeId;
+ (NSArray *)themeTitles;
+ (NSString *)titleForThemeId:(AIThemeId)themeId;
+ (void)applyToNavigationBar:(UINavigationBar *)bar theme:(AITheme *)theme;
+ (void)applyStatusBarStyle:(AITheme *)theme;

@end
