#import "ChatViewController.h"
#import "AIStore.h"
#import "AIConversation.h"
#import "AIMessage.h"
#import "AIClient.h"
#import "AITool.h"
#import "AIConfig.h"
#import "AIUtilities.h"
#import "AITheme.h"
#import "MessageCell.h"
#import <QuartzCore/QuartzCore.h>

static const NSInteger AIMaxToolRounds = 5;

@interface ChatViewController ()
@property (nonatomic, retain) UITableView *tableView;
@property (nonatomic, retain) UIView *inputBar;
@property (nonatomic, retain) UITextView *inputViewText;
@property (nonatomic, retain) UIButton *sendButton;
@property (nonatomic, retain) UIButton *imageButton;
@property (nonatomic, retain) UIImageView *attachPreview;
@property (nonatomic, retain) UILabel *statusLabel;
@property (nonatomic, retain) AIClient *client;
@property (nonatomic, retain) AIStore *store;
@property (nonatomic, copy) NSString *attachedImageBase64;
@property (nonatomic, copy) NSString *attachedImageMimeType;
@property (nonatomic, retain) UIPopoverController *imagePopover;
@property (nonatomic, retain) UIScrollView *imageScrollView;
@property (nonatomic, retain) UIImageView *largeImageView;
@property (nonatomic, retain) UIImage *presentedImage;
@property (nonatomic, assign) BOOL sending;
@property (nonatomic, assign) NSInteger actionMessageIndex;
@property (nonatomic, assign) NSInteger pendingRegenerateIndex;
@property (nonatomic, assign) CGFloat keyboardOverlap;
@property (nonatomic, assign) BOOL streamReloadPending;
@property (nonatomic, assign) NSInteger generationToken;
@property (nonatomic, assign) NSInteger toolRoundCount;
@property (nonatomic, retain) NSArray *pendingToolCalls;
@property (nonatomic, assign) NSInteger pendingToolIndex;
@end

@implementation ChatViewController

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.86 alpha:1.0];
    self.store = [AIStore sharedStore];
    self.client = [[[AIClient alloc] init] autorelease];
    self.attachedImageMimeType = @"image/jpeg";

    self.navigationItem.leftBarButtonItem = [[[UIBarButtonItem alloc] initWithTitle:@"历史" style:UIBarButtonItemStyleBordered target:self action:@selector(showHistory)] autorelease];
    self.navigationItem.rightBarButtonItems = [NSArray arrayWithObjects:
                                               [[[UIBarButtonItem alloc] initWithTitle:@"设置" style:UIBarButtonItemStyleBordered target:self action:@selector(showSettings)] autorelease],
                                               [[[UIBarButtonItem alloc] initWithTitle:@"清空" style:UIBarButtonItemStyleBordered target:self action:@selector(clearConversation)] autorelease],
                                               nil];

    self.statusLabel = [[[UILabel alloc] initWithFrame:CGRectZero] autorelease];
    self.statusLabel.backgroundColor = [UIColor clearColor];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.font = [UIFont boldSystemFontOfSize:16.0];
    self.navigationItem.titleView = self.statusLabel;

    self.tableView = [[[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain] autorelease];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.backgroundColor = [UIColor clearColor];
    [self.view addSubview:self.tableView];

    self.inputBar = [[[UIView alloc] initWithFrame:CGRectZero] autorelease];
    [self.view addSubview:self.inputBar];

    self.imageButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.imageButton setTitle:@"图片" forState:UIControlStateNormal];
    [self.imageButton addTarget:self action:@selector(chooseImage) forControlEvents:UIControlEventTouchUpInside];
    [self.inputBar addSubview:self.imageButton];

    self.attachPreview = [[[UIImageView alloc] initWithFrame:CGRectZero] autorelease];
    self.attachPreview.backgroundColor = [UIColor clearColor];
    self.attachPreview.contentMode = UIViewContentModeScaleAspectFill;
    self.attachPreview.clipsToBounds = YES;
    self.attachPreview.layer.cornerRadius = 5.0;
    self.attachPreview.hidden = YES;
    [self.inputBar addSubview:self.attachPreview];

    self.inputViewText = [[[UITextView alloc] initWithFrame:CGRectZero] autorelease];
    self.inputViewText.font = [UIFont systemFontOfSize:17.0];
    self.inputViewText.keyboardType = UIKeyboardTypeDefault;
    self.inputViewText.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.inputViewText.autocorrectionType = UITextAutocorrectionTypeDefault;
    self.inputViewText.layer.cornerRadius = 6.0;
    self.inputViewText.layer.borderWidth = 1.0;
    self.inputViewText.delegate = self;
    [self.inputBar addSubview:self.inputViewText];

    self.sendButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.sendButton setTitle:@"发送" forState:UIControlStateNormal];
    [self.sendButton addTarget:self action:@selector(sendMessage) forControlEvents:UIControlEventTouchUpInside];
    [self.inputBar addSubview:self.sendButton];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillShow:) name:UIKeyboardWillShowNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardWillHide:) name:UIKeyboardWillHideNotification object:nil];

    [self applyTheme];
    [self refreshSendingState];
    [self updateTitle];
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self applyTheme];
    [self updateTitle];
}

