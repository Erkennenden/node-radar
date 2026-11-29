#import "AskpassChannel.h"
#import <fcntl.h>
#import <libproc.h>
#import <sys/socket.h>
#import <sys/un.h>
#import <unistd.h>

static int localSocket(NSString *path, struct sockaddr_un *address) {
  const char *name = path.fileSystemRepresentation;
  if (!name || strlen(name) >= sizeof(address->sun_path)) return -1;
  address->sun_family = AF_UNIX;
  strlcpy(address->sun_path, name, sizeof(address->sun_path));
  address->sun_len = SUN_LEN(address);
  int fd = socket(AF_UNIX, SOCK_STREAM, 0);
  if (fd >= 0) {
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));
  }
  return fd;
}
static BOOL sendData(int fd, NSData *data) {
  const uint8_t *bytes = data.bytes;
  NSUInteger sent = 0;
  while (sent < data.length) {
    ssize_t n = send(fd, bytes + sent, data.length - sent, 0);
    if (n < 0 && errno == EINTR) continue;
    if (n <= 0) return NO;
    sent += n;
  }
  return YES;
}
static NSData *readMessage(int fd) {
  NSMutableData *data = [NSMutableData data];
  uint8_t buf[1024];
  while (data.length <= 16384) {
    ssize_t n = recv(fd, buf, sizeof(buf), 0);
    if (n < 0 && errno == EINTR) continue;
    if (!n) return data;
    if (n < 0) break;
    [data appendBytes:buf length:(NSUInteger)n];
  }
  return nil;
}
NSDictionary *NRRequestPassword(NSString *path, NSString *prompt) {
  struct sockaddr_un address = {0};
  int fd = localSocket(path, &address);
  if (fd < 0) return nil;
  if (connect(fd, (struct sockaddr *)&address, address.sun_len) < 0) { close(fd); return nil; }
  NSData *response = nil;
  if (sendData(fd, [prompt dataUsingEncoding:NSUTF8StringEncoding]) && shutdown(fd, SHUT_WR) == 0)
    response = readMessage(fd);
  close(fd);
  return (response.length ? [NSJSONSerialization JSONObjectWithData:response options:0 error:nil] : nil) ?: @{@"cancel":@YES};
}
@implementation NRAskpassChannel {
  int _fd;
  NSString *_path;
}
- (instancetype)initWithPath:(NSString *)path {
  if ((self = [super init])) {
    struct sockaddr_un addr = {0};
    _fd = localSocket(path, &addr);
    if (_fd < 0 || bind(_fd, (struct sockaddr *)&addr, addr.sun_len) < 0) return nil;
    _path = [path copy];
    if (listen(_fd, 4) < 0 || fcntl(_fd, F_SETFL, O_NONBLOCK) < 0) return nil;
  }
  return self;
}
- (void)dealloc {
  if (_fd >= 0) close(_fd);
  if (_path) unlink(_path.fileSystemRepresentation);
}
- (void)serveMaster:(pid_t)master reply:(NSDictionary *(^)(NSString *))reply {
  int client = accept(_fd, NULL, NULL);
  if (client < 0) return;
  fcntl(client, F_SETFD, FD_CLOEXEC);
  fcntl(client, F_SETFL, 0);
  int yes = 1;
  setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));
  struct timeval limit = {1, 0};
  setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, sizeof(limit));
  pid_t peer = 0;
  socklen_t size = sizeof(peer);
  struct proc_bsdinfo info = {0};
  char executable[PROC_PIDPATHINFO_MAXSIZE] = {0};
  NSDictionary *response = @{@"manual":@YES};
  if (getsockopt(client, SOL_LOCAL, LOCAL_PEERPID, &peer, &size) == 0 &&
      proc_pidinfo(peer, PROC_PIDTBSDINFO, 0, &info, sizeof(info)) == sizeof(info) &&
      info.pbi_ppid == master && info.pbi_uid == getuid() &&
      proc_pidpath(peer, executable, sizeof(executable)) > 0 &&
      [[@(executable) stringByResolvingSymlinksInPath] isEqual:NSBundle.mainBundle.executablePath.stringByResolvingSymlinksInPath]) {
    NSData *data = readMessage(client);
    NSString *prompt = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    if (prompt.length) response = reply(prompt);
  }
  sendData(client, [NSJSONSerialization dataWithJSONObject:response options:0 error:nil]);
  close(client);
}
@end
