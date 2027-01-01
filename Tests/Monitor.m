// Run the actual event loop with a socket pair as the route source and a simulated awdl0.
// No privileged operations and no access to the real network interface.
#import <Foundation/Foundation.h>
#import <sys/ioctl.h>
#import <sys/socket.h>
#import <net/if.h>
#import <net/route.h>
#import <unistd.h>
#import <assert.h>
#import <stdatomic.h>

static int route[2];
static atomic_int flags;
static dispatch_semaphore_t changed;
static int fakeSocket(int domain, int type, int protocol) {
    if (domain == AF_ROUTE) return route[0];
    assert(domain == AF_INET);
    return dup(route[0]);
}
static int fakeIoctl(int fd, unsigned long cmd, struct ifreq *request) {
    assert(!strcmp(request->ifr_name, "awdl0"));
    if (cmd == SIOCGIFFLAGS) request->ifr_flags = atomic_load(&flags);
    else {
        assert(cmd == SIOCSIFFLAGS);
        atomic_store(&flags, request->ifr_flags);
        dispatch_semaphore_signal(changed);
    }
    return 0;
}
#define socket fakeSocket
#define ioctl fakeIoctl
#define if_nametoindex(name) 42
#import "../AWDLControlHelper/AWDLMonitor.m"
#undef socket
#undef ioctl
#undef if_nametoindex

static void waitForFlags(int expected) {
    assert(!dispatch_semaphore_wait(changed, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)));
    assert(atomic_load(&flags) == expected);
}
int main(void) {
    @autoreleasepool {
        changed = dispatch_semaphore_create(0);
        assert(!socketpair(AF_UNIX, SOCK_DGRAM, 0, route));
        atomic_store(&flags, IFF_UP | IFF_RUNNING);
        AWDLMonitor *monitor = [AWDLMonitor new];
        assert(monitor);
        monitor.awdlEnabled = NO;
        waitForFlags(IFF_RUNNING);
        for (int i=0; i<20; i++) {
            atomic_store(&flags, IFF_UP | IFF_RUNNING);
            struct if_msghdr msg = {.ifm_type=RTM_IFINFO, .ifm_index=42, .ifm_flags=IFF_UP | IFF_RUNNING};
            assert(write(route[1], &msg, sizeof msg) == sizeof msg);
            waitForFlags(IFF_RUNNING);
        }
        monitor.awdlEnabled = YES;
        [monitor invalidate];
        waitForFlags(IFF_RUNNING | IFF_UP);
        close(route[1]);
        puts("PASS: down, 20 simulated macOS re-enables suppressed, up and shutdown");
    }
}
