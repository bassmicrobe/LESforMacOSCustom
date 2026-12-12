// No real workspace observers, launches, or LaunchAgent changes.
#import "../extensions/ipc/cli/LESWatcher.h"
@interface TestApplication : NSObject
@property(copy) NSString *bundleIdentifier;
@property pid_t processIdentifier;
@end
@implementation TestApplication
@end
static TestApplication *row(NSString *identifier, int pid) {
    TestApplication *app = [TestApplication new];
    app.bundleIdentifier = identifier;
    app.processIdentifier = pid;
    return app;
}

#import <mach/mach.h>
#import <sys/resource.h>

// Optional local diagnostics. Do not use machine-dependent counts as a CI gate.
static int profileIdle(void) {
    __block unsigned checks = 0;
    LESWatcher *watcher = [[LESWatcher alloc] initWithCenter:[NSNotificationCenter new]
        applications:^NSArray *{ checks++; return @[]; } launch:^{ abort(); }];
    [watcher start];
    NSPort *port = [NSMachPort port];
    [NSRunLoop.mainRunLoop addPort:port forMode:NSDefaultRunLoopMode];
    mach_msg_type_number_t count = TASK_POWER_INFO_COUNT;
    task_power_info_data_t before = {}, after = {};
    struct rusage start, end;
    if (getrusage(RUSAGE_SELF, &start) ||
        task_info(mach_task_self(), TASK_POWER_INFO, (task_info_t)&before, &count) != KERN_SUCCESS) return 7;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:31]];
    if (getrusage(RUSAGE_SELF, &end) ||
        task_info(mach_task_self(), TASK_POWER_INFO, (task_info_t)&after, &count) != KERN_SUCCESS) return 8;
    [watcher stop];
    long cpu = (end.ru_utime.tv_sec - start.ru_utime.tv_sec + end.ru_stime.tv_sec - start.ru_stime.tv_sec) * 1000000L
        + end.ru_utime.tv_usec - start.ru_utime.tv_usec + end.ru_stime.tv_usec - start.ru_stime.tv_usec;
    printf("31s idle: snapshots=%u cpu_us=%ld interrupt_wakeups=%llu idle_wakeups=%llu\n",
           checks, cpu, after.task_interrupt_wakeups - before.task_interrupt_wakeups,
           after.task_platform_idle_wakeups - before.task_platform_idle_wakeups);
    return checks == 1 ? 0 : 9;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc == 2 && !strcmp(argv[1], "--profile")) return profileIdle();
        __block NSUInteger launches = 0;
        __block NSArray *apps = @[];
        NSNotificationCenter *center = [NSNotificationCenter new];
        LESWatcher *watcher = [[LESWatcher alloc] initWithCenter:center
            applications:^NSArray *{ return apps; }
            launch:^{ launches++; }];
        void (^event)(NSString *) = ^(NSString *name) { [center postNotificationName:name object:nil]; };
        TestApplication *live = row(@"com.ableton.live", 10);
        TestApplication *les = row(@"org.les.Live-Enhancement-Suite-Custom", 12);
        apps = @[live];
        [watcher start]; // Live already running at login
        if (launches != 1) return 1;
        event(NSWorkspaceDidLaunchApplicationNotification);
        event(NSWorkspaceDidWakeNotification);
        if (launches != 1) return 2;
        apps = @[row(@"com.ableton.live.other", 11)];
        event(NSWorkspaceDidTerminateApplicationNotification);
        if (launches != 1) return 3;
        apps = @[les,live];
        event(NSWorkspaceDidLaunchApplicationNotification);
        apps = @[live]; // An explicit LES quit is not a request to reopen
        event(NSWorkspaceDidTerminateApplicationNotification);
        if (launches != 1) return 4;
        apps = @[row(@"com.ableton.live", 42)];
        event(NSWorkspaceDidWakeNotification);
        if (launches != 2) return 5;
        [watcher stop];
        apps = @[live];
        event(NSWorkspaceDidLaunchApplicationNotification);
        if (launches != 2) return 6;
        puts("Live events: initial, duplicate, unrelated, manual quit, wake/relaunch, stop passed");
    }
}
