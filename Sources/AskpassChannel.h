#import <Foundation/Foundation.h>

// Only an askpass child of this session's OpenSSH master may receive a saved answer.
@interface NRAskpassChannel : NSObject
- (instancetype)initWithPath:(NSString *)path;
- (void)serveMaster:(pid_t)master reply:(NSDictionary *(^)(NSString *prompt))reply;
@end
NSDictionary *NRRequestPassword(NSString *path, NSString *prompt);
