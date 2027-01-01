#import "SettingsViewController.h"
#import "AIConfig.h"
#import "AIClient.h"
#import "AIUtilities.h"
#import "AITheme.h"

static NSString *const AIModelsCacheKey = @"AIModelsCacheByBase";

@interface SettingsViewController ()
@property (nonatomic, retain) AIConfig *config;
@property (nonatomic, retain) UITextField *baseURLField;
@property (nonatomic, retain) UITextField *apiKeyField;
@property (nonatomic, retain) UITextField *modelField;
@property (nonatomic, retain) UISegmentedControl *providerControl;
@property (nonatomic, retain) UISegmentedControl *effortControl;
@property (nonatomic, retain) UISegmentedControl *themeControl;
@property (nonatomic, retain) UISegmentedControl *fontSizeControl;
@property (nonatomic, retain) UISwitch *webSwitch;
@property (nonatomic, retain) UISwitch *imageSwitch;
@property (nonatomic, retain) UISwitch *reasoningSwitch;
@property (nonatomic, retain) UISwitch *toolSwitch;
@property (nonatomic, retain) NSArray *models;
@property (nonatomic, retain) AIClient *client;
@property (nonatomic, assign) BOOL loadingModels;
@end

@implementation SettingsViewController

- (id)initWithConfig:(AIConfig *)config
{
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) {
        self.config = [[config copy] autorelease];
        self.models = [NSArray array];
        self.client = [[[AIClient alloc] init] autorelease];
        self.title = @"设置";
        [self loadCachedModels];
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.navigationItem.leftBarButtonItem = [[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)] autorelease];
    self.navigationItem.rightBarButtonItem = [[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemSave target:self action:@selector(save)] autorelease];
    if ([self.tableView respondsToSelector:@selector(setBackgroundView:)]) {
        self.tableView.backgroundView = nil;
    }

    self.providerControl = [[[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"Responses", @"Chat", @"Anthropic", nil]] autorelease];
    NSInteger providerIndex = (NSInteger)self.config.providerMode;
    if (providerIndex < 0 || providerIndex > 2) providerIndex = 0;
    self.providerControl.selectedSegmentIndex = providerIndex;
    self.providerControl.segmentedControlStyle = UISegmentedControlStyleBar;
    [self.providerControl addTarget:self action:@selector(providerChanged) forControlEvents:UIControlEventValueChanged];

    self.baseURLField = [self textFieldWithPlaceholder:@"https://your-host（不含 /v1）"];
    self.baseURLField.text = self.config.baseURL;
    self.baseURLField.keyboardType = UIKeyboardTypeURL;

    self.apiKeyField = [self textFieldWithPlaceholder:@"API Key"];
    self.apiKeyField.secureTextEntry = YES;
    self.apiKeyField.text = [self.config activeAPIKey];

    self.modelField = [self textFieldWithPlaceholder:@"模型 ID"];
    self.modelField.text = self.config.model;

    self.effortControl = [[[UISegmentedControl alloc] initWithItems:[NSArray arrayWithObjects:@"无", @"极低", @"低", @"中", @"高", @"极高", nil]] autorelease];
    NSArray *values = [AIConfig effortValues];
    NSUInteger effortIndex = [values indexOfObject:self.config.reasoningEffort ?: @"medium"];
    self.effortControl.selectedSegmentIndex = effortIndex == NSNotFound ? 3 : effortIndex;
    self.effortControl.segmentedControlStyle = UISegmentedControlStyleBar;

    self.webSwitch = [[[UISwitch alloc] initWithFrame:CGRectZero] autorelease];
    self.webSwitch.on = self.config.webSearchEnabled;
    self.imageSwitch = [[[UISwitch alloc] initWithFrame:CGRectZero] autorelease];
    self.imageSwitch.on = self.config.imageGenerationEnabled;
    self.reasoningSwitch = [[[UISwitch alloc] initWithFrame:CGRectZero] autorelease];
    self.reasoningSwitch.on = self.config.showReasoning;
    self.toolSwitch = [[[UISwitch alloc] initWithFrame:CGRectZero] autorelease];
    self.toolSwitch.on = self.config.toolsEnabled;

    self.themeControl = [[[UISegmentedControl alloc] initWithItems:[AITheme themeTitles]] autorelease];
    NSInteger themeIndex = self.config.themeId;
    if (themeIndex < 0 || themeIndex >= (NSInteger)[AITheme themeTitles].count) themeIndex = 0;
    self.themeControl.selectedSegmentIndex = themeIndex;
    self.themeControl.segmentedControlStyle = UISegmentedControlStyleBar;
    [self.themeControl addTarget:self action:@selector(themeChanged) forControlEvents:UIControlEventValueChanged];

    self.fontSizeControl = [[[UISegmentedControl alloc] initWithItems:[AIConfig fontSizeTitles]] autorelease];
    NSInteger fontIndex = self.config.fontSizeIndex;
    if (fontIndex < 0 || fontIndex > 3) fontIndex = 1;
    self.fontSizeControl.selectedSegmentIndex = fontIndex;
    self.fontSizeControl.segmentedControlStyle = UISegmentedControlStyleBar;
    [self.fontSizeControl addTarget:self action:@selector(fontSizeChanged) forControlEvents:UIControlEventValueChanged];

    [self syncToolSwitches];
    [self applyTheme];

    // Auto-load the model list once when nothing is cached yet.
    if ([self.models count] == 0 &&
        [AITrimmedString(self.config.baseURL) length] > 0 &&
        [[self.config activeAPIKey] length] > 0) {
        [self fetchModelsAuto:YES];
    }
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self applyTheme];
}

