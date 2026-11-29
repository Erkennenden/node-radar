#import "../Sources/Session.h"

@interface NRSession (RouteTests)
- (NSString *)resolveMode;
- (NSArray *)targets:(NSString **)error;
- (NSDictionary *)collect:(NSDictionary *)route;
- (NSString *)adapter:(NSString *)mode group:(NSString *)group name:(NSString *)name
              address:(NSString *)address error:(NSString **)error;
@end

@interface FixtureSession : NRSession
@property NSString *detection;
@property NSInteger detections;
@end
@implementation FixtureSession
- (NSString *)adapter:(NSString *)mode group:(NSString *)group name:(NSString *)name
              address:(NSString *)address error:(NSString **)error {
  if ([mode isEqual:@"detect"]) {
    self.detections++;
    return self.detection;
  }
  if ([mode isEqual:@"groups"]) return @"Research\n";
  if ([mode isEqual:@"devices"] && [group isEqual:@"Research"])
    return @"192.0.2.1\tworker-a\n192.0.2.2\tworker-b\n";
  if ([mode isEqual:@"menu"] && [name isEqual:@"worker-b"] && [address isEqual:@"192.0.2.2"])
    return @"NR_CPU 25\n";
  if ([mode isEqual:@"direct"] && [name isEqual:@"login"]) return @"NR_CPU 25\n";
  *error = @"Unexpected route";
  return nil;
}
@end

static void checkAutomaticRoutes(void) {
  for (NSString *mode in @[@"direct", @"menu"]) {
    FixtureSession *session = [[FixtureSession alloc] initWithProfile:@{@"mode": @"auto", @"host": @"login"}
                                                                event:^(NSString *kind, NSDictionary *payload) {}];
    session.detection = @"unrecognized";
    NSCAssert([session resolveMode].length, @"An unknown endpoint is retryable");
    session.detection = mode;
    NSCAssert(![session resolveMode] && ![session resolveMode] && session.detections == 2,
              @"Reuse the successful result for subsequent refreshes");
    NSString *error = nil;
    NSArray *routes = [session targets:&error];
    NSCAssert(!error && routes.count == ([mode isEqual:@"menu"] ? 2 : 1), @"Automatic target selection");
    NSCAssert([[session collect:routes.lastObject][@"cpu"] isEqual:@25], @"Sample using the detected route");
  }
}

static void checkSharedSSHInput(void) {
  for (NSString *mode in @[@"auto", @"jump", @"menu"]) {
    NSMutableDictionary *input = [@{@"mode": mode, @"host": @"ssh -p 02222 lab@example.org"} mutableCopy];
    if (![mode isEqual:@"auto"])
      [input addEntriesFromDictionary:@{@"scope": @"manual", @"nodes": @[@"worker"], @"group": @"lab", @"account": @""}];
    NSMutableDictionary *expected = [input mutableCopy];
    expected[@"host"] = @"lab@example.org";
    expected[@"port"] = @"2222";
    NSString *problem = nil;
    NSCAssert([NRProfileForSaving(input, &problem) isEqual:expected] && !problem, @"Parse commands without losing route settings");
    input[@"host"] = @"ssh -p 65536 lab";
    NSCAssert(!NRProfileForSaving(input, &problem) && problem.length, @"Validate the port for every route");
  }
}

