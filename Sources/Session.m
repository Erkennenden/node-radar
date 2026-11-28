#import "Session.h"
#import <sys/stat.h>

static BOOL matches(NSString *value, NSString *pattern) {
  return [value rangeOfString:pattern options:NSRegularExpressionSearch]
             .location != NSNotFound;
}
NSString *NRValidateProfile(NSDictionary *p) {
  if (![p isKindOfClass:NSDictionary.class])
    return @"连接配置无效。";
  for (NSString *key in @[ @"mode", @"host", @"group", @"account" ])
    if (![p[key] isKindOfClass:NSString.class])
      return @"连接配置缺少字段。";
  BOOL menu = [p[@"mode"] isEqual:@"menu"];
  if (!menu && ![p[@"mode"] isEqual:@"jump"])
    return @"请选择连接方式。";
  NSString *target =
      @"\\A(?:[A-Za-z0-9_][A-Za-z0-9_.-]*@)?[A-Za-z0-9][A-Za-z0-9._-]*\\z";
  if (!matches(p[@"host"], target))
    return @"请填写 SSH 别名、主机名或 user@host。自定义端口可写在 SSH "
           @"配置里。";
  if (menu &&
      (![p[@"group"] length] ||
       [p[@"group"] rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet]
               .location != NSNotFound ||
       !matches(p[@"account"], @"\\A[A-Za-z0-9_][A-Za-z0-9_.-]*\\z")))
    return @"请填写菜单里的项目组名和节点登录账号。";
  NSArray *nodes = p[@"nodes"];
  if (![nodes isKindOfClass:NSArray.class] || !nodes.count)
    return @"请至少填写一个节点。";
  for (id node in nodes) {
    if (![node isKindOfClass:NSString.class] || !matches(node, target) ||
        (menu && [node containsString:@"@"]))
      return @"节点名称格式无效。菜单模式请填写设备名，跳板模式可用 user@host "
             @"或 SSH 别名。";
  }
  if ([NSSet setWithArray:nodes].count != nodes.count)
    return @"列表含有重复节点。";
  return nil;
}
static NSString *timestamp(void) {
  return [[[NSISO8601DateFormatter alloc] init] stringFromDate:NSDate.date];
}
static NSString *part(NSString *s, NSTextCheckingResult *match, NSUInteger i) {
  return [s substringWithRange:[match rangeAtIndex:i]];
}
NSDictionary *NRParseSample(NSString *name, NSString *output) {
  NSString *clean = [output
      stringByReplacingOccurrencesOfString:
          @"\\x1b(?:\\[[0-?]*[ -/]*[@-~]|[()][0B])"
                                withString:@""
                                   options:NSRegularExpressionSearch
                                     range:NSMakeRange(0, output.length)];
  NSNumber *cpu = nil;
  NSMutableArray *cards = [NSMutableArray array];
  NSRegularExpression *gpu = [NSRegularExpression
      regularExpressionWithPattern:@"^\\s*(\\d+)\\s+([^|]+)\\|[^|]*:[^|]*\\|"
                                   @"\\s*(\\d+(?:\\.\\d+)?%|N/A)\\s+(.*)$"
                           options:0
                             error:nil];
  NSRegularExpression *mem = [NSRegularExpression
      regularExpressionWithPattern:@"(\\d+)\\s*MiB\\s*\\(\\s*(\\d+)\\s*MiB\\)"
                           options:0
                             error:nil];
  for (NSString *line in
       [clean componentsSeparatedByCharactersInSet:NSCharacterSet
                                                       .newlineCharacterSet]) {
    if (matches(line, @"^NR_CPU [0-9]+(?:\\.[0-9]+)?$"))
      cpu = @([[line substringFromIndex:7] doubleValue]);
    NSTextCheckingResult *g =
        [gpu firstMatchInString:line
                        options:0
                          range:NSMakeRange(0, line.length)];
    if (!g)
      continue;
    NSString *vram = part(line, g, 4), *util = part(line, g, 3);
    NSTextCheckingResult *m =
        [mem firstMatchInString:vram
                        options:0
                          range:NSMakeRange(0, vram.length)];
    [cards addObject:@{
      @"id" : @([part(line, g, 1) integerValue]),
      @"model" : [part(line, g, 2)
          stringByTrimmingCharactersInSet:NSCharacterSet
                                              .whitespaceCharacterSet],
      @"util" : [util hasSuffix:@"%"] ? @(util.doubleValue) : NSNull.null,
      @"used" : m ? @([part(vram, m, 1) longLongValue]) : NSNull.null,
      @"total" : m ? @([part(vram, m, 2) longLongValue]) : NSNull.null
    }];
  }
  NSMutableDictionary *row = [@{
    @"name" : name,
    @"cpu" : cpu ?: NSNull.null,
    @"cards" : cards,
    @"time" : timestamp()
  } mutableCopy];
  if (!cards.count || !cpu)
    row[@"error"] = !cards.count ? @"未读到 MUSA 卡数据" : @"未读到 CPU 数据";
  return row;
}