- (void)viewWillLayoutSubviews
{
    [super viewWillLayoutSubviews];
    [self layoutChatViews];
}

#pragma mark - Theme

- (void)applyTheme
{
    AITheme *theme = [AITheme current];
    if (self.navigationController) {
        [AITheme applyToNavigationBar:self.navigationController.navigationBar theme:theme];
    }
    [AITheme applyStatusBarStyle:theme];

    self.view.backgroundColor = theme.background;
    self.tableView.backgroundColor = theme.background;
    self.inputBar.backgroundColor = theme.surface;

    self.statusLabel.textColor = theme.textSecondary;

    self.inputViewText.backgroundColor = theme.inputBackground;
    self.inputViewText.textColor = theme.inputText;
    self.inputViewText.layer.borderColor = [theme.inputBorder CGColor];
    if ([self.inputViewText respondsToSelector:@selector(setKeyboardAppearance:)]) {
        self.inputViewText.keyboardAppearance = theme.isDark ? UIKeyboardAppearanceDark : UIKeyboardAppearanceDefault;
    }

    [self updateControlAppearance];
}

- (void)updateControlAppearance
{
    AITheme *theme = [AITheme current];

    self.sendButton.backgroundColor = self.sending ? [UIColor colorWithRed:0.86 green:0.22 blue:0.22 alpha:1.0] : theme.accent;
    self.sendButton.layer.cornerRadius = 8.0;
    self.sendButton.clipsToBounds = YES;
    [self.sendButton setTitleColor:theme.onAccent forState:UIControlStateNormal];
    [self.sendButton setTitleColor:[theme.onAccent colorWithAlphaComponent:0.7] forState:UIControlStateDisabled];
    self.sendButton.titleLabel.font = [UIFont boldSystemFontOfSize:16.0];

    self.imageButton.backgroundColor = theme.buttonBackground;
    self.imageButton.layer.cornerRadius = 8.0;
    self.imageButton.clipsToBounds = YES;
    [self.imageButton setTitleColor:theme.textPrimary forState:UIControlStateNormal];
    [self.imageButton setTitleColor:[theme.textSecondary colorWithAlphaComponent:0.6] forState:UIControlStateDisabled];
    self.imageButton.titleLabel.font = [UIFont systemFontOfSize:15.0];
}

- (void)refreshSendingState
{
    self.sendButton.enabled = YES;
    self.imageButton.enabled = !self.sending;
    self.imageButton.alpha = self.sending ? 0.5 : 1.0;
    [self.sendButton setTitle:(self.sending ? @"停止" : @"发送") forState:UIControlStateNormal];
    [self updateControlAppearance];
}

#pragma mark - Layout