- (UITextField *)textFieldWithPlaceholder:(NSString *)placeholder
{
    UITextField *field = [[[UITextField alloc] initWithFrame:CGRectZero] autorelease];
    field.placeholder = placeholder;
    field.borderStyle = UITextBorderStyleNone;
    field.backgroundColor = [UIColor clearColor];
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    field.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    field.font = [UIFont systemFontOfSize:16.0];
    return field;
}

#pragma mark - Theme

- (AITheme *)theme
{
    return [AITheme themeWithId:(AIThemeId)self.config.themeId];
}

- (void)applyTheme
{
    AITheme *t = [self theme];
    if (self.navigationController) {
        [AITheme applyToNavigationBar:self.navigationController.navigationBar theme:t];
    }
    [AITheme applyStatusBarStyle:t];
    self.tableView.backgroundColor = t.background;

    UIKeyboardAppearance appearance = t.isDark ? UIKeyboardAppearanceDark : UIKeyboardAppearanceDefault;
    NSArray *fields = [NSArray arrayWithObjects:self.baseURLField, self.apiKeyField, self.modelField, nil];
    for (UITextField *field in fields) {
        field.textColor = t.inputText;
        if ([field respondsToSelector:@selector(setKeyboardAppearance:)]) {
            field.keyboardAppearance = appearance;
        }
        if ([field respondsToSelector:@selector(setTintColor:)]) {
            field.tintColor = t.accent;
        }
    }
    NSArray *switches = [NSArray arrayWithObjects:self.webSwitch, self.imageSwitch, self.reasoningSwitch, self.toolSwitch, nil];
    for (UISwitch *sw in switches) {
        if ([sw respondsToSelector:@selector(setOnTintColor:)]) {
            sw.onTintColor = t.accent;
        }
    }
    NSArray *segments = [NSArray arrayWithObjects:self.providerControl, self.effortControl, self.themeControl, self.fontSizeControl, nil];
    for (UISegmentedControl *seg in segments) {
        if ([seg respondsToSelector:@selector(setTintColor:)]) {
            seg.tintColor = t.accent;
        }
    }
    [self.tableView reloadData];
}

- (void)themeChanged
{
    self.config.themeId = self.themeControl.selectedSegmentIndex;
    [self applyTheme];
}

