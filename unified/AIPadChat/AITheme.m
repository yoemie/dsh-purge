#import "AITheme.h"
#import "AIConfig.h"

static UIColor *AIHexColor(unsigned int rgb)
{
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

@interface AITheme ()
+ (AITheme *)lightTheme;
+ (AITheme *)darkTheme;
+ (AITheme *)oceanTheme;
+ (AITheme *)cyberTheme;
+ (AITheme *)forestTheme;
@end

@implementation AITheme

+ (AITheme *)current
{
    return [self themeWithId:[AIConfig sharedConfig].themeId];
}

+ (AITheme *)themeWithId:(AIThemeId)themeId
{
    static NSArray *themes = nil;
    if (!themes) {
        NSMutableArray *list = [[NSMutableArray alloc] initWithCapacity:5];
        [list addObject:[self lightTheme]];
        [list addObject:[self darkTheme]];
        [list addObject:[self oceanTheme]];
        [list addObject:[self cyberTheme]];
        [list addObject:[self forestTheme]];
        themes = list;
    }
    NSInteger index = (NSInteger)themeId;
    if (index < 0 || index >= (NSInteger)[themes count]) {
        index = 0;
    }
    return [themes objectAtIndex:index];
}

+ (NSArray *)themeTitles
{
    return [NSArray arrayWithObjects:@"浅色", @"深色", @"海洋", @"霓虹", @"森林", nil];
}

+ (NSString *)titleForThemeId:(AIThemeId)themeId
{
    NSArray *titles = [self themeTitles];
    NSInteger index = (NSInteger)themeId;
    if (index < 0 || index >= (NSInteger)[titles count]) {
        index = 0;
    }
    return [titles objectAtIndex:index];
}

+ (AITheme *)lightTheme
{
    AITheme *t = [[[AITheme alloc] init] autorelease];
    t.themeId = AIThemeLight;
    t.isDark = NO;
    t.background = [AIHexColor(0xF2F4F7) retain];
    t.surface = [AIHexColor(0xFFFFFF) retain];
    t.barText = [AIHexColor(0x1C1E21) retain];
    t.textPrimary = [AIHexColor(0x1C1E21) retain];
    t.textSecondary = [AIHexColor(0x6B7280) retain];
    t.accent = [AIHexColor(0x007AFF) retain];
    t.onAccent = [UIColor whiteColor];
    t.userBubble = [AIHexColor(0x007AFF) retain];
    t.userBubbleText = [UIColor whiteColor];
    t.assistantBubble = [AIHexColor(0xFFFFFF) retain];
    t.assistantBubbleText = [AIHexColor(0x1C1E21) retain];
    t.bubbleBorder = [AIHexColor(0xE1E4E8) retain];
    t.inputBackground = [AIHexColor(0xF2F4F7) retain];
    t.inputText = [AIHexColor(0x111827) retain];
    t.inputBorder = [AIHexColor(0xD1D5DB) retain];
    t.codeBackground = [AIHexColor(0xF1F5F9) retain];
    t.codeText = [AIHexColor(0x0369A1) retain];
    t.buttonBackground = [AIHexColor(0xEEF0F3) retain];
    t.separator = [AIHexColor(0xDCDDE1) retain];
    return t;
}

+ (AITheme *)darkTheme
{
    AITheme *t = [[[AITheme alloc] init] autorelease];
    t.themeId = AIThemeDark;
    t.isDark = YES;
    t.background = [AIHexColor(0x212121) retain];
    t.surface = [AIHexColor(0x171717) retain];
    t.barText = [AIHexColor(0xECECEC) retain];
    t.textPrimary = [AIHexColor(0xECECEC) retain];
    t.textSecondary = [AIHexColor(0xA3A3A3) retain];
    t.accent = [AIHexColor(0x14B8A6) retain];
    t.onAccent = [UIColor whiteColor];
    t.userBubble = [AIHexColor(0x007AFF) retain];
    t.userBubbleText = [UIColor whiteColor];
    t.assistantBubble = [AIHexColor(0x1A1A1A) retain];
    t.assistantBubbleText = [AIHexColor(0xECECEC) retain];
    t.bubbleBorder = [AIHexColor(0x2E2E2E) retain];
    t.inputBackground = [AIHexColor(0x2B2B2B) retain];
    t.inputText = [AIHexColor(0xFFFFFF) retain];
    t.inputBorder = [AIHexColor(0x3F3F3F) retain];
    t.codeBackground = [AIHexColor(0x101010) retain];
    t.codeText = [AIHexColor(0x5EEAD4) retain];
    t.buttonBackground = [AIHexColor(0x2A2A2A) retain];
    t.separator = [AIHexColor(0x2F2F2F) retain];
    return t;
}

+ (AITheme *)oceanTheme
{
    AITheme *t = [[[AITheme alloc] init] autorelease];
    t.themeId = AIThemeOcean;
    t.isDark = YES;
    t.background = [AIHexColor(0x0C1B2E) retain];
    t.surface = [AIHexColor(0x081322) retain];
    t.barText = [AIHexColor(0xE2F1FF) retain];
    t.textPrimary = [AIHexColor(0xE2F1FF) retain];
    t.textSecondary = [AIHexColor(0x93B4D4) retain];
    t.accent = [AIHexColor(0x0EA5E9) retain];
    t.onAccent = [UIColor whiteColor];
    t.userBubble = [AIHexColor(0x0369A1) retain];
    t.userBubbleText = [UIColor whiteColor];
    t.assistantBubble = [AIHexColor(0x10243D) retain];
    t.assistantBubbleText = [AIHexColor(0xE2F1FF) retain];
    t.bubbleBorder = [AIHexColor(0x1E3A5F) retain];
    t.inputBackground = [AIHexColor(0x132945) retain];
    t.inputText = [AIHexColor(0xFFFFFF) retain];
    t.inputBorder = [AIHexColor(0x1F4470) retain];
    t.codeBackground = [AIHexColor(0x071220) retain];
    t.codeText = [AIHexColor(0x7DD3FC) retain];
    t.buttonBackground = [AIHexColor(0x142B47) retain];
    t.separator = [AIHexColor(0x1A3556) retain];
    return t;
}

+ (AITheme *)cyberTheme
{
    AITheme *t = [[[AITheme alloc] init] autorelease];
    t.themeId = AIThemeCyber;
    t.isDark = YES;
    t.background = [AIHexColor(0x120624) retain];
    t.surface = [AIHexColor(0x0B0318) retain];
    t.barText = [AIHexColor(0xF5E6FF) retain];
    t.textPrimary = [AIHexColor(0xF5E6FF) retain];
    t.textSecondary = [AIHexColor(0xB89BD8) retain];
    t.accent = [AIHexColor(0xFF2A85) retain];
    t.onAccent = [UIColor whiteColor];
    t.userBubble = [AIHexColor(0x7C2AE8) retain];
    t.userBubbleText = [UIColor whiteColor];
    t.assistantBubble = [AIHexColor(0x1C0A36) retain];
    t.assistantBubbleText = [AIHexColor(0xF5E6FF) retain];
    t.bubbleBorder = [AIHexColor(0x3E196E) retain];
    t.inputBackground = [AIHexColor(0x1E0B3B) retain];
    t.inputText = [AIHexColor(0xFFFFFF) retain];
    t.inputBorder = [AIHexColor(0x4F1D8C) retain];
    t.codeBackground = [AIHexColor(0x0D041B) retain];
    t.codeText = [AIHexColor(0x00F5D4) retain];
    t.buttonBackground = [AIHexColor(0x230D45) retain];
    t.separator = [AIHexColor(0x361361) retain];
    return t;
}

+ (AITheme *)forestTheme
{
    AITheme *t = [[[AITheme alloc] init] autorelease];
    t.themeId = AIThemeForest;
    t.isDark = YES;
    t.background = [AIHexColor(0x0F1F18) retain];
    t.surface = [AIHexColor(0x0A1712) retain];
    t.barText = [AIHexColor(0xE3F5EC) retain];
    t.textPrimary = [AIHexColor(0xE3F5EC) retain];
    t.textSecondary = [AIHexColor(0x9EC4B2) retain];
    t.accent = [AIHexColor(0x10B981) retain];
    t.onAccent = [UIColor whiteColor];
    t.userBubble = [AIHexColor(0x047857) retain];
    t.userBubbleText = [UIColor whiteColor];
    t.assistantBubble = [AIHexColor(0x12291F) retain];
    t.assistantBubbleText = [AIHexColor(0xE3F5EC) retain];
    t.bubbleBorder = [AIHexColor(0x21493A) retain];
    t.inputBackground = [AIHexColor(0x173327) retain];
    t.inputText = [AIHexColor(0xFFFFFF) retain];
    t.inputBorder = [AIHexColor(0x235242) retain];
    t.codeBackground = [AIHexColor(0x081510) retain];
    t.codeText = [AIHexColor(0x6EE7B7) retain];
    t.buttonBackground = [AIHexColor(0x153326) retain];
    t.separator = [AIHexColor(0x1D3D2F) retain];
    return t;
}

+ (void)applyToNavigationBar:(UINavigationBar *)bar theme:(AITheme *)theme
{
    if (!bar || !theme) {
        return;
    }
    bar.barStyle = theme.isDark ? UIBarStyleBlack : UIBarStyleDefault;
    if ([bar respondsToSelector:@selector(setBarTintColor:)]) {
        bar.barTintColor = theme.surface;
    }
    if ([bar respondsToSelector:@selector(setTranslucent:)]) {
        bar.translucent = NO;
    }
    bar.tintColor = theme.accent;
    if ([bar respondsToSelector:@selector(setTitleTextAttributes:)]) {
        NSDictionary *attrs = [NSDictionary dictionaryWithObjectsAndKeys:
                               theme.barText, NSForegroundColorAttributeName,
                               [UIFont boldSystemFontOfSize:17.0], NSFontAttributeName,
                               nil];
        bar.titleTextAttributes = attrs;
    }
}

+ (void)applyStatusBarStyle:(AITheme *)theme
{
    if (!theme) {
        return;
    }
    UIApplication *app = [UIApplication sharedApplication];
    if ([app respondsToSelector:@selector(setStatusBarStyle:animated:)]) {
        [app setStatusBarStyle:(theme.isDark ? UIStatusBarStyleLightContent : UIStatusBarStyleDefault) animated:YES];
    }
}

- (void)dealloc
{
    [_background release];
    [_surface release];
    [_barText release];
    [_textPrimary release];
    [_textSecondary release];
    [_accent release];
    [_onAccent release];
    [_userBubble release];
    [_userBubbleText release];
    [_assistantBubble release];
    [_assistantBubbleText release];
    [_bubbleBorder release];
    [_inputBackground release];
    [_inputText release];
    [_inputBorder release];
    [_codeBackground release];
    [_codeText release];
    [_buttonBackground release];
    [_separator release];
    [super dealloc];
}

@end
