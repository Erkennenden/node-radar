#import "Session.h"
#import "SSHPassword.h"
#import "AskpassChannel.h"
#import "Ascend.h"
#include <arpa/inet.h>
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
static BOOL validLoginHost(NSString *host) {
  if (validTarget(host)) return YES;
  NSArray *parts = [host componentsSeparatedByString:@"@"];
  if (parts.count > 2 || (parts.count == 2 && !matches(parts[0], @"\\A[A-Za-z0-9_][A-Za-z0-9_.-]*\\z")))
    return NO;
  NSString *ip = parts.lastObject;
  if (ip.length > 2 && [ip hasPrefix:@"["] && [ip hasSuffix:@"]"])
    ip = [ip substringWithRange:NSMakeRange(1, ip.length - 2)];
  struct in6_addr address;
  return matches(ip, @"\\A[0-9A-Fa-f:.]+\\z") && inet_pton(AF_INET6, ip.UTF8String, &address) == 1;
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
  for (NSString *key in @[ @"mode", @"host" ])
    if (![p[key] isKindOfClass:NSString.class])
      return @"连接配置缺少字段。";
  if (!validLoginHost(p[@"host"]))
    return @"请填写服务器地址、SSH 别名，或粘贴 ssh -p 端口 用户名@地址。";
  NSString *port = p[@"port"];
  if (port && (![port isKindOfClass:NSString.class] || !matches(port, @"\\A[0-9]{1,5}\\z") ||
               port.integerValue < 1 || port.integerValue > 65535))
    return @"SSH 端口须为 1 到 65535 之间的整数。";
  if ([p[@"mode"] isEqual:@"auto"] || [p[@"mode"] isEqual:@"direct"])
    return nil;
  BOOL menu = [p[@"mode"] isEqual:@"menu"];
  if (!menu && ![p[@"mode"] isEqual:@"jump"])
    return @"请选择连接方式。";
  for (NSString *key in @[ @"group", @"account" ])
    if (![p[key] isKindOfClass:NSString.class])
      return @"连接配置缺少字段。";
  NSString *scope = p[@"scope"] ?: @"manual";
  if (![scope isEqual:@"all"] && ![scope isEqual:@"manual"])
    return @"请选择观测范围。";
  BOOL all = [scope isEqual:@"all"];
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
NSDictionary *NRProfileForSaving(NSDictionary *profile, NSString **problem) {
  if ([profile isKindOfClass:NSDictionary.class] &&
      [profile[@"host"] isKindOfClass:NSString.class]) {
    NSString *input = [profile[@"host"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSRegularExpression *command = [NSRegularExpression regularExpressionWithPattern:
        @"\\Assh[ \\t]+(?:-p[ \\t]*([^ \\t\\r\\n]+)[ \\t]+)?([^\\s]+)\\z" options:0 error:nil];
    NSTextCheckingResult *match = [command firstMatchInString:input options:0 range:NSMakeRange(0, input.length)];
    if (match) {
      NSString *host = [input substringWithRange:[match rangeAtIndex:2]];
      NSRange port = [match rangeAtIndex:1];
      NSMutableDictionary *parsed = [profile mutableCopy];
      parsed[@"host"] = host;
      parsed[@"port"] = port.location == NSNotFound ? nil : [input substringWithRange:port];
      profile = parsed;
    }
  }
  *problem = NRValidateProfile(profile);
  if (!*problem && profile[@"port"]) {
    NSMutableDictionary *parsed = [profile mutableCopy];
    parsed[@"port"] = [@([profile[@"port"] integerValue]) stringValue];
    return parsed;
  }
  return *problem ? nil : profile;
}

static NSString *timestamp(void) {
  return [[[NSISO8601DateFormatter alloc] init] stringFromDate:NSDate.date];
}
static NSString *part(NSString *s, NSTextCheckingResult *match, NSUInteger i) {
  return [s substringWithRange:[match rangeAtIndex:i]];
}
static NSDictionary<NSString *, NSRegularExpression *> *systemPatterns(void) {
  static NSDictionary *patterns;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSString *capacity = @"^(\\d+) (\\d+)$";
    NSDictionary *formats = @{
      @"NR_CPU" : @"^(\\d+(?:\\.\\d+)?)$",
      @"NR_CORE" : @"^(\\d+) (\\d+(?:\\.\\d+)?|NA)$",
      @"NR_MEM" : capacity, @"NR_SWAP" : capacity,
      @"NR_LOAD" : @"^(\\d+(?:\\.\\d+)?) (\\d+(?:\\.\\d+)?) (\\d+(?:\\.\\d+)?)$",
      @"NR_UP" : @"^(\\d+)$",
      @"NR_PROC" : @"^(\\d+) (\\d+) (\\d+(?:\\.\\d+)?) (\\S+) (.+)$"
    };
    NSMutableDictionary *compiled = [NSMutableDictionary dictionary];
    for (NSString *key in formats)
      compiled[key] = [NSRegularExpression regularExpressionWithPattern:formats[key]
                                                                 options:0 error:nil];
    patterns = [compiled copy];
  });
  return patterns;
}
static id gpuReading(NSString *field, BOOL percentage) {
  NSString *number = [field stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
  if (!matches(number, percentage ? @"\\A[0-9]{1,3}(?:\\.[0-9]{1,3})?\\z" : @"\\A[0-9]{1,12}\\z"))
    return NSNull.null;
  if (percentage && number.doubleValue > 100) return NSNull.null;
  return @(number.doubleValue);
}

static NSDictionary *nvidiaCard(NSString *line, BOOL detailed) {
  // The name is the last CSV column so a comma in a model name is preserved.
  NSArray<NSString *> *fields = [line componentsSeparatedByString:@","];
  NSUInteger nameIndex = detailed ? 9 : 4;
  if (fields.count <= nameIndex) return nil;
  NSString *index = [fields[0] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
  if (!matches(index, @"\\A[0-9]{1,6}\\z")) return nil;
  NSString *name = [[fields subarrayWithRange:NSMakeRange(nameIndex, fields.count - nameIndex)]
                      componentsJoinedByString:@","];
  name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
  if (name.length >= 2 && [name hasPrefix:@"\""] && [name hasSuffix:@"\""])
    name = [[name substringWithRange:NSMakeRange(1, name.length - 2)]
            stringByReplacingOccurrencesOfString:@"\"\"" withString:@"\""];
  NSMutableDictionary *card = [@{@"id": @(index.integerValue), @"vendor": @"NVIDIA",
           @"model": name.length ? name : @"NVIDIA GPU",
           @"util": gpuReading(fields[1], YES), @"used": gpuReading(fields[2], NO),
           @"total": gpuReading(fields[3], NO)} mutableCopy];
  if (detailed) {
    NSArray *keys = @[@"temp", @"watts", @"clock", @"bus", @"driver"];
    for (NSUInteger i = 0; i < keys.count; i++) {
      NSString *v = [fields[i+4] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
      if (i < 3) {
        if (matches(v, @"^[0-9]{1,8}(\\.[0-9]{1,3})?$")) card[keys[i]] = @(v.doubleValue);
      } else if (v.length && ![v containsString:@"N/A"] && ![v containsString:@"Not Supported"]) {
        card[keys[i]] = v;
      }
    }
  }
  return card;
}

static NSString *nvidiaDiagnostic(NSString *reason) {
  NSDictionary *messages = @{
    @"4": @"当前账号没有读取 NVIDIA 显卡的权限",
    @"9": @"节点未加载 NVIDIA 驱动",
    @"12": @"节点无法加载 NVIDIA 管理库 NVML",
    @"15": @"驱动已与显卡失去连接，或显卡无法访问",
    @"124": @"nvidia-smi 查询超时",
    @"137": @"nvidia-smi 查询被强制终止",
    @"missing": @"检测到 NVIDIA 设备，但当前 SSH 会话找不到 nvidia-smi",
    @"empty": @"nvidia-smi 未返回当前会话可见的显卡",
    @"format": @"部分 nvidia-smi 输出的格式无法识别"
  };
  if (messages[reason]) return messages[reason];
  if (matches(reason, @"\\A[0-9]{1,3}\\z"))
    return [NSString stringWithFormat:@"nvidia-smi 查询失败（退出码 %@）", reason];
  return @"nvidia-smi 查询失败";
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
  NSMutableOrderedSet *probed = [NSMutableOrderedSet orderedSet];
  NSString *nvError = nil;
  NSMutableArray *cores = [NSMutableArray array], *processes = [NSMutableArray array];
  NSMutableDictionary *system = [NSMutableDictionary dictionary];
  NSMutableArray *ascendLines = [NSMutableArray array];
  NSMutableDictionary *musa = nil;
  NSString *driver = nil;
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
    if ([line isEqual:@"NR_PROBE MUSA"] || [line isEqual:@"NR_PROBE NVIDIA"] || [line isEqual:@"NR_PROBE Ascend"]) {
      [probed addObject:[line substringFromIndex:9]];
      continue;
    }
    if ([line hasPrefix:@"NR_ASC "]) {
      [ascendLines addObject:[line substringFromIndex:7]];
      continue;
    }
    if ([line hasPrefix:@"NR_NV_ERROR "]) {
      nvError = nvidiaDiagnostic([line substringFromIndex:12]);
      continue;
    }
    BOOL detailed = [line hasPrefix:@"NR_NV_DETAIL "];
    if (detailed || [line hasPrefix:@"NR_NVIDIA "]) {
      NSDictionary *card = nvidiaCard([line substringFromIndex:detailed ? 13 : 10], detailed);
      if (card) [cards addObject:card];
      else if (!nvError) nvError = nvidiaDiagnostic(@"format");
      continue;
    }
    if ([line hasPrefix:@"NR_"]) {
      NSRange split = [line rangeOfString:@" "];
      if (split.location == NSNotFound) continue;
      NSString *key = [line substringToIndex:split.location];
      NSString *value = [line substringFromIndex:NSMaxRange(split)];
      NSTextCheckingResult *m = [systemPatterns()[key] firstMatchInString:value
          options:0 range:NSMakeRange(0, value.length)];
      if (!m) continue;
      NSString *first = part(value, m, 1);
      if ([key isEqual:@"NR_CPU"]) {
        if (first.doubleValue <= 100) cpu = @(first.doubleValue);
      } else if ([key isEqual:@"NR_CORE"]) {
        NSString *busy = part(value, m, 2);
        if (busy.doubleValue <= 100)
          [cores addObject:@{@"id": @(first.integerValue),
                             @"busy": [busy isEqual:@"NA"] ? NSNull.null : @(busy.doubleValue)}];
      } else if ([key isEqual:@"NR_MEM"] || [key isEqual:@"NR_SWAP"]) {
        BOOL ram = [key isEqual:@"NR_MEM"];
        long long total = first.longLongValue, available = part(value, m, 2).longLongValue;
        if (available <= total && (!ram || total > 0))
          system[ram ? @"memory" : @"swap"] = @{@"totalKiB": @(total),
              (ram ? @"availableKiB" : @"freeKiB"): @(available)};
      } else if ([key isEqual:@"NR_LOAD"]) {
        system[@"load"] = @[@(first.doubleValue), @(part(value, m, 2).doubleValue),
                            @(part(value, m, 3).doubleValue)];
      } else if ([key isEqual:@"NR_UP"]) {
        system[@"uptime"] = @(first.longLongValue);
      } else if ([key isEqual:@"NR_PROC"] && processes.count < 5) {
        [processes addObject:@{@"pid": @(first.integerValue),
            @"rssKiB": @(part(value, m, 2).longLongValue), @"cpu": @(part(value, m, 3).doubleValue),
            @"state": part(value, m, 4), @"name": part(value, m, 5)}];
      }
      continue;
    }
    NSTextCheckingResult *g =
        [gpu firstMatchInString:line
                        options:0
                          range:NSMakeRange(0, line.length)];
    if (!g) {
      if ([line containsString:@"mthreads-gmi:"] && [line containsString:@"Driver Version:"])
        driver = [[line componentsSeparatedByString:@"Driver Version:"].lastObject
                  stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
      NSArray *cols = [line componentsSeparatedByString:@"|"];
      if (musa && cols.count == 3 && matches(cols[0], @"^\\s*(Physical|Virtual)\\s")) {
        NSString *lane = [cols[1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (matches(lane, @"^[0-9]+x")) musa[@"link"] = lane;
        NSRange t = [cols[2] rangeOfString:@"^\\s*[0-9]+(?=C\\b)" options:NSRegularExpressionSearch];
        if (t.location != NSNotFound) musa[@"temp"] = @([[cols[2] substringWithRange:t] integerValue]);
        musa = nil;
      }
      continue;
    }
    NSString *vram = part(line, g, 4), *util = part(line, g, 3);
    NSTextCheckingResult *m =
        [mem firstMatchInString:vram
                        options:0
                          range:NSMakeRange(0, vram.length)];
    musa = [@{
      @"vendor" : @"MUSA",
      @"id" : @([part(line, g, 1) integerValue]),
      @"model" : [part(line, g, 2)
          stringByTrimmingCharactersInSet:NSCharacterSet
                                              .whitespaceCharacterSet],
      @"util" : [util hasSuffix:@"%"] ? @(util.doubleValue) : NSNull.null,
      @"used" : m ? @([part(vram, m, 1) longLongValue]) : NSNull.null,
      @"total" : m ? @([part(vram, m, 2) longLongValue]) : NSNull.null
    } mutableCopy];
    musa[@"bus"] = [[line componentsSeparatedByString:@"|"][1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (driver.length) musa[@"driver"] = driver;
    [cards addObject:musa];
  }
  [cards addObjectsFromArray:NRAscendCards(ascendLines)];
  if (cores.count) system[@"cores"] = cores;
  if (processes.count) system[@"processes"] = processes;
  NSMutableDictionary *row = [@{
    @"name" : name,
    @"cpu" : cpu ?: NSNull.null,
    @"cards" : cards,
    @"system" : system,
    @"time" : timestamp()
  } mutableCopy];
  for (NSDictionary *card in cards) [probed removeObject:card[@"vendor"]];
  if (nvError) {
    [probed addObject:@"NVIDIA"];
    row[@"gpuDiagnostics"] = @{@"NVIDIA": nvError};
  }
  if (probed.count) row[@"gpuErrors"] = probed.array;
  if (!cards.count || !cpu)
    row[@"error"] = !cards.count ? (nvError ?: @"未读到加速卡数据，请检查节点上的 nvidia-smi、mthreads-gmi 或 npu-smi。") : @"未读到 CPU 数据";
  return row;
}

static BOOL rejectedSSHLogin(NSString *message) {
  return [message containsString:@"permission denied"] || [message containsString:@"authentication failed"] ||
         [message containsString:@"too many authentication failures"];
}

NSString *NRConnectionAdvice(NSString *diagnostic) {
  NSString *message = diagnostic.lowercaseString;
  if ([message containsString:@"host key verification failed"] ||
      [message containsString:@"host identification has changed"])
    return @"SSH 主机指纹未通过验证。请和管理员核对登录主机的指纹，再点「刷新采样」。";
  if (rejectedSSHLogin(message))
    return @"服务器拒绝了 SSH 登录。请核对账号、密码或 SSH 密钥，再点「刷新采样」。";
  return @"SSH 连接失败。请核对登录地址和端口，确认网络可达。如果该地址需要 VPN，请连接后重试。";
}

@interface NRSession ()
@property NSDictionary *profile;
@property(copy) NREvent event;
@property NSOperationQueue *queue;
@property NSMutableSet<NSTask *> *children;
@property NSTask *master;
@property NSString *directory;
@property NSString *socket;
@property NSArray<NSDictionary *> *menuRoutes;
@property(copy) NSString *detectedMode;
@property BOOL stopped;
@property BOOL retryPasswordManually;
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
    self.menuRoutes = nil;
    self.detectedMode = nil;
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
  NSString *logPath = [self.directory stringByAppendingPathComponent:@"ssh.log"];
  NSMutableArray *arguments = [@[
    @"-M", @"-N", @"-S", self.socket, @"-E", logPath, @"-o", @"LogLevel=ERROR",
    @"-o", @"ControlPersist=no", @"-o",
    @"StrictHostKeyChecking=ask", @"-o", @"ConnectTimeout=12", @"-o",
    @"ServerAliveInterval=15", @"-o", @"ServerAliveCountMax=2"
  ] mutableCopy];
  if (self.profile[@"port"])
    [arguments addObjectsFromArray:@[@"-p", self.profile[@"port"]]];
  [arguments addObjectsFromArray:@[@"--", self.profile[@"host"]]];
  task.arguments = arguments;
  NSMutableDictionary *env =
      [NSProcessInfo.processInfo.environment mutableCopy];
  env[@"SSH_ASKPASS"] = NSBundle.mainBundle.executablePath;
  env[@"SSH_ASKPASS_REQUIRE"] = @"force";
  env[@"DISPLAY"] = @":0";
  NSString *authPath = [self.directory stringByAppendingPathComponent:@"auth"];
  NRAskpassChannel *channel = [[NRAskpassChannel alloc] initWithPath:authPath];
  if (channel) env[@"NODERADAR_AUTH_SOCKET"] = authPath;
  else [env removeObjectForKey:@"NODERADAR_AUTH_SOCKET"];
  env[@"NODERADAR_ASKPASS"] = @"1";
  env[@"LC_ALL"] = @"C";
  task.environment = env;
  task.standardInput = task.standardOutput = task.standardError =
      [NSFileHandle fileHandleWithNullDevice];
  NSError *err = nil;
  if (![self launch:task error:&err])
    return err.localizedDescription ?: @"已断开。";
  self.master = task;
  __block NRSSHPassword *auth = nil;
  for (int i = 0; i < 1200 && task.running && !self.stopped; i++) {
    [channel serveMaster:task.processIdentifier reply:^NSDictionary *(NSString *prompt) {
      if (!auth) {
        auth = [[NRSSHPassword alloc] initWithProfile:self.profile configuration:NRSSHConfiguration(self.profile)];
        if (self.retryPasswordManually) [auth retryManually];
      }
      if (![auth handlesPrompt:prompt]) return @{@"manual":@YES};
      NSString *answer = [auth answerWithEntry:^NSString *(BOOL *remember) {
        __block NSString *value = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{
          if (!self.stopped && task.running) value = NRPromptForSSH(prompt, NO, remember);
        });
        return value;
      }];
      return answer && !self.stopped ? @{@"answer":answer} : @{@"cancel":@YES};
    }];
    struct stat st;
    if (lstat(self.socket.fileSystemRepresentation, &st) == 0 &&
        S_ISSOCK(st.st_mode)) {
      self.retryPasswordManually = NO;
      if (auth && !self.stopped && ![auth authenticated])
        [self send:@"passwordNotice" payload:@{}];
      [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
      return nil;
    }
    [NSThread sleepForTimeInterval:.1];
  }
  if (task.running)
    [task terminate];
  NSString *diagnostic = [NSString stringWithContentsOfFile:logPath
                                encoding:NSUTF8StringEncoding error:nil];
  [[NSFileManager defaultManager] removeItemAtPath:logPath error:nil];
  if (auth.usedSaved && rejectedSSHLogin(diagnostic.lowercaseString)) self.retryPasswordManually = YES;
  return NRConnectionAdvice(diagnostic ?: @"");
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
    self.profile[@"host"], self.socket, group, self.profile[@"account"] ?: @"", name,
    [NSBundle.mainBundle pathForResource:@"sample" ofType:@"sh"], address,
    self.profile[@"port"] ?: @""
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
      *error = detail.length ? detail : @"SSH 会话已结束。";
      return nil;
    }
    return text;
  }
  *error = err.localizedDescription ?: @"会话已断开";
  return nil;
}
- (NSString *)samplingMode {
  return self.detectedMode ?: self.profile[@"mode"];
}
- (BOOL)includesAllNodes {
  return [self.profile[@"mode"] isEqual:@"auto"] || [self.profile[@"scope"] isEqual:@"all"];
}
- (NSString *)resolveMode {
  if (![[self samplingMode] isEqual:@"auto"]) return nil;
  NSString *error = nil;
  NSString *result = [[self adapter:@"detect" group:@"" name:@"" address:@"" error:&error]
      stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if (![result isEqual:@"direct"] && ![result isEqual:@"menu"])
    return error ?: @"无法识别 SSH 登录后的环境。";
  self.detectedMode = result;
  return nil;
}
- (NSArray *)targets:(NSString **)error {
  if ([[self samplingMode] isEqual:@"direct"])
    return @[@{@"name": self.profile[@"host"], @"group": @"", @"address": @""}];
  BOOL all = [self includesAllNodes];
  BOOL menu = [[self samplingMode] isEqual:@"menu"];
  NSMutableArray *targets = [NSMutableArray array];
  NSString *group = self.profile[@"group"] ?: @"";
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
  NSString *text = [self adapter:[self samplingMode]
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
  [self refreshWithPrevious:previous worker:nil];
}
- (void)refreshWithPrevious:(NSArray *)previous worker:(NSString *)name {
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
    NSString *err = [self connect] ?: [self resolveMode];
    if (err) {
      [self send:@"error" payload:@{@"message" : err}];
      return;
    }
    BOOL menuInventory = [[self samplingMode] isEqual:@"menu"] && [self includesAllNodes];
    NSArray *targets = name && menuInventory ? self.menuRoutes : nil;
    if (!targets) {
      targets = [self targets:&err];
      if (menuInventory) self.menuRoutes = targets;
    }
    if (!targets) {
      [self send:@"error" payload:@{@"message" : err ?: @"无法读取节点清单。"}];
      return;
    }
    if (name) {
      for (NSDictionary *route in targets) {
        if (![(route[@"display"] ?: route[@"name"]) isEqual:name]) continue;
        NSDictionary *node = [self collect:route];
        if ([node[@"cpu"] isKindOfClass:NSNumber.class] || [node[@"cards"] count] || [node[@"system"] count] || [node[@"gpuDiagnostics"] count])
          [self send:@"single" payload:node];
        else {
          self.menuRoutes = nil;
          [self send:@"error" payload:@{@"message": [NSString stringWithFormat:@"%@ 刷新失败：%@",name,node[@"error"] ?: @"未读到指标，请检查网络后重试。"]}];
        }
        return;
      }
      self.menuRoutes = nil;
      [self send:@"error" payload:@{@"message":[NSString stringWithFormat:@"当前节点清单中未找到 %@。", name]}];
      return;
    }
    NSMutableDictionary *ranks = [NSMutableDictionary dictionary];
    for (NSDictionary *node in previous) {
      NSUInteger count = 0;
      for (NSDictionary *card in node[@"cards"])
        if ((![card[@"vendor"] isEqual:@"Ascend"] || [card[@"healthy"] isEqual:@YES]) && [card[@"util"] isEqual:@0] && [card[@"used"] isEqual:@0])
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
