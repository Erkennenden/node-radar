#import "../Sources/Session.h"
int main(int argc, const char *argv[]) {
  @autoreleasepool {
    NSMutableDictionary *p = [@{
      @"mode" : @"jump",
      @"host" : @"user@gateway.example.org",
      @"group" : @"",
      @"account" : @"",
      @"nodes" : @[ @"compute-a", @"someone@compute-b" ]
    } mutableCopy];
    NSCAssert(NRValidateProfile(p) == nil, @"valid jump profile");
    p[@"host"] = @"-F file";
    NSCAssert(NRValidateProfile(p) != nil, @"invalid SSH endpoint");
    p[@"host"] = @"gateway";
    p[@"mode"] = @"menu";
    p[@"group"] = @"Compute";
    p[@"account"] = @"research";
    p[@"nodes"] = @[ @"compute-a" ];
    NSCAssert(NRValidateProfile(p) == nil, @"menu profile");
    p[@"nodes"] = @[ @"compute-a", @"compute-a" ];
    NSCAssert(NRValidateProfile(p) != nil, @"duplicate nodes");
    p[@"scope"] = @"all";
    p[@"nodes"] = @[];
    p[@"group"] = @"";
    p[@"account"] = @"";
    NSCAssert(NRValidateProfile(p) == nil,
              @"all authorized menu nodes without manual names");
    p[@"mode"] = @"jump";
    NSCAssert(NRValidateProfile(p) != nil,
              @"plain SSH requires an inventory source");
    NSString *file = [NSTemporaryDirectory()
        stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    p[@"inventoryFile"] = file;
    NSCAssert(NRValidateProfile(p) == nil,
              @"an inventory file supplies jump targets");
    NSString *problem = nil;
    [@"# approved nodes\nnode-a\nnode-a\nuser@node-b # note\r\n"
        writeToFile:file
         atomically:YES
           encoding:NSUTF8StringEncoding
              error:nil];
    NSArray *expected = @[ @"node-a", @"user@node-b" ];
    NSCAssert([NRReadNodeFile(file, &problem) isEqual:expected],
              @"clean inventory records");
    [@"node-c\n" writeToFile:file
                  atomically:YES
                    encoding:NSUTF8StringEncoding
                       error:nil];
    NSCAssert([NRReadNodeFile(file, &problem) isEqual:@[ @"node-c" ]],
              @"re-read after inventory changes");
    [@"-not-a-host\n" writeToFile:file
                       atomically:YES
                         encoding:NSUTF8StringEncoding
                            error:nil];
    NSCAssert(NRReadNodeFile(file, &problem) == nil && problem.length,
              @"invalid inventory fails explicitly");
    [[NSFileManager defaultManager] removeItemAtPath:file error:nil];
    NSString *sample =
        @"NR_CPU 3.2\n0   MTT GPU |0000:31:00.0 |0%   0MiB(81920MiB)\n1   MTT "
        @"GPU |0000:32:00.0 |N/A  500MiB(81920MiB)\n";
    if (argc > 1)
      sample = [NSString stringWithContentsOfFile:@(argv[1])
                                         encoding:NSUTF8StringEncoding
                                            error:nil];
    NSDictionary *row = NRParseSample(@"compute-a", sample);
    NSCAssert([row[@"cpu"] isKindOfClass:NSNumber.class] &&
                  [row[@"cards"] count],
              @"sensor output");
    if (argc == 1) {
      NSCAssert([row[@"cards"][0][@"used"] isEqual:@0], @"zero VRAM");
      NSCAssert(row[@"cards"][1][@"util"] == NSNull.null,
                @"unsupported utilisation remains unknown");
      NSCAssert(NRParseSample(@"compute-b", @"NR_CPU 12.5\n")[@"error"] != nil,
                @"CPU-only node");
    }
    puts("Checks passed.");
  }
}