- (void)layoutChatViews
{
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    CGFloat inputHeight = 92.0;
    CGFloat visibleHeight = MAX(inputHeight, height - self.keyboardOverlap);
    self.inputBar.frame = CGRectMake(0, visibleHeight - inputHeight, width, inputHeight);
    self.tableView.frame = CGRectMake(0, 0, width, MAX(0.0, visibleHeight - inputHeight));

    CGFloat previewWidth = [self.attachedImageBase64 length] ? 58.0 : 0.0;
    self.imageButton.frame = CGRectMake(10.0, 15.0, 62.0, 44.0);
    self.attachPreview.frame = CGRectMake(78.0, 15.0, previewWidth, 58.0);
    CGFloat textX = 78.0 + previewWidth + (previewWidth > 0 ? 8.0 : 0.0);
    self.sendButton.frame = CGRectMake(width - 76.0, 15.0, 66.0, 44.0);
    self.inputViewText.frame = CGRectMake(textX, 10.0, width - textX - 86.0, 66.0);
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)interfaceOrientation
{
    return YES;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations
{
    return UIInterfaceOrientationMaskAll;
}

- (void)keyboardWillShow:(NSNotification *)notification
{
    NSDictionary *info = [notification userInfo];
    NSValue *frameValue = [info objectForKey:UIKeyboardFrameEndUserInfoKey];
    CGRect keyboardFrame = [frameValue CGRectValue];
    CGRect keyboardInView = [self.view convertRect:keyboardFrame fromView:nil];
    CGFloat overlap = CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(keyboardInView);
    self.keyboardOverlap = MAX(0.0, overlap);
    [self animateKeyboardLayoutWithNotification:notification];
}

- (void)keyboardWillHide:(NSNotification *)notification
{
    self.keyboardOverlap = 0.0;
    [self animateKeyboardLayoutWithNotification:notification];
}

- (void)animateKeyboardLayoutWithNotification:(NSNotification *)notification
{
    NSDictionary *info = [notification userInfo];
    NSTimeInterval duration = [[info objectForKey:UIKeyboardAnimationDurationUserInfoKey] doubleValue];
    NSInteger curve = [[info objectForKey:UIKeyboardAnimationCurveUserInfoKey] integerValue];

    [UIView beginAnimations:nil context:nil];
    [UIView setAnimationDuration:duration > 0.0 ? duration : 0.25];
    [UIView setAnimationCurve:(UIViewAnimationCurve)curve];
    [self layoutChatViews];
    [UIView commitAnimations];
    [self scrollToBottomAnimated:NO];
}

- (void)updateTitle
{
    AIConfig *config = [AIConfig sharedConfig];
    NSString *model = [config.model length] ? config.model : @"未选模型";
    self.statusLabel.text = [NSString stringWithFormat:@"%@  %@", [config providerTitle], model];
}

- (AIConversation *)conversation
{
    return [self.store currentConversation];
}

#pragma mark - Actions

- (void)showSettings
{
    [self stopGeneratingIfNeeded];
    SettingsViewController *settings = [[[SettingsViewController alloc] initWithConfig:[AIConfig sharedConfig]] autorelease];
    settings.delegate = self;
    UINavigationController *nav = [[[UINavigationController alloc] initWithRootViewController:settings] autorelease];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentModalViewController:nav animated:YES];
}

- (void)showHistory
{
    [self stopGeneratingIfNeeded];
    HistoryViewController *history = [[[HistoryViewController alloc] initWithStore:self.store] autorelease];
    history.delegate = self;
    UINavigationController *nav = [[[UINavigationController alloc] initWithRootViewController:history] autorelease];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentModalViewController:nav animated:YES];
}

- (void)clearConversation
{
    [self stopGeneratingIfNeeded];
    UIActionSheet *sheet = [[[UIActionSheet alloc] initWithTitle:@"清空当前对话？" delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:@"清空" otherButtonTitles:nil] autorelease];
    sheet.tag = 200;
    [sheet showInView:self.view];
}

#pragma mark - Sending

- (void)sendMessage
{
    if (self.sending) {
        [self stopGeneration];
        return;
    }
    NSString *text = AITrimmedString(self.inputViewText.text);
    if (![text length] && ![self.attachedImageBase64 length]) {
        return;
    }

    AIConversation *conversation = [self conversation];
    AIMessage *user = [AIMessage messageWithRole:@"user" text:text];
    user.imageBase64 = self.attachedImageBase64;
    user.imageMimeType = self.attachedImageMimeType ?: @"image/jpeg";
    [conversation.messages addObject:user];
    conversation.updatedAt = [NSDate date];
    [conversation refreshTitle];
    [self.store save];

    self.inputViewText.text = @"";
    self.attachedImageBase64 = nil;
    self.attachPreview.image = nil;
    self.attachPreview.hidden = YES;
    [self.view setNeedsLayout];
    [self.tableView reloadData];
    [self scrollToBottomAnimated:YES];

    [self beginGeneration];
}

- (void)beginGeneration
{
    self.generationToken += 1;
    self.toolRoundCount = 0;
    self.pendingToolCalls = nil;
    self.pendingToolIndex = 0;
    [self startRequestRoundWithToken:self.generationToken];
}

