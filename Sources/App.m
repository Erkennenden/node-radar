#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>

static NSString *jsonText(id obj) {
  NSData *bytes =
      [NSJSONSerialization dataWithJSONObject:obj
                                      options:NSJSONWritingFragmentsAllowed
                                        error:nil];
  return bytes ? [[NSString alloc] initWithData:bytes
                                       encoding:NSUTF8StringEncoding]
               : @"null";
}

#import "Session.h"
static int askOpenSSH(NSString *prompt) {
  [NSApplication sharedApplication];
  [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
  NSAlert *alert = [NSAlert new];
  BOOL confirm = getenv("SSH_ASKPASS_PROMPT") &&
                 !strcmp(getenv("SSH_ASKPASS_PROMPT"), "confirm");
  confirm = confirm || [prompt containsString:@"yes/no"];
  alert.messageText = confirm ? @"确认 SSH 主机指纹" : @"SSH 身份验证";
  alert.informativeText = prompt;
  NSSecureTextField *input = nil;
  if (!confirm) {
    input = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 0, 310, 28)];
    alert.accessoryView = input;
    [alert.window setInitialFirstResponder:input];
  }
  [alert addButtonWithTitle:confirm ? @"信任此主机" : @"登录"];
  [alert addButtonWithTitle:@"取消"];
  [NSApp activateIgnoringOtherApps:YES];
  if ([alert runModal] != NSAlertFirstButtonReturn)
    return 1;
  NSString *answer = confirm ? @"yes" : input.stringValue;
  [[NSFileHandle fileHandleWithStandardOutput]
      writeData:[[answer stringByAppendingString:@"\n"]
                    dataUsingEncoding:NSUTF8StringEncoding]];
  return 0;
}
static id readJSON(NSURL *url) {
  NSData *data = [NSData dataWithContentsOfURL:url];
  return data
             ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil]
             : nil;
}
static BOOL saveJSON(NSURL *url, NSDictionary *value) {
  NSData *data = [NSJSONSerialization dataWithJSONObject:value
                                                 options:0
                                                   error:nil];
  return data && [data writeToURL:url options:NSDataWritingAtomic error:nil];
}
@interface Monitor : NSObject <NSApplicationDelegate, WKScriptMessageHandler,
                               WKNavigationDelegate>