- (void)fontSizeChanged
{
    self.config.fontSizeIndex = self.fontSizeControl.selectedSegmentIndex;
    [self.tableView reloadData];
}

#pragma mark - Actions

- (void)cancel
{
    [self.delegate settingsViewControllerDidCancel:self];
}

- (void)save
{
    [self persistVisibleFields];
    AIConfig *shared = [AIConfig sharedConfig];
    shared.providerMode = self.config.providerMode;
    shared.baseURL = self.config.baseURL;
    shared.openAIKey = self.config.openAIKey;
    shared.anthropicKey = self.config.anthropicKey;
    shared.model = self.config.model;
    shared.reasoningEffort = self.config.reasoningEffort;
    shared.webSearchEnabled = self.config.webSearchEnabled;
    shared.imageGenerationEnabled = self.config.imageGenerationEnabled;
    shared.themeId = self.config.themeId;
    shared.fontSizeIndex = self.config.fontSizeIndex;
    shared.showReasoning = self.config.showReasoning;
    shared.toolsEnabled = self.config.toolsEnabled;
    [shared save];
    [self.delegate settingsViewControllerDidSave:self];
}

- (void)providerChanged
{
    [self persistVisibleFields];
    self.config.providerMode = self.providerControl.selectedSegmentIndex;
    self.apiKeyField.text = [self.config activeAPIKey];
    [self syncToolSwitches];
    [self.tableView reloadData];
}

- (void)syncToolSwitches
{
    BOOL enabled = (self.config.providerMode == AIProviderOpenAIResponses);
    self.webSwitch.enabled = enabled;
    self.imageSwitch.enabled = enabled;
    self.webSwitch.alpha = enabled ? 1.0 : 0.45;
    self.imageSwitch.alpha = enabled ? 1.0 : 0.45;
}

- (void)persistVisibleFields
{
    self.config.baseURL = AITrimmedString(self.baseURLField.text);
    self.config.model = AITrimmedString(self.modelField.text);
    if (self.config.providerMode == AIProviderAnthropicMessages) {
        self.config.anthropicKey = AITrimmedString(self.apiKeyField.text);
    } else {
        self.config.openAIKey = AITrimmedString(self.apiKeyField.text);
    }
    NSArray *efforts = [AIConfig effortValues];
    NSInteger effortIndex = self.effortControl.selectedSegmentIndex;
    if (effortIndex >= 0 && effortIndex < (NSInteger)[efforts count]) {
        self.config.reasoningEffort = [efforts objectAtIndex:effortIndex];
    }
    self.config.webSearchEnabled = self.webSwitch.on;
    self.config.imageGenerationEnabled = self.imageSwitch.on;
    self.config.showReasoning = self.reasoningSwitch.on;
    self.config.toolsEnabled = self.toolSwitch.on;
}

#pragma mark - Model cache

- (NSString *)cacheKeyForBase:(NSString *)base
{
    NSString *key = [AITrimmedString(base) lowercaseString];
    while ([key hasSuffix:@"/"]) {
        key = [key substringToIndex:[key length] - 1];
    }
    return key;
}

