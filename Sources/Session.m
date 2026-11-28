#import "Session.h"
#import <sys/stat.h>

static BOOL matches(NSString *value, NSString *pattern) {
  return [value rangeOfString:pattern options:NSRegularExpressionSearch]
             .location != NSNotFound;
}
static BOOL validTarget(NSString *name) {
  return matches(
      name,
      @"\\A(?:[A-Za-z0-9_][A-Za-z0-9_.-]*@)?[A-Za-z0-9][A-Za-z0-9._-]*\\z");
}
NSArray *NRReadNodeFile(NSString *path, NSString **problem) {
  NSError *err = nil;
  NSString *content = [NSString stringWithContentsOfFile:path
                                                encoding:NSUTF8StringEncoding
                                                   error:&err];
  if (!content) {
    *problem = @"无法读取节点清单，请在连接设置重新选择 UTF-8 文本文件。";
    return nil;
  }
  NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
  NSUInteger lineNumber = 0;
  for (NSString *line in [content componentsSeparatedByString:@"\n"]) {
    lineNumber++;
    NSString *name = [[[line componentsSeparatedByString:@"#"] firstObject]
        stringByTrimmingCharactersInSet:NSCharacterSet
                                            .whitespaceAndNewlineCharacterSet];
    if (!name.length)
      continue;
    if (!validTarget(name)) {
      *problem = [NSString
          stringWithFormat:
              @"节点清单第 %lu 行格式无效，每行填写一个 SSH 别名或 user@host。",
              (unsigned long)lineNumber];
      return nil;
    }
    [names addObject:name];
  }
  return names.array;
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
  NSString *scope = p[@"scope"] ?: @"manual";
  if (![scope isEqual:@"all"] && ![scope isEqual:@"manual"])
    return @"请选择观测范围。";
  BOOL all = [scope isEqual:@"all"];
  if (!validTarget(p[@"host"]))
    return @"请填写 SSH 别名、主机名或 user@host。自定义端口可写在 SSH "
           @"配置里。";
  if (menu &&
      (((!all && ![p[@"group"] length]) ||
        [p[@"group"] rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet]
                .location != NSNotFound) ||
       ([p[@"account"] length] &&
        !matches(p[@"account"], @"\\A[A-Za-z0-9_][A-Za-z0-9_.-]*\\z"))))
    return @"请检查项目组名和节点登录账号。指定节点模式需要项目组名。";
  NSArray *nodes = p[@"nodes"];
  if (![nodes isKindOfClass:NSArray.class] || (!all && !nodes.count))
    return @"请填写指定节点。";
  if (all && !menu &&
      (![p[@"inventoryFile"] isKindOfClass:NSString.class] ||
       ![p[@"inventoryFile"] isAbsolutePath]))
    return @"请选择这个跳板的节点清单文件。";
  for (id node in nodes) {
    if (![node isKindOfClass:NSString.class] || !validTarget(node) ||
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
- (NSString *)adapter:(NSString *)mode
                group:(NSString *)group
                 name:(NSString *)name
              address:(NSString *)address
                error:(NSString **)error {
  NSString *text = @"";
  NSTask *task = [NSTask new];
  NSPipe *output = [NSPipe pipe];
  task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/expect"];
  task.arguments = @[
    [NSBundle.mainBundle pathForResource:@"collect" ofType:@"exp"], mode,
    self.profile[@"host"], self.socket, group, self.profile[@"account"], name,
    [NSBundle.mainBundle pathForResource:@"sample" ofType:@"sh"], address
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
    if (task.terminationStatus) {
      NSString *detail =
          [text stringByTrimmingCharactersInSet:
                    NSCharacterSet.whitespaceAndNewlineCharacterSet];
      *error = detail.length ? detail : @"SSH 菜单会话已结束。";
      return nil;
    }
    return text;
  }
  *error = err.localizedDescription ?: @"会话已断开";
  return nil;
}
- (NSArray *)targets:(NSString **)error {
  BOOL all = [self.profile[@"scope"] isEqual:@"all"];
  BOOL menu = [self.profile[@"mode"] isEqual:@"menu"];
  NSMutableArray *targets = [NSMutableArray array];
  NSString *group = self.profile[@"group"];
  if (!all || !menu) {
    NSArray *names = all ? NRReadNodeFile(self.profile[@"inventoryFile"], error)
                         : self.profile[@"nodes"];
    if (!names)
      return nil;
    for (NSString *name in names)
      [targets addObject:@{@"name" : name, @"group" : group, @"address" : @""}];
    return targets;
  }
  NSArray *groups = @[ group ];
  if (!group.length) {
    NSString *text = [self adapter:@"groups"
                             group:@""
                              name:@""
                           address:@""
                             error:error];
    if (!text)
      return nil;
    groups =
        [text componentsSeparatedByCharactersInSet:NSCharacterSet
                                                       .newlineCharacterSet];
  }
  NSMutableSet *seen = [NSMutableSet set];
  NSCountedSet *counts = [NSCountedSet set];
  for (NSString *g in groups) {
    if (!g.length)
      continue;
    if (self.stopped) {
      *error = @"会话已断开";
      return nil;
    }
    NSString *text = [self adapter:@"devices"
                             group:g
                              name:@""
                           address:@""
                             error:error];
    if (!text)
      return nil;
    for (NSString *line in
         [text componentsSeparatedByCharactersInSet:NSCharacterSet
                                                        .newlineCharacterSet]) {
      if (!line.length)
        continue;
      NSArray *fields = [line componentsSeparatedByString:@"\t"];
      if (fields.count != 2) {
        *error = @"设备列表格式无法识别。";
        return nil;
      }
      if ([seen containsObject:fields])
        continue;
      [seen addObject:fields];
      [counts addObject:fields[1]];
      [targets addObject:[@{
                 @"address" : fields[0],
                 @"name" : fields[1],
                 @"group" : g
               } mutableCopy]];
    }
  }
  for (NSMutableDictionary *route in targets)
    if ([counts countForObject:route[@"name"]] > 1)
      route[@"display"] = [NSString
          stringWithFormat:@"%@ (%@)", route[@"name"], route[@"address"]];
  return targets;
}
- (NSDictionary *)collect:(NSDictionary *)route {
  NSString *error = nil;
  NSString *text = [self adapter:self.profile[@"mode"]
                           group:route[@"group"]
                            name:route[@"name"]
                         address:route[@"address"]
                           error:&error];
  NSString *label = route[@"display"] ?: route[@"name"];
  NSMutableDictionary *row =
      text ? [NRParseSample(label, text) mutableCopy] : [@{
        @"name" : label,
        @"cpu" : NSNull.null,
        @"cards" : @[],
        @"time" : timestamp(),
        @"error" : error ?: @"节点采样失败"
      } mutableCopy];
  row[@"hostname"] = route[@"name"];
  return row;
}
- (void)refreshWithPrevious:(NSArray *)previous {
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
    NSString *err = [self connect];
    if (err) {
      [self send:@"error" payload:@{@"message" : err}];
      return;
    }
    NSArray *targets = [self targets:&err];
    if (!targets) {
      [self send:@"error" payload:@{@"message" : err ?: @"无法读取节点清单。"}];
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
    NSArray *nodes = [targets
        sortedArrayWithOptions:NSSortStable
               usingComparator:^NSComparisonResult(NSDictionary *a,
                                                   NSDictionary *b) {
                 NSArray *left = ranks[a[@"display"] ?: a[@"name"]]
                                     ?: @[ @0, @101 ],
                         *right = ranks[b[@"display"] ?: b[@"name"]]
                                      ?: @[ @0, @101 ];
                 NSComparisonResult result = [left[0] compare:right[0]];
                 return result != NSOrderedSame ? result
                                                : [left[1] compare:right[1]];
               }];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *target in nodes) {
      [self.queue addOperationWithBlock:^{
        @autoreleasepool {
          if (self.stopped)
            return;
          NSDictionary *row = [self collect:target];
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
