#import "Ascend.h"

static NSArray<NSString *> *words(NSString *s) {
  return [[s componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]
          filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
}
static BOOL accepts(NSString *s, NSString *pattern) {
  return s && [s rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound;
}
static id reading(NSString *s) {
  return accepts(s, @"^[0-9]{1,12}(\\.[0-9]{1,3})?$") ? @(s.doubleValue) : NSNull.null;
}
static NSString *field(NSArray *values, NSUInteger i) {
  return i < values.count ? values[i] : nil;
}

NSArray<NSDictionary *> *NRAscendCards(NSArray<NSString *> *lines) {
  NSMutableArray *boards = [NSMutableArray array];
  NSMutableDictionary *byID = [NSMutableDictionary dictionary];
  NSMutableDictionary *chip = nil;
  NSMutableDictionary *board = nil;
  NSString *deviceLabel = nil;
  NSArray *columns = @[];
  for (NSString *line in lines) {
    NSArray *cells = [line componentsSeparatedByString:@"|"];
    if (cells.count < 5) continue;
    NSArray *ids = words(cells[1]);
    NSString *middle = [cells[2] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSString *last = cells[3];
    if ([ids.firstObject isEqual:@"Chip"] && [middle isEqual:@"Bus-Id"]) {
      columns = words(last);
      deviceLabel = [field(ids,1) isEqual:@"Phy-ID"] ? @"Phy-ID" : @"设备";
      chip = nil;
      board = nil;
      continue;
    }
    if (!columns.count) continue;
    BOOL numbered = accepts(ids.firstObject, @"^[0-9]{1,6}$");
    BOOL continuation = board && ids.count <= 1 &&
      accepts(middle, @"^(OK|Warning|Alarm|Critical|UNKNOWN)$");
    if (!numbered && !continuation) continue;
    // A chip row carries numeric chip/device IDs. The first row carries the
    // NPU ID and model (which may itself be entirely numeric, e.g. 310).
    BOOL bus = accepts(middle, @"^(?:[0-9a-fA-F]{4,8}:)?[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\\.[0-7]$");
    if (bus && !chip && board) {
      // Some layouts omit the upper row for another chip. Its health was not reported.
      chip = [@{@"health": @"UNKNOWN"} mutableCopy];
      [board[@"chips"] addObject:chip];
    }
    if (chip && (bus || [middle isEqual:@"NA"] || [middle isEqual:@"N/A"]) &&
        (ids.count == 1 || accepts(field(ids,1), @"^[0-9]+$"))) {
      chip[@"chip"] = ids[0];
      if (ids.count > 1) {
        chip[@"device"] = ids[1];
        chip[@"deviceLabel"] = deviceLabel;
      }
      if (bus) chip[@"bus"] = middle;
      NSString *joined = [last stringByReplacingOccurrencesOfString:@"\\s*/\\s*"
                             withString:@"/" options:NSRegularExpressionSearch range:NSMakeRange(0,last.length)];
      NSArray *values = words(joined);
      NSUInteger mem = [columns indexOfObject:@"HBM-Usage(MB)"];
      chip[@"memoryType"] = mem == NSNotFound ? @"设备内存" : @"HBM";
      if (mem == NSNotFound) mem = [columns indexOfObject:@"Memory-Usage(MB)"];
      if (values.count == columns.count) {
        id util = reading(field(values,[columns indexOfObject:@"AICore(%)"]));
        if ([util isKindOfClass:NSNumber.class] && [util doubleValue] <= 100) chip[@"util"] = util;
        NSArray *pair = [field(values,mem) componentsSeparatedByString:@"/"];
        if (pair.count == 2) {
          id used = reading(pair[0]), total = reading(pair[1]);
          if ([used isKindOfClass:NSNumber.class] && [total isKindOfClass:NSNumber.class] &&
              [total doubleValue] > 0 && [used doubleValue] <= [total doubleValue]) {
            chip[@"used"] = used;
            chip[@"total"] = total;
          }
        }
      }
      chip = nil;
      continue;
    }
    if ((!continuation && ids.count < 2) || bus) continue;
    NSString *npu = continuation ? [board[@"id"] stringValue] : ids[0];
    if (!continuation) board = byID[npu];
    if (!board) {
      board = [@{@"id": @(npu.integerValue), @"vendor": @"Ascend",
                 @"model": [[ids subarrayWithRange:NSMakeRange(1,ids.count-1)] componentsJoinedByString:@" "],
                 @"chips": [NSMutableArray array]} mutableCopy];
      byID[npu] = board;
      [boards addObject:board];
    }
    NSArray *sensors = words(last);
    chip = [@{@"health": middle, @"watts": reading(field(sensors,0)),
              @"temp": reading(field(sensors,1))} mutableCopy];
    [board[@"chips"] addObject:chip];
  }
  for (NSMutableDictionary *board in boards) {
    BOOL healthy = YES, haveUtil = YES, haveMemory = YES;
    double peak = 0, used = 0, total = 0;
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *c in board[@"chips"]) {
      healthy &= [c[@"health"] isEqual:@"OK"] && c[@"chip"] && ![seen containsObject:c[@"chip"]];
      if (c[@"chip"]) [seen addObject:c[@"chip"]];
      haveUtil &= c[@"util"] != nil;
      haveMemory &= c[@"used"] != nil;
      peak = MAX(peak, [c[@"util"] doubleValue]);
      used += [c[@"used"] doubleValue];
      total += [c[@"total"] doubleValue];
    }
    board[@"healthy"] = @(healthy);
    board[@"util"] = haveUtil ? @(peak) : NSNull.null;
    board[@"used"] = haveMemory ? @(used) : NSNull.null;
    board[@"total"] = haveMemory ? @(total) : NSNull.null;
  }
  return boards;
}