static void checkDirectProfile(void) {
  NSDictionary *direct = @{@"mode": @"direct", @"host": @"alice@gpu.example"};
  NSCAssert(NRValidateProfile(direct) == nil, @"A direct connection needs only the SSH destination");
  NSDictionary *withPort = @{@"mode": @"direct", @"host": @"alice@gpu.example", @"port": @"2222"};
  for (NSString *input in @[@"ssh -p 2222 alice@gpu.example", @"  ssh\t-p2222  alice@gpu.example  "]) {
    NSString *problem = nil;
    NSCAssert([NRProfileForSaving(@{@"mode": @"direct", @"host": input}, &problem) isEqual:withPort] && !problem,
              @"A pasted SSH command saves the destination and port separately");
  }
  for (NSString *input in @[@"alice@gpu.example", @"ssh alice@gpu.example"]) {
    NSString *problem = nil;
    NSCAssert([NRProfileForSaving(@{@"mode": @"direct", @"host": input}, &problem) isEqual:direct],
              @"Omitting -p leaves the port up to OpenSSH");
  }
  for (NSString *bad in @[@"ssh -p 0 gpu", @"ssh -p 65536 gpu", @"ssh -p abc gpu", @"ssh -p 22",
                          @"ssh -i key gpu", @"ssh -p 22 gpu extra", @"ssh gpu\nextra", @"ssh -p 22 -x"]) {
    NSString *problem = nil;
    NSCAssert(!NRProfileForSaving(@{@"mode": @"direct", @"host": bad}, &problem) && problem.length,
              @"Invalid direct input must fail before it is saved");
  }
  NSCAssert(NRValidateProfile(withPort) == nil, @"Saved custom ports can be reopened");
  NSString *problem6 = nil;
  NSDictionary *ipv6 = NRProfileForSaving(@{@"mode": @"direct", @"host": @"ssh -p 65535 alice@2001:db8::1"}, &problem6);
  NSCAssert([ipv6[@"host"] isEqual:@"alice@2001:db8::1"] && [ipv6[@"port"] isEqual:@"65535"], @"IPv6 direct destination");
  NSCAssert(NRValidateProfile(@{@"mode": @"direct", @"host": @"gpu", @"port": @0}) != nil,
            @"Invalid saved port types are rejected");
  for (NSString *invalid in @[@"", @"-Ffile", @"ssh alice@gpu"]) {
    NSCAssert(NRValidateProfile(@{@"mode": @"direct", @"host": invalid}) != nil, @"Validate the direct destination");
  }
  NSMutableDictionary *profile = [direct mutableCopy];
  profile[@"nodes"] = @[@"old-worker"];
  profile[@"scope"] = @"all";
  profile[@"inventoryFile"] = @"/unused";
  NRSession *session = [[NRSession alloc] initWithProfile:profile event:^(NSString *kind, NSDictionary *payload) {}];
  NSString *problem = nil;
  NSArray *routes = [session targets:&problem];
  NSCAssert(!problem && [routes count] == 1 && [routes[0][@"name"] isEqual:@"alice@gpu.example"],
            @"Sample the login host even if an older inventory is present");
}
static void checkGPUVendors(void) {
  NSString *musa = @"NR_PROBE MUSA\n0   MTT GPU |0000:31:00.0 |0%   0MiB(81920MiB)\n";
  NSString *nvidia = @"NR_PROBE NVIDIA\nNR_NVIDIA 0, 0, 0, 81920, NVIDIA A100-SXM4-80GB\n"
                      @"NR_NVIDIA 1, 76, 5400, 81920, NVIDIA A100-SXM4-80GB\n"
                      @"NR_NVIDIA 2, [N/A], 0, [Not Supported], NVIDIA A100\n"
                      @"NR_NVIDIA 3, 0, N/A, 81920, NVIDIA A100\n"
                      @"NR_NVIDIA driver error\n";
  NSDictionary *node = NRParseSample(@"multi", [@"NR_CPU 1\n" stringByAppendingString:
                                                [musa stringByAppendingString:nvidia]]);
  NSArray *cards = node[@"cards"];
  NSCAssert(cards.count == 5, @"Both vendors are collected on the same node");
  NSCAssert([cards[0][@"vendor"] isEqual:@"MUSA"] && [cards[1][@"vendor"] isEqual:@"NVIDIA"] &&
            [cards[0][@"id"] isEqual:@0] && [cards[1][@"id"] isEqual:@0], @"Vendor-local card indices");
  NSCAssert([cards[1][@"model"] isEqual:@"NVIDIA A100-SXM4-80GB"] &&
            [cards[1][@"util"] isEqual:@0] && [cards[1][@"used"] isEqual:@0] &&
            [cards[1][@"total"] isEqual:@81920], @"NVIDIA model, utilization and memory");
  NSCAssert([cards[2][@"used"] isEqual:@5400] && [cards[2][@"util"] isEqual:@76] &&
            cards[3][@"util"] == NSNull.null && cards[3][@"total"] == NSNull.null &&
            cards[4][@"used"] == NSNull.null, @"Unknown NVIDIA fields remain unknown");
  node = NRParseSample(@"partial", [musa stringByAppendingString:@"NR_PROBE NVIDIA\n"]);
  NSCAssert([node[@"cards"] count] == 1 && [node[@"gpuErrors"] containsObject:@"NVIDIA"],
            @"A failed vendor probe preserves readings from the other driver");
  NSDictionary *reasons = @{@"4": @"权限", @"9": @"驱动", @"12": @"NVML", @"15": @"失去连接",
                            @"124": @"超时", @"137": @"终止", @"255": @"255",
                            @"empty": @"显卡", @"format": @"格式", @"missing": @"找不到 nvidia-smi"};
  for (NSString *reason in reasons) {
    NSString *sample = [@"NR_CPU 12\nNR_PROBE NVIDIA\nNR_NV_ERROR " stringByAppendingString:reason];
    node = NRParseSample(@"worker", sample);
    NSCAssert([node[@"gpuDiagnostics"][@"NVIDIA"] containsString:reasons[reason]] &&
              [node[@"error"] isEqual:node[@"gpuDiagnostics"][@"NVIDIA"]] &&
              [node[@"cpu"] isEqual:@12] && [node[@"cards"] count] == 0, @"NVIDIA failure %@", reason);
  }
  node = NRParseSample(@"partial", [musa stringByAppendingString:
                       @"NR_CPU 0\nNR_PROBE NVIDIA\nNR_NVIDIA 2, 0, 0, 4096, NVIDIA GPU\nNR_NV_ERROR 15\n"]);
  NSCAssert([node[@"cards"] count] == 2 && [node[@"cards"][1][@"id"] isEqual:@2] &&
            [node[@"gpuErrors"] isEqual:@[@"NVIDIA"]] && !node[@"error"],
            @"Partial NVIDIA results keep valid readings without declaring the worker fully idle");
  node = NRParseSample(@"truncated", @"NR_CPU 0\nNR_NV_DETAIL 0, 0, 0, 4, 42, 36, 450, 0000:03:00.0, 560, GPU\nNR_NV_DETAIL 1, 0");
  NSCAssert([node[@"cards"] count] == 1 && [node[@"gpuDiagnostics"][@"NVIDIA"] containsString:@"格式"],
            @"A truncated device record must not let the worker qualify as fully idle");
}
static void checkHardware(void) {
  NSString *sample = @"NR_PROBE Ascend\n"
    @"NR_ASC | NPU Name | Health | Power(W) Temp(C) Hugepages-Usage(page) |\n"
    @"NR_ASC | Chip Device | Bus-Id | AICore(%) Memory-Usage(MB) HBM-Usage(MB) |\n"
    @"NR_ASC | 3 910B | OK | 65.2 46 0 / 0 |\n"
    @"NR_ASC | 0 6 | 0000:01:00.0 | 0 200 / 8000 0 / 32000 |\n"
    @"NR_ASC | 3 910B | OK | 77 49 0 / 0 |\n"
    @"NR_ASC | 1 7 | 0000:01:00.1 | 72 100 / 8000 512 / 32000 |\n"
    @"NR_ASC | 4 910B | Alarm | N/A 80 0 / 0 |\n"
    @"NR_ASC | 0 8 | 0000:02:00.0 | 0 0/0 0/32000 |\n"
    @"NR_ASC | 5 910B | OK | 50 38 0 / 0 |\n"
    @"NR_ASC | 0 9 | 0000:03:00.0 | 0 0/8000 NA |\n";
  NSArray *cards = NRParseSample(@"node", sample)[@"cards"];
  NSCAssert(cards.count == 3, @"Count NPU boards, including two chips on a single board");
  NSDictionary *a = cards[0], *chip = [a[@"chips"] firstObject];
  NSCAssert([a[@"util"] isEqual:@72] && [a[@"used"] isEqual:@512] && [a[@"total"] isEqual:@64000],
            @"Aggregate peak AI Core utilization and HBM capacity");
  NSCAssert([chip[@"device"] isEqual:@"6"] && [chip[@"watts"] isEqual:@65.2] && [chip[@"temp"] isEqual:@46],
            @"Decode per-chip identity, power and temperature");
  NSCAssert([cards[1][@"healthy"] isEqual:@NO] && cards[2][@"used"] == NSNull.null,
            @"Unhealthy boards and missing HBM cannot qualify as idle");
  NSString *edge = @"NR_ASC | Chip | Bus-Id | AICore(%) Memory-Usage(MB) |\n"
    @"NR_ASC | 2 310P | OK | NA 42 0/0 |\nNR_ASC | 0 | 0000:01:00.0 | 0 0 / 4096 |\n";
  NSDictionary *e = [NRParseSample(@"edge", edge)[@"cards"] firstObject];
  NSCAssert([e[@"used"] isEqual:@0] && [e[@"healthy"] isEqual:@YES] && [e[@"total"] isEqual:@4096],
            @"Memory-only layouts support an idle device");
  NSString *duo = [edge stringByAppendingString:@"NR_ASC | 310P | Warning | 11.2 49 0/0 |\nNR_ASC | 1 | 0000:01:00.1 | 7 10/4096 |\n"];
  NSDictionary *d = [NRParseSample(@"duo", duo)[@"cards"] firstObject];
  NSCAssert([d[@"chips"] count] == 2 && [d[@"healthy"] isEqual:@NO] &&
            [d[@"chips"][1][@"temp"] isEqual:@49] && [d[@"used"] isEqual:@10],
            @"Continuation rows preserve chip health, temperature and usage");
  NSDictionary *nv = [NRParseSample(@"n", @"NR_NV_DETAIL 2, 15, 1024, 80000, 41, 72.3, 1200, 0000:03:00.0, 560.0, NVIDIA GPU") [@"cards"] firstObject];
  NSCAssert([nv[@"temp"] isEqual:@41] && [nv[@"watts"] isEqual:@72.3] && [nv[@"clock"] isEqual:@1200], @"NVIDIA sensors");
  NSDictionary *mt = [NRParseSample(@"m", @"mthreads-gmi:2.5 Driver Version:5.3\n0 MTT GPU |0000:03:00.0 |0% 0MiB(81920MiB)\n Physical N/A |16x(16x) |34C YES\n") [@"cards"] firstObject];
  NSCAssert([mt[@"bus"] isEqual:@"0000:03:00.0"] && [mt[@"temp"] isEqual:@34] && [mt[@"driver"] isEqual:@"5.3"], @"MUSA sensors");
}
int main(int argc, const char *argv[]) {
  @autoreleasepool {
    checkGPUVendors();
    checkDirectProfile();
    checkSharedSSHInput();
    checkAutomaticRoutes();
    checkHardware();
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
        @"NR_CPU 3.2\nNR_CORE 0 100.0\nNR_CORE 2 NA\nNR_MEM 20000 12000\n"
        @"NR_SWAP 0 0\nNR_LOAD 1.20 0.90 0.40\nNR_UP 7200\n"
        @"NR_PROC 42 4096 121.5 Rl worker <test>\nNR_PROC broken line\n"
        @"0   MTT GPU |0000:31:00.0 |0%   0MiB(81920MiB)\n1   MTT "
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
      NSDictionary *system = row[@"system"];
      NSCAssert([system[@"cores"] count] == 2 &&
                [system[@"cores"][0][@"busy"] isEqual:@100] &&
                [system[@"cores"][1][@"id"] isEqual:@2] &&
                system[@"cores"][1][@"busy"] == NSNull.null, @"per-core sample");
      NSCAssert([system[@"memory"][@"availableKiB"] isEqual:@12000] &&
                [system[@"swap"][@"totalKiB"] isEqual:@0], @"RAM and swap");
      NSCAssert([system[@"load"][2] isEqual:@0.4] &&
                [system[@"uptime"] isEqual:@7200], @"load and uptime");
      NSDictionary *process = [system[@"processes"] firstObject];
      NSCAssert([system[@"processes"] count] == 1 &&
                [process[@"name"] isEqual:@"worker <test>"] &&
                [process[@"cpu"] isEqual:@121.5] && [process[@"rssKiB"] isEqual:@4096],
                @"process name, average CPU and resident memory");
      NSString *partial = @"NR_CPU 0.0\nNR_MEM 100 101\nNR_SWAP unknown\nNR_UP -1\n";
      NSCAssert([NRParseSample(@"partial", partial)[@"system"] count] == 0,
                @"malformed or unavailable readings stay unknown");
      NSCAssert([NRConnectionAdvice(@"connect timed out") containsString:@"VPN"] &&
                [NRConnectionAdvice(@"No route to host") containsString:@"网络"] &&
                [NRConnectionAdvice(@"Permission denied (publickey)") containsString:@"账号"] &&
                [NRConnectionAdvice(@"Host key verification failed") containsString:@"指纹"],
                @"network, authentication and host key guidance");
      NSCAssert([row[@"cards"][0][@"used"] isEqual:@0], @"zero VRAM");
      NSCAssert(row[@"cards"][1][@"util"] == NSNull.null,
                @"unsupported utilisation remains unknown");
      NSCAssert(NRParseSample(@"compute-b", @"NR_CPU 12.5\n")[@"error"] != nil,
                @"CPU-only node");
    }
    puts("Checks passed.");
  }
}