- (void)startRequestRoundWithToken:(NSInteger)token
{
    if (token != self.generationToken) {
        return;
    }
    AIConversation *conversation = [self conversation];
    NSArray *messagesForRequest = [NSArray arrayWithArray:conversation.messages];
    if ([messagesForRequest count] == 0) {
        return;
    }
    AIMessage *assistant = [AIMessage messageWithRole:@"assistant" text:@""];
    [conversation.messages addObject:assistant];
    self.sending = YES;
    [self refreshSendingState];
    [self.tableView reloadData];
    [self scrollToBottomAnimated:YES];

    AIConfig *config = [AIConfig sharedConfig];
    [self.client sendMessages:messagesForRequest
                       config:config
                        delta:^(NSString *delta) {
                            if (token != self.generationToken || !self.sending) {
                                return;
                            }
                            assistant.text = [assistant.text stringByAppendingString:delta];
                            assistant.date = [NSDate date];
                            [self scheduleStreamReload];
                        }
                    reasoning:^(NSString *delta) {
                        if (token != self.generationToken || !self.sending) {
                            return;
                        }
                        assistant.reasoning = [assistant.reasoning stringByAppendingString:delta];
                        assistant.date = [NSDate date];
                        [self scheduleStreamReload];
                    }
                        image:^(NSString *base64Image) {
                            if (token != self.generationToken || !self.sending) {
                                return;
                            }
                            assistant.imageBase64 = base64Image;
                            assistant.imageMimeType = @"image/png";
                            assistant.date = [NSDate date];
                            [self scheduleStreamReload];
                        }
                    toolCalls:^(NSArray *toolCallsSnapshot) {
                        if (token != self.generationToken || !self.sending) {
                            return;
                        }
                        assistant.toolCalls = toolCallsSnapshot;
                        assistant.date = [NSDate date];
                        [self scheduleStreamReload];
                    }
                   completion:^(NSError *error, NSString *finalText, NSString *finalReasoning, NSString *base64Image, NSArray *toolCalls, NSString *rawResponse) {
                       if (token != self.generationToken || !self.sending) {
                           return;
                       }
                       [self cancelScheduledStreamReload];
                       if ([finalReasoning length]) {
                           assistant.reasoning = finalReasoning;
                       }
                       if ([base64Image length]) {
                           assistant.imageBase64 = base64Image;
                           assistant.imageMimeType = @"image/png";
                       }
                       if (error) {
                           // Partial tool calls from an interrupted stream cannot be completed.
                           assistant.toolCalls = nil;
                           NSString *message = [error localizedDescription] ?: @"请求失败";
                           if ([assistant.text length] == 0 && [assistant.reasoning length] == 0) {
                               assistant.text = [NSString stringWithFormat:@"请求失败：%@", message];
                           } else {
                               assistant.text = [assistant.text stringByAppendingFormat:@"\n\n请求失败：%@", message];
                           }
                           [self finishGenerationWithConversation:conversation];
                           return;
                       }
                       if (![assistant.text length] && [finalText length]) {
                           assistant.text = finalText;
                       }
                       if ([toolCalls count]) {
                           assistant.toolCalls = toolCalls;
                           assistant.date = [NSDate date];
                           conversation.updatedAt = [NSDate date];
                           [self.store save];
                           [self.tableView reloadData];
                           [self scrollToBottomAnimated:YES];
                           if (self.toolRoundCount >= AIMaxToolRounds) {
                               NSString *notice = @"（已达到单次回复最多 5 轮工具调用，已停止继续调用）";
                               assistant.text = [assistant.text length] ? [assistant.text stringByAppendingFormat:@"\n\n%@", notice] : notice;
                               [self finishGenerationWithConversation:conversation];
                               return;
                           }
                           self.toolRoundCount += 1;
                           [self executeToolCalls:toolCalls token:token];
                           return;
                       }
                       assistant.toolCalls = nil;
                       [self finishGenerationWithConversation:conversation];
                   }];
}

- (void)scheduleNextRoundWithToken:(NSNumber *)tokenNumber
{
    NSInteger token = [tokenNumber integerValue];
    if (token != self.generationToken || !self.sending) {
        return;
    }
    [self startRequestRoundWithToken:token];
}

- (void)finishGenerationWithConversation:(AIConversation *)conversation
{
    self.sending = NO;
    self.pendingToolCalls = nil;
    self.pendingToolIndex = 0;
    conversation.updatedAt = [NSDate date];
    [self.store save];
    [self refreshSendingState];
    [self.tableView reloadData];
    [self scrollToBottomAnimated:YES];
}

- (void)executeToolCalls:(NSArray *)toolCalls token:(NSInteger)token
{
    self.pendingToolCalls = toolCalls;
    self.pendingToolIndex = 0;
    [self runNextPendingToolWithToken:token];
}

