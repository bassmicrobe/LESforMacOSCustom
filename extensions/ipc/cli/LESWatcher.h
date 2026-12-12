// Private entry point for the opt-in per-user LaunchAgent. No Lua or IPC.
#import <AppKit/AppKit.h>

@interface LESWatcher : NSObject
- (instancetype)initWithCenter:(NSNotificationCenter *)center
                  applications:(NSArray *(^)(void))applications
                        launch:(void (^)(void))launch;
- (void)start;
- (void)stop;
@end

@implementation LESWatcher {
    NSNotificationCenter *_center;
    NSArray *(^_applications)(void);
    void (^_launch)(void);
    NSSet<NSNumber *> *_seen;
}

- (instancetype)initWithCenter:(NSNotificationCenter *)center
                  applications:(NSArray *(^)(void))applications
                        launch:(void (^)(void))launch {
    if ((self = [super init])) {
        _center = center;
        _applications = [applications copy];
        _launch = [launch copy];
    }
    return self;
}

- (void)refresh:(NSNotification *)notification {
    NSMutableSet *running = [NSMutableSet set];
    BOOL hostRunning = NO;
    for (NSRunningApplication *app in _applications()) {
        if ([app.bundleIdentifier isEqualToString:@LES_HOST_BUNDLE_ID]) hostRunning = YES;
        if ([app.bundleIdentifier isEqualToString:@"com.ableton.live"]) {
            [running addObject:@(app.processIdentifier)];
        }
    }
    BOOL newSession = running.count && (!_seen || ![running intersectsSet:_seen]);
    _seen = [running copy];
    if (newSession && !hostRunning) _launch();
}

- (void)start {
    for (NSString *name in @[NSWorkspaceDidLaunchApplicationNotification,
                              NSWorkspaceDidTerminateApplicationNotification,
                              NSWorkspaceDidWakeNotification]) {
        [_center addObserver:self selector:@selector(refresh:) name:name object:nil];
    }
    [self refresh:nil]; // Register first so login cannot race the initial snapshot.
}

- (void)stop {
    [_center removeObserver:self];
}
@end

static int LESWatchLive(void) {
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    LESWatcher *watcher = [[LESWatcher alloc] initWithCenter:workspace.notificationCenter
        applications:^NSArray *{ return workspace.runningApplications; }
        launch:^{
            NSURL *url = [workspace URLForApplicationWithBundleIdentifier:@LES_HOST_BUNDLE_ID];
            if (!url) {
                NSLog(@"LES watcher: unable to locate the app");
                return;
            }
            NSWorkspaceOpenConfiguration *options = NSWorkspaceOpenConfiguration.configuration;
            options.activates = NO;
            [workspace openApplicationAtURL:url configuration:options completionHandler:
                ^(NSRunningApplication *app, NSError *error) {
                    if (error) NSLog(@"LES watcher: launch failed (%ld)", (long)error.code);
                }];
        }];
    [watcher start];
    // Keep the observer alive with a run loop source, not a periodic timer.
    NSPort *keepAlive = [NSMachPort port];
    [NSRunLoop.mainRunLoop addPort:keepAlive forMode:NSDefaultRunLoopMode];
    [NSRunLoop.mainRunLoop run];
    [watcher stop];
    return 0;
}