@property NSWindow *window;
@property WKWebView *web;
@property NRSession *session;
@property NSURL *settings;
@property NSURL *cache;
@property NSDictionary *profile;
@property BOOL busy;
@property NSDictionary *snapshot;
@end
@implementation Monitor
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
  NSURL *support = [[[NSFileManager defaultManager]
      URLsForDirectory:NSApplicationSupportDirectory
             inDomains:NSUserDomainMask] firstObject];
  NSURL *dir = [support URLByAppendingPathComponent:@"NodeRadar"
                                        isDirectory:YES];
  [[NSFileManager defaultManager]
             createDirectoryAtURL:dir
      withIntermediateDirectories:YES
                       attributes:@{NSFilePosixPermissions : @0700}
                            error:nil];
  self.settings = [dir URLByAppendingPathComponent:@"profile.json"];
  self.cache = [dir URLByAppendingPathComponent:@"snapshot.json"];
  NSDictionary *candidate = readJSON(self.settings);
  if (!NRValidateProfile(candidate))
    self.profile = candidate;
  WKWebViewConfiguration *config = [WKWebViewConfiguration new];
  [config.userContentController addScriptMessageHandler:self name:@"monitor"];
  self.web = [[WKWebView alloc] initWithFrame:NSZeroRect configuration:config];
  self.web.navigationDelegate = self;
  NSRect screen = NSScreen.mainScreen.visibleFrame;
  NSRect rect = NSMakeRect(0, 0, MIN(1210, screen.size.width - 36),
                           MIN(827, screen.size.height - 70));
  self.window = [[NSWindow alloc]
      initWithContentRect:rect
                styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                           NSWindowStyleMaskMiniaturizable |
                           NSWindowStyleMaskResizable)
                  backing:NSBackingStoreBuffered
                    defer:NO];
  self.window.title = @"NodeRadar";
  self.window.minSize = NSMakeSize(740, 510);
  self.window.contentView = self.web;
  self.window.releasedWhenClosed = NO;
  [self.window center];
  [self.window makeKeyAndOrderFront:nil];
  [NSApp activateIgnoringOtherApps:YES];
  NSURL *url = [NSBundle.mainBundle URLForResource:@"index"
                                     withExtension:@"html"];
  [self.web loadFileURL:url
      allowingReadAccessToURL:[url URLByDeletingLastPathComponent]];
  NSMenu *menu = [NSMenu new], *app = [NSMenu new], *edit = [NSMenu new];
  NSMenuItem *root = [menu addItemWithTitle:@"NodeRadar"
                                     action:nil
                              keyEquivalent:@""];
  root.submenu = app;
  [app addItemWithTitle:@"退出节点雷达"
                 action:@selector(terminate:)
          keyEquivalent:@"q"];
  [menu addItemWithTitle:@"编辑" action:nil keyEquivalent:@""].submenu = edit;
  [edit addItemWithTitle:@"复制" action:@selector(copy:) keyEquivalent:@"c"];
  [edit addItemWithTitle:@"粘贴" action:@selector(paste:) keyEquivalent:@"v"];
  [edit addItemWithTitle:@"全选"
                  action:@selector(selectAll:)
           keyEquivalent:@"a"];
  NSApp.mainMenu = menu;
}
- (void)webView:(WKWebView *)view
    decidePolicyForNavigationAction:(WKNavigationAction *)action
                    decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
  NSURL *url = [NSBundle.mainBundle URLForResource:@"index"
                                     withExtension:@"html"];
  decide([action.request.URL isEqual:url] ? WKNavigationActionPolicyAllow
                                          : WKNavigationActionPolicyCancel);
}
- (void)script:(NSString *)script {
  [self.web evaluateJavaScript:script completionHandler:nil];
}
- (void)status:(NSString *)message busy:(BOOL)busy {
  self.busy = busy;
  [self
      script:[NSString stringWithFormat:@"setStatus(%@,%@)", jsonText(message),
                                        busy ? @"true" : @"false"]];
}
- (void)display:(NSDictionary *)data cached:(BOOL)cached {
  self.snapshot = data;

  [self script:[NSString stringWithFormat:@"loadData(%@,%@)", jsonText(data),
                                          cached ? @"true" : @"false"]];
}

