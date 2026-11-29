#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN
typedef void (^NREvent)(NSString *kind, NSDictionary *payload);
@interface NRSession : NSObject
- (instancetype)initWithProfile:(NSDictionary *)profile event:(NREvent)event;
- (void)refreshWithPrevious:(NSArray *)previous;
- (void)refreshWithPrevious:(NSArray *)previous worker:(nullable NSString *)name;
- (void)disconnect;
@end
NSString *_Nullable NRValidateProfile(NSDictionary *profile);
NSDictionary *_Nullable NRProfileForSaving(NSDictionary *profile, NSString *_Nullable *_Nonnull problem);
NSArray *_Nullable NRReadNodeFile(NSString *path,
                                  NSString *_Nullable *_Nonnull problem);
NSDictionary *NRParseSample(NSString *name, NSString *output);
NSString *NRConnectionAdvice(NSString *diagnostic);
NS_ASSUME_NONNULL_END
