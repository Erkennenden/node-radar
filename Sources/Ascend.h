#import <Foundation/Foundation.h>

// Decode the two-line device records printed by npu-smi info.
NSArray<NSDictionary *> *NRAscendCards(NSArray<NSString *> *lines);