- (void)runNextPendingToolWithToken:(NSInteger)token
{
    if (token != self.generationToken || !self.sending) {
        return;
    }
    if (self.pendingToolIndex >= (NSInteger)[self.pendingToolCalls count]) {
        self.pendingToolCalls = nil;
        self.pendingToolIndex = 0;
        // Defer: this may be called synchronously from inside AIClient's completion
        // callback, and AIClient still has cleanup to do after the callback returns.
        [self performSelector:@selector(scheduleNextRoundWithToken:)
                   withObject:[NSNumber numberWithInteger:token]
                   afterDelay:0];
        return;
    }
    NSDictionary *call = [self.pendingToolCalls objectAtIndex:self.pendingToolIndex];
    NSString *callId = [call objectForKey:@"id"];
    NSString *name = [call objectForKey:@"name"];
    NSString *arguments = [call objectForKey:@"arguments"];
    if (![callId isKindOfClass:[NSString class]]) callId = @"";
    if (![name isKindOfClass:[NSString class]]) name = @"";
    if (![arguments isKindOfClass:[NSString class]]) arguments = @"";

    AIConversation *conversation = [self conversation];
    AIMessage *toolMessage = [AIMessage messageWithRole:@"tool" text:@"正在执行..."];
    toolMessage.toolCallId = callId;
    toolMessage.toolName = name;
    [conversation.messages addObject:toolMessage];
    conversation.updatedAt = [NSDate date];
    [self.tableView reloadData];
    [self scrollToBottomAnimated:YES];

    AIConfig *config = [AIConfig sharedConfig];
    if (!config.toolsEnabled) {
        toolMessage.text = @"错误：工具调用未在设置中启用。";
        toolMessage.date = [NSDate date];
        [self.store save];
        self.pendingToolIndex += 1;
        [self runNextPendingToolWithToken:token];
        return;
    }

    [AITool executeToolNamed:name
                   arguments:arguments
                  completion:^(NSString *result, BOOL isError) {
                      if (token != self.generationToken || !self.sending) {
                          return;
                      }
                      toolMessage.text = [result length] ? result : (isError ? @"工具执行失败。" : @"（无返回内容）");
                      toolMessage.date = [NSDate date];
                      conversation.updatedAt = [NSDate date];
                      [self.store save];
                      [self.tableView reloadData];
                      [self scrollToBottomAnimated:YES];
                      self.pendingToolIndex += 1;
                      [self runNextPendingToolWithToken:token];
                  }];
}

- (void)stopGeneration
{
    if (!self.sending) {
        return;
    }
    self.generationToken += 1;
    self.sending = NO;
    self.pendingToolCalls = nil;
    self.pendingToolIndex = 0;
    [self.client cancel];
    [self cancelScheduledStreamReload];

    AIConversation *conversation = [self conversation];
    AIMessage *last = [conversation.messages lastObject];
    if ([last.role isEqualToString:@"assistant"]) {
        // Tool calls without results would corrupt the history; drop partial ones.
        if ([last.toolCalls count]) {
            last.toolCalls = nil;
        }
        if (![last hasVisibleContent]) {
            last.text = @"（已停止）";
        }
        last.date = [NSDate date];
    } else if ([last.role isEqualToString:@"tool"]) {
        if ([last.text isEqualToString:@"正在执行..."]) {
            last.text = @"（已停止）";
        }
        last.date = [NSDate date];
    }
    conversation.updatedAt = [NSDate date];
    [self.store save];
    [self refreshSendingState];
    [self.tableView reloadData];
    [self scrollToBottomAnimated:NO];
}

- (void)stopGeneratingIfNeeded
{
    if (self.sending) {
        [self stopGeneration];
    }
}

- (void)scheduleStreamReload
{
    if (self.streamReloadPending) {
        return;
    }
    self.streamReloadPending = YES;
    [self performSelector:@selector(flushStreamReload:) withObject:nil afterDelay:0.10];
}

- (void)flushStreamReload:(id)unused
{
    self.streamReloadPending = NO;
    [self reloadLastMessage];
}

- (void)cancelScheduledStreamReload
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(flushStreamReload:) object:nil];
    self.streamReloadPending = NO;
}

- (BOOL)isNearBottom
{
    CGFloat offset = self.tableView.contentOffset.y;
    CGFloat visible = self.tableView.bounds.size.height;
    CGFloat content = self.tableView.contentSize.height;
    return (offset + visible >= content - 120.0);
}

- (void)reloadLastMessage
{
    NSInteger count = [[self conversation].messages count];
    if (count <= 0) {
        return;
    }
    BOOL nearBottom = [self isNearBottom];
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:count - 1 inSection:0];
    [self.tableView reloadRowsAtIndexPaths:[NSArray arrayWithObject:indexPath] withRowAnimation:UITableViewRowAnimationNone];
    if (nearBottom) {
        [self scrollToBottomAnimated:NO];
    }
}