@interface NRSession ()
@property NSDictionary *profile;
@property(copy) NREvent event;
@property NSOperationQueue *queue;
@property NSMutableSet<NSTask *> *children;
@property NSTask *master;
@property NSString *directory;
@property NSString *socket;
@property BOOL stopped;
@end

@implementation NRSession
- (instancetype)initWithProfile:(NSDictionary *)profile event:(NREvent)event {
  if ((self = [super init])) {
    _profile = [profile copy];
    _event = [event copy];
    _children = [NSMutableSet set];
    _queue = [NSOperationQueue new];
    _queue.maxConcurrentOperationCount = 4;
  }
  return self;
}
- (void)send:(NSString *)kind payload:(NSDictionary *)payload {
  dispatch_async(dispatch_get_main_queue(), ^{
    if (!self.stopped)
      self.event(kind, payload);
  });
}
- (BOOL)launch:(NSTask *)task error:(NSError **)err {
  @synchronized(self) {
    if (self.stopped)
      return NO;
    if (![task launchAndReturnError:err])
      return NO;
    [self.children addObject:task];
    return YES;
  }
}
- (void)forget:(NSTask *)task {
  @synchronized(self) {
    [self.children removeObject:task];
  }
}
- (void)disconnect {
  @synchronized(self) {
    self.stopped = YES;
    [self.queue cancelAllOperations];
    for (NSTask *t in self.children)
      if (t.running)
        [t terminate];
    [self.children removeAllObjects];
    if (self.directory)
      [[NSFileManager defaultManager] removeItemAtPath:self.directory
                                                 error:nil];
  }
}
- (NSString *)connect {
  if (self.master.running &&
      [[NSFileManager defaultManager] fileExistsAtPath:self.socket])
    return nil;
  @synchronized(self) {
    if (self.stopped)
      return @"会话已断开。";
    if (self.master.running)
      [self.master terminate];
    if (self.master)
      [self.children removeObject:self.master];
    if (self.directory)
      [[NSFileManager defaultManager] removeItemAtPath:self.directory
                                                 error:nil];
    char dir[] = "/tmp/noderadar.XXXXXXXX";
    if (!mkdtemp(dir))
      return @"无法建立本地 SSH 会话目录。";
    self.directory = @(dir);
    self.socket = [self.directory stringByAppendingPathComponent:@"s"];
  }
  NSTask *task = [NSTask new];
  task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/ssh"];
  task.arguments = @[
    @"-M", @"-N", @"-S", self.socket, @"-o", @"ControlPersist=no", @"-o",
    @"StrictHostKeyChecking=ask", @"-o", @"ConnectTimeout=12", @"-o",
    @"ServerAliveInterval=15", @"-o", @"ServerAliveCountMax=2", @"--",
    self.profile[@"host"]
  ];
  NSMutableDictionary *env =
      [NSProcessInfo.processInfo.environment mutableCopy];
  env[@"SSH_ASKPASS"] = NSBundle.mainBundle.executablePath;
  env[@"SSH_ASKPASS_REQUIRE"] = @"force";
  env[@"DISPLAY"] = @":0";
  env[@"NODERADAR_ASKPASS"] = @"1";
  task.environment = env;
  task.standardInput = task.standardOutput = task.standardError =
      [NSFileHandle fileHandleWithNullDevice];
  NSError *err = nil;
  if (![self launch:task error:&err])
    return err.localizedDescription ?: @"已断开。";
  self.master = task;
  for (int i = 0; i < 1200 && task.running && !self.stopped; i++) {
    struct stat st;
    if (lstat(self.socket.fileSystemRepresentation, &st) == 0 &&
        S_ISSOCK(st.st_mode))
      return nil;
    [NSThread sleepForTimeInterval:.1];
  }
  if (task.running)
    [task terminate];
  return @"SSH "
         @"登录未完成。请检查网络、堡垒机地址、主机指纹和认证信息，然后重试。";
}
- (NSDictionary *)collect:(NSString *)name {
  NSString *problem = nil, *text = @"";
  NSTask *task = [NSTask new];
  NSPipe *output = [NSPipe pipe];
  task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/expect"];
  task.arguments = @[
    [NSBundle.mainBundle pathForResource:@"collect" ofType:@"exp"],
    self.profile[@"mode"], self.profile[@"host"], self.socket,
    self.profile[@"group"], self.profile[@"account"], name,
    [NSBundle.mainBundle pathForResource:@"sample" ofType:@"sh"]
  ];
  NSMutableDictionary *env =
      [NSProcessInfo.processInfo.environment mutableCopy];
  env[@"TERM"] = @"xterm-256color";
  task.environment = env;
  task.standardInput = [NSFileHandle fileHandleWithNullDevice];
  task.standardOutput = task.standardError = output;
  NSError *err = nil;
  if ([self launch:task error:&err]) {
    NSData *bytes = [output.fileHandleForReading readDataToEndOfFile];
    [task waitUntilExit];
    [self forget:task];
    text = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding]
               ?: @"";
    if (task.terminationStatus)
      problem =
          [[text componentsSeparatedByCharactersInSet:NSCharacterSet
                                                          .newlineCharacterSet]
              firstObject];
  } else
    problem = err.localizedDescription ?: @"会话已断开";
  if (problem)
    return @{
      @"name" : name,
      @"time" : timestamp(),
      @"cpu" : NSNull.null,
      @"cards" : @[],
      @"error" : problem.length ? problem : @"SSH 采样失败"
    };
  return NRParseSample(name, text);
}
- (void)refreshWithPrevious:(NSArray *)previous {
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
    NSString *err = [self connect];
    if (err) {
      [self send:@"error" payload:@{@"message" : err}];
      return;
    }
    NSMutableDictionary *ranks = [NSMutableDictionary dictionary];
    for (NSDictionary *node in previous) {
      NSUInteger count = 0;
      for (NSDictionary *card in node[@"cards"])
        if ([card[@"util"] isEqual:@0] && [card[@"used"] isEqual:@0])
          count++;
      ranks[node[@"name"]] = @[
        @(-(NSInteger)count),
        [node[@"cpu"] isKindOfClass:NSNumber.class] ? node[@"cpu"] : @101
      ];
    }
    NSArray *nodes = [self.profile[@"nodes"]
        sortedArrayWithOptions:NSSortStable
               usingComparator:^NSComparisonResult(NSString *a, NSString *b) {
                 NSArray *left = ranks[a] ?: @[ @0, @101 ],
                         *right = ranks[b] ?: @[ @0, @101 ];
                 NSComparisonResult result = [left[0] compare:right[0]];
                 return result != NSOrderedSame ? result
                                                : [left[1] compare:right[1]];
               }];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *name in nodes) {
      [self.queue addOperationWithBlock:^{
        @autoreleasepool {
          if (self.stopped)
            return;
          NSDictionary *row = [self collect:name];
          @synchronized(rows) {
            [rows addObject:row];
            [self send:@"node"
                payload:@{
                  @"node" : row,
                  @"completed" : @(rows.count),
                  @"total" : @(nodes.count)
                }];
          }
        }
      }];
    }
    [self.queue waitUntilAllOperationsAreFinished];
    if (self.stopped)
      return;
    [self send:@"result"
        payload:@{@"time" : timestamp(), @"nodes" : [rows copy]}];
  });
}
@end
