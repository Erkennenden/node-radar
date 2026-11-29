#import <Foundation/Foundation.h>
#import <Security/Security.h>

typedef NSString *(^NRPasswordEntry)(BOOL *remember);

// One instance belongs to a single SSH authentication attempt.
@interface NRSSHPassword : NSObject
- (instancetype)initWithProfile:(NSDictionary *)profile configuration:(NSString *)configuration;
@property(readonly) NSDictionary *item;
@property(readonly) BOOL usedSaved;
- (void)retryManually;
- (BOOL)handlesPrompt:(NSString *)prompt;
- (NSString *)answerWithEntry:(NRPasswordEntry)entry;
- (BOOL)authenticated;
- (NSString *)savedPassword;
- (BOOL)storePassword:(NSString *)password;
+ (BOOL)forgetForProfile:(NSDictionary *)profile;
@end

NSString *NRPasswordPromptLogin(NSString *prompt);
NSString *NRSSHConfiguration(NSDictionary *profile);
NSString *NRPromptForSSH(NSString *prompt, BOOL confirm, BOOL *remember);
