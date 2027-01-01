#import "HistoryViewController.h"
#import "AIStore.h"
#import "AIConversation.h"
#import "AITheme.h"

@interface HistoryViewController ()
@property (nonatomic, retain) AIStore *store;
@end

@implementation HistoryViewController

- (id)initWithStore:(AIStore *)store
{
    self = [super initWithStyle:UITableViewStylePlain];
    if (self) {
        self.store = store;
        self.title = @"历史对话";
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.navigationItem.leftBarButtonItem = [[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)] autorelease];
    self.navigationItem.rightBarButtonItem = self.editButtonItem;
    UIBarButtonItem *newItem = [[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(newConversation)] autorelease];
    self.toolbarItems = [NSArray arrayWithObject:newItem];
    self.navigationController.toolbarHidden = NO;
    self.tableView.backgroundColor = [[AITheme current] background];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    AITheme *theme = [AITheme current];
    if (self.navigationController) {
        [AITheme applyToNavigationBar:self.navigationController.navigationBar theme:theme];
    }
    [AITheme applyStatusBarStyle:theme];
    self.tableView.backgroundColor = theme.background;
    [self.tableView reloadData];
}

- (void)done
{
    [self.store save];
    [self.delegate historyViewControllerDidFinish:self];
}

- (void)newConversation
{
    [self.store createConversationAndSelect];
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return [self.store.conversations count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    static NSString *identifier = @"HistoryCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier] autorelease];
    }

    AITheme *theme = [AITheme current];
    UIView *bg = [[[UIView alloc] initWithFrame:CGRectZero] autorelease];
    bg.backgroundColor = theme.surface;
    cell.backgroundView = bg;
    cell.backgroundColor = theme.surface;
    cell.textLabel.textColor = theme.textPrimary;
    cell.textLabel.backgroundColor = [UIColor clearColor];
    cell.detailTextLabel.textColor = theme.textSecondary;
    cell.detailTextLabel.backgroundColor = [UIColor clearColor];

    AIConversation *conversation = [self.store.conversations objectAtIndex:indexPath.row];
    cell.textLabel.text = conversation.title ?: @"新对话";
    NSDateFormatter *formatter = [[[NSDateFormatter alloc] init] autorelease];
    [formatter setDateFormat:@"yyyy-MM-dd HH:mm"];
    cell.detailTextLabel.text = [formatter stringFromDate:conversation.updatedAt ?: [NSDate date]];
    BOOL isCurrent = [conversation.conversationId isEqualToString:self.store.currentConversationId];
    cell.accessoryType = isCurrent ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    if ([cell respondsToSelector:@selector(setTintColor:)]) {
        cell.tintColor = theme.accent;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    AIConversation *conversation = [self.store.conversations objectAtIndex:indexPath.row];
    [self.store selectConversation:conversation];
    [self.tableView reloadData];
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (editingStyle == UITableViewCellEditingStyleDelete) {
        [self.store deleteConversationAtIndex:indexPath.row];
        [self.tableView reloadData];
    }
}

- (void)dealloc
{
    [_store release];
    [super dealloc];
}

@end
