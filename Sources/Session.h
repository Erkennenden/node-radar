#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN
typedef void (^NREvent)(NSString *kind, NSDictionary *payload);
@interface NRSession : NSObject
- (instancetype)initWithProfile:(NSDictionary *)profile event:(NREvent)event;
- (void)refreshWithPrevious:(NSArray *)previous;
- (void)disconnect;
@end
NSString *_Nullable NRValidateProfile(NSDictionary *profile);
NSDictionary *NRParseSample(NSString *name, NSString *output);
NS_ASSUME_NONNULL_END
