#import "../Sources/SSHPassword.h"
#import "../Sources/AskpassChannel.h"
#import <sys/socket.h>
#import <sys/wait.h>
#import <unistd.h>

@interface FixtureLogin : NRSSHPassword
@property NSString *stored;
@property NSUInteger reads;
@property NSUInteger writes;
@end
@implementation FixtureLogin
- (NSString *)savedPassword { self.reads++; return self.stored; }
- (BOOL)storePassword:(NSString *)password { self.stored = password; self.writes++; return YES; }
@end

static NSString *const regular = @"alice@worker.example's password: ";
static NSString *const interactive = @"(alice@worker.example) Password: ";
static FixtureLogin *login(void) {
  return [[FixtureLogin alloc] initWithProfile:@{@"host":@"lab"}
                                configuration:@"user alice\nhostname worker.example\nport 2222\n"];
}
static void checkPasswords(void) {
  FixtureLogin *auth = login();
  auth.stored = @"old fixture";
  __block NSUInteger prompts = 0;
  NRPasswordEntry enter = ^NSString *(BOOL *remember) { prompts++; *remember = YES; return @"new fixture"; };
  for (NSString *other in @[@"(alice@worker.example) Verification code: ", @"(alice@worker.example) Password + OTP: ", @"(alice@worker.example) 动态密码：",
                             @"Enter passphrase for key 'lab': ", @"Password:", @"bob@worker.example's password: ",
                             @"alice@other.example's password: ", @"(alice@worker.example) Enter new password: "])
    NSCAssert(![auth handlesPrompt:other], @"Other authentication must stay interactive");
  NSCAssert([auth handlesPrompt:regular] && [auth handlesPrompt:interactive] && [auth handlesPrompt:@"(alice@worker.example) 登录密码："], @"Recognize account password prompts");
  NSCAssert([[auth answerWithEntry:enter] isEqual:@"old fixture"] && !prompts, @"Reuse once");
  NSCAssert([[auth answerWithEntry:enter] isEqual:@"new fixture"] && prompts == 1 && auth.reads == 1, @"Retry manually after rejection");
  NSCAssert([auth.stored isEqual:@"old fixture"] && !auth.writes, @"A candidate stays in memory until authentication succeeds");
  NSCAssert([auth authenticated] && [auth.stored isEqual:@"new fixture"] && auth.writes == 1, @"Commit only the last successful entry");
  auth = login();
  [auth answerWithEntry:enter];
  [auth answerWithEntry:^NSString *(BOOL *remember) { return nil; }];
  NSCAssert([auth authenticated] && !auth.writes, @"Cancel clears any pending candidate");
  auth = login();
  [auth answerWithEntry:^NSString *(BOOL *remember) { *remember = NO; return @"one time"; }];
  NSCAssert([auth authenticated] && !auth.writes, @"Remembering requires opt-in");
  auth = login();
  auth.stored = @"expired fixture";
  [auth retryManually];
  NSCAssert([[auth answerWithEntry:enter] isEqual:@"new fixture"] && auth.reads == 0, @"Manual retry when the server allows only one attempt");
  for (NSString *cfg in @[@"user bob\nhostname worker.example\nport 2222\n",
                          @"user alice\nhostname other.example\nport 2222\n",
                          @"user alice\nhostname worker.example\nport 22\n"]) {
    NRSSHPassword *other = [[NRSSHPassword alloc] initWithProfile:@{@"host":@"lab"} configuration:cfg];
    NSCAssert(![auth.item isEqual:other.item], @"Each effective destination has its own credential");
  }
  NSCAssert(![[NRSSHPassword alloc] initWithProfile:@{@"host":@"lab"} configuration:@""], @"Missing endpoint falls back to manual auth");
}
// Limit all SecItem operations to a disposable keychain and a fresh service.
@interface NRSSHPassword (KeychainTests)
+ (NSDictionary *)serviceForProfile:(NSDictionary *)profile;
@end
static SecKeychainRef testKeychain;
@interface IsolatedLogin : NRSSHPassword
@end
@implementation IsolatedLogin
+ (NSDictionary *)serviceForProfile:(NSDictionary *)profile {
  NSMutableDictionary *q = [[super serviceForProfile:profile] mutableCopy];
  q[(__bridge id)kSecUseKeychain] = (__bridge id)testKeychain;
  q[(__bridge id)kSecMatchSearchList] = @[(__bridge id)testKeychain];
  return q;
}
@end

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
static void checkKeychain(NSString *directory) {
  NSString *path = [directory stringByAppendingPathComponent:@"fixture.keychain"];
  SecKeychainRef keychain = NULL;
  const char *unlock = "temporary-test-only";
  OSStatus rc = SecKeychainCreate(path.fileSystemRepresentation, (UInt32)strlen(unlock), unlock, false, NULL, &keychain);
  NSCAssert(rc == errSecSuccess, @"Create isolated fixture keychain (%d)", (int)rc);
  @try {
    testKeychain = keychain;
    NSDictionary *profile = @{@"host": NSUUID.UUID.UUIDString};
    IsolatedLogin *auth = [[IsolatedLogin alloc] initWithProfile:profile configuration:@"user fixture\nhostname example.invalid\nport 2022\n"];
    NSCAssert(!auth.savedPassword, @"Empty keychain");
    NSCAssert([auth storePassword:@"first fixture"] && [auth.savedPassword isEqual:@"first fixture"], @"Add/read password");
    NSCAssert([auth storePassword:@"second fixture"] && [auth.savedPassword isEqual:@"second fixture"], @"Replace password");
    IsolatedLogin *otherAccount = [[IsolatedLogin alloc] initWithProfile:profile configuration:@"user other\nhostname example.invalid\nport 2022\n"];
    IsolatedLogin *otherProfile = [[IsolatedLogin alloc] initWithProfile:@{@"host":NSUUID.UUID.UUIDString} configuration:@"user fixture\nhostname example.invalid\nport 22\n"];
    NSCAssert([otherAccount storePassword:@"alias fixture"] && [otherProfile storePassword:@"unrelated fixture"], @"Separate items");
    NSCAssert([IsolatedLogin forgetForProfile:profile] && !auth.savedPassword && !otherAccount.savedPassword &&
              [otherProfile.savedPassword isEqual:@"unrelated fixture"], @"Remove only this connection’s items");
  } @finally {
    SecKeychainDelete(keychain);
    CFRelease(keychain);
    testKeychain = NULL;
  }
}
#pragma clang diagnostic pop