- (void)scrollToBottomAnimated:(BOOL)animated
{
    NSInteger count = [[self conversation].messages count];
    if (count > 0) {
        NSIndexPath *indexPath = [NSIndexPath indexPathForRow:count - 1 inSection:0];
        [self.tableView scrollToRowAtIndexPath:indexPath atScrollPosition:UITableViewScrollPositionBottom animated:animated];
    }
}

#pragma mark - Image

- (void)chooseImage
{
    if (self.sending) {
        return;
    }
    UIActionSheet *sheet = [[[UIActionSheet alloc] initWithTitle:nil delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil otherButtonTitles:@"照片", @"相机", nil] autorelease];
    sheet.tag = 100;
    [sheet showInView:self.view];
}

- (void)openImagePickerWithSource:(UIImagePickerControllerSourceType)source
{
    if (![UIImagePickerController isSourceTypeAvailable:source]) {
        return;
    }
    UIImagePickerController *picker = [[[UIImagePickerController alloc] init] autorelease];
    picker.sourceType = source;
    picker.delegate = self;
    if (UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad && source == UIImagePickerControllerSourceTypePhotoLibrary) {
        self.imagePopover = [[[UIPopoverController alloc] initWithContentViewController:picker] autorelease];
        [self.imagePopover presentPopoverFromRect:self.imageButton.frame inView:self.inputBar permittedArrowDirections:UIPopoverArrowDirectionAny animated:YES];
    } else {
        [self presentModalViewController:picker animated:YES];
    }
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary *)info
{
    UIImage *image = [info objectForKey:UIImagePickerControllerOriginalImage];
    image = AIResizeImageToMaxEdge(image, 1024.0);
    NSData *data = UIImageJPEGRepresentation(image, 0.72);
    self.attachedImageBase64 = AIBase64StringFromData(data);
    self.attachedImageMimeType = @"image/jpeg";
    self.attachPreview.image = image;
    self.attachPreview.hidden = NO;

    if (self.imagePopover) {
        [self.imagePopover dismissPopoverAnimated:YES];
        self.imagePopover = nil;
    } else {
        [self dismissModalViewControllerAnimated:YES];
    }
    [self.view setNeedsLayout];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker
{
    if (self.imagePopover) {
        [self.imagePopover dismissPopoverAnimated:YES];
        self.imagePopover = nil;
    } else {
        [self dismissModalViewControllerAnimated:YES];
    }
}

#pragma mark - Table

- (CGFloat)tableWidth
{
    CGFloat width = self.tableView.bounds.size.width;
    if (width <= 0.0) {
        width = self.view.bounds.size.width;
    }
    return width > 0.0 ? width : 768.0;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return [[self conversation].messages count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    static NSString *identifier = @"MessageCell";
    MessageCell *cell = (MessageCell *)[tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[[MessageCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier] autorelease];
    }
    AIMessage *message = [[self conversation].messages objectAtIndex:indexPath.row];
    [cell configureWithMessage:message tableWidth:[self tableWidth]];
    return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
    AIMessage *message = [[self conversation].messages objectAtIndex:indexPath.row];
    return [MessageCell heightForMessage:message tableWidth:[self tableWidth]];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    self.actionMessageIndex = indexPath.row;
    AIMessage *message = [[self conversation].messages objectAtIndex:indexPath.row];
    NSArray *titles = [self actionTitlesForMessage:message];
    UIActionSheet *sheet = [[[UIActionSheet alloc] initWithTitle:nil delegate:self cancelButtonTitle:nil destructiveButtonTitle:nil otherButtonTitles:nil] autorelease];
    sheet.tag = 300;
    for (NSString *title in titles) {
        [sheet addButtonWithTitle:title];
    }
    NSInteger cancelIndex = [sheet addButtonWithTitle:@"取消"];
    sheet.cancelButtonIndex = cancelIndex;
    [sheet showInView:self.view];
}

#pragma mark - Action sheets

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex
{
    if (buttonIndex == actionSheet.cancelButtonIndex && actionSheet.cancelButtonIndex >= 0) {
        return;
    }
    if (actionSheet.tag == 100) {
        if (buttonIndex == 0) {
            [self openImagePickerWithSource:UIImagePickerControllerSourceTypePhotoLibrary];
        } else if (buttonIndex == 1) {
            [self openImagePickerWithSource:UIImagePickerControllerSourceTypeCamera];
        }
    } else if (actionSheet.tag == 200) {
        AIConversation *conversation = [self conversation];
        [conversation.messages removeAllObjects];
        conversation.updatedAt = [NSDate date];
        [self.store save];
        [self.tableView reloadData];
    } else if (actionSheet.tag == 300) {
        [self handleMessageActionAtButtonIndex:buttonIndex];
    }
}

- (NSArray *)actionTitlesForMessage:(AIMessage *)message
{
    NSMutableArray *titles = [NSMutableArray array];
    if ([message.text length]) {
        [titles addObject:@"复制文字"];
    }
    if ([message.imageBase64 length]) {
        [titles addObject:@"查看大图"];
        [titles addObject:@"保存到相册"];
        [titles addObject:@"复制图片"];
    }
    if ([self firstLinkInMessage:message]) {
        [titles addObject:@"打开链接"];
    }
    if ([message.role isEqualToString:@"assistant"] && !self.sending) {
        [titles addObject:@"重新生成"];
    }
    [titles addObject:@"分享"];
    return titles;
}

- (void)handleMessageActionAtButtonIndex:(NSInteger)buttonIndex
{
    NSInteger count = [[self conversation].messages count];
    if (self.actionMessageIndex < 0 || self.actionMessageIndex >= count) {
        return;
    }
    AIMessage *message = [[self conversation].messages objectAtIndex:self.actionMessageIndex];
    NSArray *titles = [self actionTitlesForMessage:message];
    if (buttonIndex < 0 || buttonIndex >= (NSInteger)[titles count]) {
        return;
    }
    NSString *title = [titles objectAtIndex:buttonIndex];
    if ([title isEqualToString:@"复制文字"]) {
        [UIPasteboard generalPasteboard].string = message.text;
    } else if ([title isEqualToString:@"查看大图"]) {
        UIImage *image = [self imageFromMessage:message];
        if (image) {
            [self showLargeImage:image];
        } else {
            [self showAlertWithTitle:@"图片不可用" message:@"图片数据没有成功恢复。"];
        }
    } else if ([title isEqualToString:@"保存到相册"]) {
        UIImage *image = [self imageFromMessage:message];
        if (image) {
            [self saveImageToPhotos:image];
        } else {
            [self showAlertWithTitle:@"图片不可用" message:@"图片数据没有成功恢复。"];
        }
    } else if ([title isEqualToString:@"复制图片"]) {
        UIImage *image = [self imageFromMessage:message];
        if (image) {
            [UIPasteboard generalPasteboard].image = image;
        }
    } else if ([title isEqualToString:@"打开链接"]) {
        NSString *link = [self firstLinkInMessage:message];
        if ([link length]) {
            NSURL *url = [NSURL URLWithString:link];
            if (url) {
                [[UIApplication sharedApplication] openURL:url];
            }
        }
    } else if ([title isEqualToString:@"重新生成"]) {
        self.pendingRegenerateIndex = self.actionMessageIndex;
        UIAlertView *alert = [[[UIAlertView alloc] initWithTitle:@"重新生成"
                                                         message:@"将删除这条回复及其后的消息，然后重新请求。"
                                                        delegate:self
                                               cancelButtonTitle:@"取消"
                                               otherButtonTitles:@"重新生成", nil] autorelease];
        alert.tag = 500;
        [alert show];
    } else if ([title isEqualToString:@"分享"]) {
        NSMutableArray *items = [NSMutableArray array];
        if ([message.text length]) {
            [items addObject:message.text];
        }
        if ([message.imageBase64 length]) {
            UIImage *image = [self imageFromMessage:message];
            if (image) {
                [items addObject:image];
            }
        }
        if ([items count]) {
            UIActivityViewController *activity = [[[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil] autorelease];
            [self presentModalViewController:activity animated:YES];
        }
    }
}

- (NSString *)firstLinkInMessage:(AIMessage *)message
{
    NSString *text = message.text;
    if ([text length] == 0) {
        return nil;
    }
    NSError *error = nil;
    NSDataDetector *detector = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeLink error:&error];
    if (!detector) {
        return nil;
    }
    NSTextCheckingResult *match = [detector firstMatchInString:text options:0 range:NSMakeRange(0, [text length])];
    if (match && match.URL) {
        return [match.URL absoluteString];
    }
    return nil;
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex
{
    if (alertView.tag == 500 && buttonIndex == 1) {
        [self regenerateFromIndex:self.pendingRegenerateIndex];
    }
}

- (void)regenerateFromIndex:(NSInteger)index
{
    if (self.sending) {
        return;
    }
    AIConversation *conversation = [self conversation];
    NSInteger count = [conversation.messages count];
    if (index <= 0 || index >= count) {
        return;
    }
    [conversation.messages removeObjectsInRange:NSMakeRange(index, count - index)];
    conversation.updatedAt = [NSDate date];
    [self.store save];
    [self.tableView reloadData];
    [self beginGeneration];
}

- (UIImage *)imageFromMessage:(AIMessage *)message
{
    if (![message.imageBase64 length]) {
        return nil;
    }
    NSData *data = AIDataFromBase64String(message.imageBase64);
    return data ? [UIImage imageWithData:data] : nil;
}

- (void)showLargeImage:(UIImage *)image
{
    UIViewController *viewer = [[[UIViewController alloc] init] autorelease];
    viewer.title = @"图片";
    viewer.view.backgroundColor = [UIColor blackColor];

    UIScrollView *scrollView = [[[UIScrollView alloc] initWithFrame:viewer.view.bounds] autorelease];
    scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scrollView.backgroundColor = [UIColor blackColor];
    scrollView.minimumZoomScale = 1.0;
    scrollView.maximumZoomScale = 4.0;
    scrollView.delegate = self;
    [viewer.view addSubview:scrollView];

    UIImageView *imageView = [[[UIImageView alloc] initWithImage:image] autorelease];
    imageView.frame = scrollView.bounds;
    imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    imageView.contentMode = UIViewContentModeScaleAspectFit;
    [scrollView addSubview:imageView];

    self.imageScrollView = scrollView;
    self.largeImageView = imageView;
    self.presentedImage = image;

    viewer.navigationItem.leftBarButtonItem = [[[UIBarButtonItem alloc] initWithTitle:@"关闭" style:UIBarButtonItemStyleBordered target:self action:@selector(dismissImageViewer)] autorelease];
    viewer.navigationItem.rightBarButtonItem = [[[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleBordered target:self action:@selector(savePresentedImage)] autorelease];

    UINavigationController *nav = [[[UINavigationController alloc] initWithRootViewController:viewer] autorelease];
    nav.navigationBar.barStyle = UIBarStyleBlackOpaque;
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentModalViewController:nav animated:YES];
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView
{
    if (scrollView == self.imageScrollView) {
        return self.largeImageView;
    }
    return nil;
}

- (void)dismissImageViewer
{
    self.imageScrollView = nil;
    self.largeImageView = nil;
    self.presentedImage = nil;
    [self dismissModalViewControllerAnimated:YES];
}

- (void)savePresentedImage
{
    if (self.presentedImage) {
        [self saveImageToPhotos:self.presentedImage];
    }
}

- (void)saveImageToPhotos:(UIImage *)image
{
    UIImageWriteToSavedPhotosAlbum(image, self, @selector(image:didFinishSavingWithError:contextInfo:), NULL);
}

- (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo
{
    if (error) {
        [self showAlertWithTitle:@"保存失败" message:[error localizedDescription]];
    } else {
        [self showAlertWithTitle:@"已保存" message:@"图片已保存到相册。"];
    }
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message
{
    UIAlertView *alert = [[[UIAlertView alloc] initWithTitle:title message:message delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] autorelease];
    [alert show];
}

#pragma mark - Delegates

- (void)settingsViewControllerDidSave:(SettingsViewController *)controller
{
    [self dismissModalViewControllerAnimated:YES];
    [self applyTheme];
    [self updateTitle];
    [self refreshSendingState];
    [self.tableView reloadData];
    [self scrollToBottomAnimated:NO];
}

- (void)settingsViewControllerDidCancel:(SettingsViewController *)controller
{
    [self dismissModalViewControllerAnimated:YES];
    [self applyTheme];
    [self updateTitle];
}

- (void)historyViewControllerDidFinish:(HistoryViewController *)controller
{
    [self dismissModalViewControllerAnimated:YES];
    [self applyTheme];
    [self.tableView reloadData];
    [self scrollToBottomAnimated:NO];
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self.client cancel];
    [_tableView release];
    [_inputBar release];
    [_inputViewText release];
    [_sendButton release];
    [_imageButton release];
    [_attachPreview release];
    [_statusLabel release];
    [_client release];
    [_store release];
    [_attachedImageBase64 release];
    [_attachedImageMimeType release];
    [_imagePopover release];
    [_imageScrollView release];
    [_largeImageView release];
    [_presentedImage release];
    [_pendingToolCalls release];
    [super dealloc];
}

@end