- (void)loadCachedModels
{
    NSDictionary *cache = [[NSUserDefaults standardUserDefaults] objectForKey:AIModelsCacheKey];
    if (![cache isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSArray *list = [cache objectForKey:[self cacheKeyForBase:self.config.baseURL]];
    if ([list isKindOfClass:[NSArray class]]) {
        self.models = list;
    }
}

- (void)saveCachedModels:(NSArray *)models forBase:(NSString *)base
{
    NSString *key = [self cacheKeyForBase:base];
    if ([key length] == 0) {
        return;
    }
    NSDictionary *old = [[NSUserDefaults standardUserDefaults] objectForKey:AIModelsCacheKey];
    NSMutableDictionary *cache = [NSMutableDictionary dictionary];
    if ([old isKindOfClass:[NSDictionary class]]) {
        [cache addEntriesFromDictionary:old];
    }
    if ([cache count] > 12) {
        [cache removeAllObjects];
    }
    [cache setObject:(models ?: [NSArray array]) forKey:key];
    [[NSUserDefaults standardUserDefaults] setObject:cache forKey:AIModelsCacheKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)fetchModelsAuto:(BOOL)autoFetch
{
    [self persistVisibleFields];
    NSString *base = AITrimmedString(self.config.baseURL);
    if ([base length] == 0) {
        if (!autoFetch) {
            [self showAlertWithTitle:@"无法拉取" message:@"请先填写 Base URL。"];
        }
        return;
    }
    if (self.loadingModels) {
        return;
    }
    self.loadingModels = YES;
    [self.tableView reloadData];
    [self.client fetchModelsWithConfig:self.config completion:^(NSArray *models, NSError *error, NSString *rawResponse) {
        self.loadingModels = NO;
        if (error) {
            if (!autoFetch) {
                NSString *message = [error localizedDescription] ?: @"拉取失败";
                if ([rawResponse length]) {
                    message = [rawResponse length] > 800 ? [rawResponse substringToIndex:800] : rawResponse;
                }
                [self showAlertWithTitle:@"模型拉取失败" message:message];
            }
        } else {
            self.models = models ?: [NSArray array];
            [self saveCachedModels:self.models forBase:base];
        }
        [self.tableView reloadData];
    }];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message
{
    UIAlertView *alert = [[[UIAlertView alloc] initWithTitle:title message:message delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] autorelease];
    [alert show];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return 4;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if (section == 0) return 3;
    if (section == 1) return 2 + (NSInteger)[self.models count];
    if (section == 2) return 5;
    return 2;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    if (section == 0) return @"接口";
    if (section == 1) return @"模型";
    if (section == 2) return @"能力";
    return @"外观";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    if (section == 2) {
        return @"工具调用开启后，模型可在本机调用：时间、计算器、必应网页搜索、网页抓取、本地备忘（保存/读取/列出/删除）。网页搜索与抓取由设备直接联网。Anthropic 格式开启工具时不同时发送思考参数。";
    }
    return nil;
}

- (void)addGlobalRow:(NSInteger)row model:(NSString *)model cell:(UITableViewCell *)cell theme:(AITheme *)t
{
    BOOL isCurrent = [model isEqualToString:AITrimmedString(self.modelField.text)];
    cell.textLabel.text = model;
    cell.textLabel.font = [UIFont systemFontOfSize:15.0];
    cell.textLabel.adjustsFontSizeToFitWidth = YES;
    cell.textLabel.minimumScaleFactor = 0.6;
    cell.textLabel.textColor = isCurrent ? t.accent : t.textPrimary;
    cell.selectionStyle = UITableViewCellSelectionStyleBlue;
    if (isCurrent) {
        cell.accessoryType = UITableViewCellAccessoryCheckmark;
        if ([cell respondsToSelector:@selector(setTintColor:)]) {
            cell.tintColor = t.accent;
        }
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    AITheme *t = [self theme];
    UITableViewCell *cell = [[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil] autorelease];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UIView *bg = [[[UIView alloc] initWithFrame:CGRectZero] autorelease];
    bg.backgroundColor = t.surface;
    cell.backgroundView = bg;
    cell.backgroundColor = t.surface;
    cell.textLabel.textColor = t.textPrimary;
    cell.textLabel.backgroundColor = [UIColor clearColor];
    cell.detailTextLabel.textColor = t.textSecondary;

    CGFloat tableWidth = tableView.bounds.size.width;
    if (tableWidth < 320.0) {
        tableWidth = 768.0;
    }
    // Grouped table cells are inset from the table edges; keep conservative right margin
    // so controls fit in both portrait and landscape without relying on cell layout timing.
    CGFloat controlX = 128.0;
    CGFloat controlWidth = MAX(160.0, tableWidth - 240.0);

    if (indexPath.section == 0 && indexPath.row == 0) {
        cell.textLabel.text = @"格式";
        self.providerControl.frame = CGRectMake(controlX, 6.0, controlWidth, 32.0);
        [cell.contentView addSubview:self.providerControl];
    } else if (indexPath.section == 0 && indexPath.row == 1) {
        cell.textLabel.text = @"地址";
        self.baseURLField.frame = CGRectMake(controlX, 7.0, controlWidth, 31.0);
        self.baseURLField.textColor = t.inputText;
        [cell.contentView addSubview:self.baseURLField];
    } else if (indexPath.section == 0 && indexPath.row == 2) {
        cell.textLabel.text = @"密钥";
        self.apiKeyField.frame = CGRectMake(controlX, 7.0, controlWidth, 31.0);
        self.apiKeyField.textColor = t.inputText;
        [cell.contentView addSubview:self.apiKeyField];
    } else if (indexPath.section == 1 && indexPath.row == 0) {
        cell.textLabel.text = @"当前";
        self.modelField.frame = CGRectMake(controlX, 7.0, controlWidth, 31.0);
        self.modelField.textColor = t.inputText;
        [cell.contentView addSubview:self.modelField];
    } else if (indexPath.section == 1 && indexPath.row == 1) {
        cell.textLabel.text = self.loadingModels ? @"正在拉取..." : @"刷新模型列表";
        cell.selectionStyle = UITableViewCellSelectionStyleBlue;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.textLabel.textColor = t.accent;
    } else if (indexPath.section == 1) {
        NSString *model = [self.models objectAtIndex:indexPath.row - 2];
        [self addGlobalRow:indexPath.row - 2 model:model cell:cell theme:t];
    } else if (indexPath.section == 2 && indexPath.row == 0) {
        cell.textLabel.text = @"思考强度";
        self.effortControl.frame = CGRectMake(controlX, 6.0, controlWidth, 32.0);
        [cell.contentView addSubview:self.effortControl];
    } else if (indexPath.section == 2 && indexPath.row == 1) {
        cell.textLabel.text = @"显示思考过程";
        cell.accessoryView = self.reasoningSwitch;
    } else if (indexPath.section == 2 && indexPath.row == 2) {
        cell.textLabel.text = @"网页搜索（Responses）";
        cell.textLabel.font = [UIFont systemFontOfSize:15.0];
        cell.accessoryView = self.webSwitch;
    } else if (indexPath.section == 2 && indexPath.row == 3) {
        cell.textLabel.text = @"画图（Responses）";
        cell.textLabel.font = [UIFont systemFontOfSize:15.0];
        cell.accessoryView = self.imageSwitch;
    } else if (indexPath.section == 2 && indexPath.row == 4) {
        cell.textLabel.text = @"工具调用";
        cell.accessoryView = self.toolSwitch;
    } else if (indexPath.section == 3 && indexPath.row == 0) {
        cell.textLabel.text = @"主题";
        self.themeControl.frame = CGRectMake(controlX, 6.0, controlWidth, 32.0);
        [cell.contentView addSubview:self.themeControl];
    } else if (indexPath.section == 3 && indexPath.row == 1) {
        cell.textLabel.text = @"字号";
        self.fontSizeControl.frame = CGRectMake(controlX, 6.0, controlWidth, 32.0);
        [cell.contentView addSubview:self.fontSizeControl];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 1 && indexPath.row == 1 && !self.loadingModels) {
        [self fetchModelsAuto:NO];
    } else if (indexPath.section == 1 && indexPath.row >= 2) {
        self.modelField.text = [self.models objectAtIndex:indexPath.row - 2];
        [self.tableView reloadData];
    }
}

- (void)dealloc
{
    [_config release];
    [_baseURLField release];
    [_apiKeyField release];
    [_modelField release];
    [_providerControl release];
    [_effortControl release];
    [_themeControl release];
    [_fontSizeControl release];
    [_webSwitch release];
    [_imageSwitch release];
    [_reasoningSwitch release];
    [_toolSwitch release];
    [_models release];
    [_client release];
    [super dealloc];
}

@end
