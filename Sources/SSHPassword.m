#import "SSHPassword.h"
#import <Cocoa/Cocoa.h>

NSString *NRPasswordPromptLogin(NSString *prompt) {
  NSString *text = [prompt stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
  NSString *suffix = @"'s password:";
  if ([text hasSuffix:suffix]) return [text substringToIndex:text.length - suffix.length];
  if (![text hasPrefix:@"("]) return nil;
  NSRange split = [text rangeOfString:@") "];
  if (split.location == NSNotFound || split.location < 2) return nil;
  NSString *label = [[text substringFromIndex:NSMaxRange(split)] lowercaseString];
  if (![@[@"password:", @"密码：", @"密码:", @"登录密码：", @"登录密码:", @"请输入密码：", @"请输入密码:"] containsObject:label]) return nil;
  return [text substringWithRange:NSMakeRange(1, split.location - 1)];
}

NSString *NRSSHConfiguration(NSDictionary *profile) {
  NSTask *task = [NSTask new];
  task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/ssh"];
  NSMutableArray *args = [NSMutableArray arrayWithObject:@"-G"];
  if (profile[@"port"]) [args addObjectsFromArray:@[@"-p", profile[@"port"]]];
  [args addObjectsFromArray:@[@"--", profile[@"host"]]];
  task.arguments = args;
  task.standardInput = task.standardError = NSFileHandle.fileHandleWithNullDevice;
  NSPipe *output = [NSPipe pipe];
  task.standardOutput = output;
  if (![task launchAndReturnError:nil]) return nil;
  NSData *data = [output.fileHandleForReading readDataToEndOfFile];
  [task waitUntilExit];
  return task.terminationStatus ? nil : [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

@implementation NRSSHPassword {
  NSString *_login;
  NSString *_pending;
  BOOL _lookedUp;
  BOOL _usedSaved;
  BOOL _forgetOnSuccess;
}
+ (NSDictionary *)serviceForProfile:(NSDictionary *)profile {
  NSString *service = [NSString stringWithFormat:@"io.github.erkennenden.noderadar.ssh/%@/%@",
                        profile[@"host"], profile[@"port"] ?: @"config"];
  return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
           (__bridge id)kSecAttrService: service};
}

- (instancetype)initWithProfile:(NSDictionary *)profile configuration:(NSString *)configuration {
  if ((self = [super init])) {
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (NSString *line in [configuration componentsSeparatedByString:@"\n"]) {
      NSRange space = [line rangeOfString:@" "];
      if (space.location == NSNotFound) continue;
      NSString *key = [line substringToIndex:space.location];
      if ([@[@"user", @"hostname", @"port"] containsObject:key])
        fields[key] = [line substringFromIndex:NSMaxRange(space)];
    }
    if (![fields[@"user"] length] || ![fields[@"hostname"] length] || ![fields[@"port"] length]) return nil;
    _login = [NSString stringWithFormat:@"%@@%@", fields[@"user"], fields[@"hostname"]];
    NSMutableDictionary *item = [[self.class serviceForProfile:profile] mutableCopy];
    item[(__bridge id)kSecAttrAccount] = [NSString stringWithFormat:@"%@ (port %@)", _login, fields[@"port"]];
    _item = [item copy];
  }
  return self;
}
- (BOOL)handlesPrompt:(NSString *)prompt {
  return [_login isEqual:NRPasswordPromptLogin(prompt)];
}
- (void)retryManually {
  _lookedUp = YES;
  _usedSaved = YES;
}
- (NSString *)savedPassword {
  NSMutableDictionary *q = [self.item mutableCopy];
  q[(__bridge id)kSecReturnData] = @YES;
  CFTypeRef result = NULL;
  if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &result) != errSecSuccess) return nil;
  return [[NSString alloc] initWithData:CFBridgingRelease(result) encoding:NSUTF8StringEncoding];
}
- (BOOL)storePassword:(NSString *)password {
  NSDictionary *value = @{(__bridge id)kSecValueData: [password dataUsingEncoding:NSUTF8StringEncoding]};
  NSMutableDictionary *newItem = [self.item mutableCopy];
  [newItem addEntriesFromDictionary:value];
  newItem[(__bridge id)kSecAttrLabel] = [@"NodeRadar SSH · " stringByAppendingString:self.item[(__bridge id)kSecAttrAccount]];
  OSStatus status = SecItemAdd((__bridge CFDictionaryRef)newItem, NULL);
  if (status == errSecDuplicateItem)
    status = SecItemUpdate((__bridge CFDictionaryRef)self.item, (__bridge CFDictionaryRef)value);
  return status == errSecSuccess;
}
- (NSString *)answerWithEntry:(NRPasswordEntry)entry {
  _pending = nil;
  _forgetOnSuccess = NO;
  if (!_lookedUp) {
    _lookedUp = YES;
    NSString *saved = [self savedPassword];
    if (saved.length) { _usedSaved = YES; return saved; }
  }
  BOOL remember = NO;
  NSString *answer = entry(&remember);
  if (answer.length && remember) _pending = [answer copy];
  else if (answer.length && _usedSaved) _forgetOnSuccess = YES;
  return answer;
}
static BOOL removeItems(NSDictionary *query) {
  OSStatus status = SecItemDelete((__bridge CFDictionaryRef)query);
  return status == errSecSuccess || status == errSecItemNotFound;
}
- (BOOL)authenticated {
  BOOL ok = YES;
  if (_pending) ok = [self storePassword:_pending];
  else if (_forgetOnSuccess) ok = removeItems(self.item);
  _pending = nil;
  _forgetOnSuccess = NO;
  return ok;
}
+ (BOOL)forgetForProfile:(NSDictionary *)profile {
  NSMutableDictionary *scope = [[self serviceForProfile:profile] mutableCopy];
  scope[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitAll;
  return removeItems(scope);
}
@end

NSString *NRPromptForSSH(NSString *prompt, BOOL confirm, BOOL *remember) {
  NSAlert *alert = [NSAlert new];
  alert.messageText = confirm ? @"确认 SSH 主机指纹" : @"SSH 身份验证";
  alert.informativeText = prompt;
  NSSecureTextField *input = nil;
  if (!confirm) {
    input = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0, 0, 310, 28)];
    alert.accessoryView = input;
    [alert.window setInitialFirstResponder:input];
  }
  if (remember) {
    alert.showsSuppressionButton = YES;
    alert.suppressionButton.title = @"在这台 Mac 的钥匙串中记住登录密码";
    alert.suppressionButton.state = NSControlStateValueOff;
  }
  [alert addButtonWithTitle:confirm ? @"信任此主机" : @"登录"];
  [alert addButtonWithTitle:@"取消"];
  [NSApp activateIgnoringOtherApps:YES];
  if ([alert runModal] != NSAlertFirstButtonReturn) return nil;
  if (remember) *remember = alert.suppressionButton.state == NSControlStateValueOn;
  return confirm ? @"yes" : input.stringValue;
}