- (void)disconnect {
  [self.session disconnect];
  self.session = nil;
  [self status:@"" busy:NO];
}
- (void)refreshWorker:(NSString *)name {
  if (self.busy || !self.profile)
    return;
  [self status:name ? [@"正在刷新 " stringByAppendingString:name] : @"正在连接并采样…" busy:YES];
  if (!self.session) {
    __weak Monitor *weakSelf = self;
    self.session = [[NRSession alloc]
        initWithProfile:self.profile
                  event:^(NSString *kind, NSDictionary *payload) {
                    Monitor *m = weakSelf;
                    if ([kind isEqual:@"error"]) {
                      [m status:payload[@"message"] busy:NO];
                      return;
                    }
                    if ([kind isEqual:@"node"]) {
                      [m script:[NSString stringWithFormat:@"showSample(%@)",
                                                           jsonText(payload)]];
                      return;
                    }
                    BOOL single = [kind isEqual:@"single"];
                    if (single || [kind isEqual:@"result"]) {
                      if (single) {
                        NSMutableDictionary *merged = [(m.snapshot ?: @{}) mutableCopy];
                        NSMutableArray *rows = [(merged[@"nodes"] ?: @[]) mutableCopy];
                        NSUInteger i = [rows indexOfObjectPassingTest:^BOOL(NSDictionary *row, NSUInteger idx, BOOL *stop) {
                          return [row[@"name"] isEqual:payload[@"name"]];
                        }];
                        if (i == NSNotFound) [rows addObject:payload];
                        else rows[i] = payload;
                        merged[@"nodes"] = rows;
                        merged[@"updatedWorker"] = payload[@"name"];
                        payload = merged;
                      }
                      m.busy = NO;
                      BOOL usable = [payload[@"nodes"] count] == 0;
                      for (NSDictionary *node in payload[@"nodes"])
                        if (node[@"cpu"] != NSNull.null ||
                            [node[@"cards"] count] || [node[@"system"] count] || [node[@"gpuDiagnostics"] count]) {
                          usable = YES;
                          break;
                        }
                      [m display:payload cached:NO];
                      if (usable) {
                        if (!saveJSON(
                                m.cache,
                                @{@"profile" : m.profile, @"data" : payload}))
                          [m status:@"本轮已完成，本地快照写入失败。" busy:NO];
                      } else if ([m.profile[@"mode"] isEqual:@"direct"]) {
                        NSDictionary *server = [payload[@"nodes"] firstObject];
                        [m status:server[@"error"] ?: @"未收到服务器的采样结果，请重新连接。" busy:NO];
                      } else
                        [m status:@"所有节点采样失败。请先检查 VPN 和网络，再点「刷新采样」。点节点名可查看具体原因。"
                             busy:NO];
                    }
                  }];
  }
  [self.session refreshWithPrevious:self.snapshot[@"nodes"] ?: @[] worker:name];
}
- (NSString *)marksKey {
  if (!self.profile) return @"markedWorkers.demo";
  NSArray *fields = [self.profile objectsForKeys:@[@"mode", @"host", @"group", @"account"]
                                  notFoundMarker:@""];
  if ([self.profile[@"mode"] isEqual:@"direct"] && self.profile[@"port"])
    fields = [fields arrayByAddingObject:self.profile[@"port"]];
  return [@"markedWorkers." stringByAppendingString:jsonText(fields)];
}
- (NSArray *)markedWorkers {
  return [NSUserDefaults.standardUserDefaults stringArrayForKey:self.marksKey] ?: @[];
}
- (NSString *)notesKey {
  return [@"notes." stringByAppendingString:self.marksKey];
}
- (NSDictionary *)workerNotes {
  return [NSUserDefaults.standardUserDefaults dictionaryForKey:self.notesKey] ?: @{};
}
- (void)userContentController:(WKUserContentController *)controller
      didReceiveScriptMessage:(WKScriptMessage *)msg {
  if (!msg.frameInfo.isMainFrame)
    return;
  if ([msg.body isKindOfClass:NSDictionary.class] &&
      [msg.body[@"action"] isEqual:@"copy"]) {
    NSString *value = msg.body[@"value"];
    if ([value isKindOfClass:NSString.class] && value.length) {
      NSPasteboard *board = NSPasteboard.generalPasteboard;
      [board clearContents];
      BOOL copied = [board setString:value forType:NSPasteboardTypeString];
      [self script:copied ? @"$('copyStatus').textContent='已复制'"
                          : @"$('copyStatus').textContent='复制失败，请重试'"];
    }
  } else if ([msg.body isKindOfClass:NSDictionary.class] &&
             [msg.body[@"action"] isEqual:@"setMark"]) {
    NSString *name = msg.body[@"name"];
    NSNumber *marked = msg.body[@"marked"];
    if (![name isKindOfClass:NSString.class] || !name.length ||
        ![marked isKindOfClass:NSNumber.class]) return;
    NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSetWithArray:self.markedWorkers];
    if (marked.boolValue) [names addObject:name];
    else [names removeObject:name];
    [NSUserDefaults.standardUserDefaults setObject:names.array forKey:self.marksKey];
  } else if ([msg.body isKindOfClass:NSDictionary.class] &&
             [msg.body[@"action"] isEqual:@"setNote"]) {
    NSString *name = msg.body[@"name"], *note = msg.body[@"note"];
    if (![name isKindOfClass:NSString.class] || !name.length || ![note isKindOfClass:NSString.class]) return;
    NSMutableDictionary *notes = [self.workerNotes mutableCopy];
    if (note.length) notes[name] = note;
    else [notes removeObjectForKey:name];
    [NSUserDefaults.standardUserDefaults setObject:notes forKey:self.notesKey];
  } else if ([msg.body isEqual:@"ready"]) {
    [self script:[NSString
                     stringWithFormat:@"configure(%@,%@,JSON.parse(%@))",
                                      jsonText(self.profile ?: NSNull.null), jsonText(self.markedWorkers), jsonText(jsonText(self.workerNotes))]];
    NSDictionary *record = readJSON(self.cache);
    if ([record isKindOfClass:NSDictionary.class] && self.profile &&
        [record[@"profile"] isEqual:self.profile] &&
        [record[@"data"][@"nodes"] isKindOfClass:NSArray.class])
      [self display:record[@"data"] cached:YES];
  } else if ([msg.body isEqual:@"chooseInventory"]) {
    NSOpenPanel *panel = NSOpenPanel.openPanel;
    panel.canChooseFiles = YES;
    panel.canChooseDirectories = NO;
    panel.allowsMultipleSelection = NO;
    panel.message = @"选择 UTF-8 文本清单，每行一个节点。刷新时会重新读取。";
    [panel
        beginSheetModalForWindow:self.window
               completionHandler:^(NSModalResponse response) {
                 if (response == NSModalResponseOK)
                   [self script:[NSString
                                    stringWithFormat:@"inventoryChosen(%@)",
                                                     jsonText(panel.URL.path)]];
               }];
  } else if ([msg.body isEqual:@"refresh"]) {
    [self refreshWorker:nil];
  } else if ([msg.body isKindOfClass:NSDictionary.class] && [msg.body[@"action"] isEqual:@"refreshOne"]) {
    NSString *name = msg.body[@"name"];
    if ([name isKindOfClass:NSString.class] && name.length) [self refreshWorker:name];
  } else if ([msg.body isEqual:@"disconnect"]) {
    [self disconnect];
    [self status:@"已关闭本次 SSH 会话。下次刷新时可重新登录。" busy:NO];
  } else if ([msg.body isKindOfClass:NSDictionary.class] &&
             [msg.body[@"action"] isEqual:@"save"]) {
    NSString *err = nil;
    NSDictionary *profile = NRProfileForSaving(msg.body[@"profile"], &err);
    if (!err && !saveJSON(self.settings, profile))
      err = @"无法保存本地配置。";
    if (err) {
      [self script:[NSString
                       stringWithFormat:@"settingsError(%@)", jsonText(err)]];
      return;
    }
    BOOL changed = ![self.profile isEqual:profile];
    [self disconnect];
    self.profile = [profile copy];
    if (changed) {
      self.snapshot = nil;
      [[NSFileManager defaultManager] removeItemAtURL:self.cache error:nil];
    }
    [self script:[NSString stringWithFormat:@"savedProfile(%@,%@,%@,JSON.parse(%@))",
                                            jsonText(profile),
                                            changed ? @"true" : @"false", jsonText(self.markedWorkers), jsonText(jsonText(self.workerNotes))]];
  }
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app {
  return YES;
}
- (void)applicationWillTerminate:(NSNotification *)note {
  [self.session disconnect];
}
@end

int main(int argc, const char *argv[]) {
  @autoreleasepool {
    if (getenv("NODERADAR_ASKPASS") && argc > 1)
      return askOpenSSH([NSString stringWithUTF8String:argv[1]]);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    Monitor *delegate = [Monitor new];
    NSApp.delegate = delegate;
    [NSApp run];
  }
  return 0;
}