static void checkChannel(NSString *directory, BOOL authorized) {
  NSString *path = [directory stringByAppendingPathComponent:@"auth"];
  NRAskpassChannel *channel = [[NRAskpassChannel alloc] initWithPath:path];
  NSCAssert(channel, @"Open test channel");
  NSTask *task = [NSTask new];
  task.executableURL = NSBundle.mainBundle.executableURL;
  task.arguments = @[@"helper", path, authorized ? @"allowed" : @"manual"];
  NSCAssert([task launchAndReturnError:nil], @"Launch test helper");
  __block NSUInteger requests = 0;
  for (int i = 0; i < 250 && task.running; i++) {
    [channel serveMaster:authorized ? getpid() : getpid()+1 reply:^NSDictionary *(NSString *prompt) {
      requests++;
      NSCAssert([prompt isEqual:regular], @"Read full prompt");
      return @{@"answer":@"fixture reply"};
    }];
    usleep(10000);
  }
  if (task.running) [task terminate];
  [task waitUntilExit];
  NSCAssert(task.terminationStatus == 0 && requests == (authorized ? 1 : 0), @"Only the expected SSH child receives an answer");
}

int main(int argc, const char **argv) {
  @autoreleasepool {
    if (argc == 4 && !strcmp(argv[1], "helper")) {
      NSDictionary *reply = NRRequestPassword(@(argv[2]), regular);
      return !strcmp(argv[3], "allowed") ? ![reply[@"answer"] isEqual:@"fixture reply"] : ![reply[@"manual"] boolValue];
    }
    checkPasswords();
    char tmp[] = "/tmp/nr-password.XXXXXXXX";
    NSCAssert(mkdtemp(tmp), @"Temporary private directory");
    @try {
      checkChannel(@(tmp), YES);
      checkChannel(@(tmp), NO);
      checkKeychain(@(tmp));
    } @finally {
      [NSFileManager.defaultManager removeItemAtPath:@(tmp) error:nil];
    }
    puts("Password, askpass channel and isolated Keychain checks passed.");
  }
}
