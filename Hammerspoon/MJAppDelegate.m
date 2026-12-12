#import <Cocoa/Cocoa.h>
#import "MJAppDelegate.h"
#import "LESLocalization.h"
#import "MJConsoleWindowController.h"
#import "MJPreferencesWindowController.h"
#import "MJDockIcon.h"
#import "MJMenuIcon.h"
#import "MJLua.h"
#import "MJVersionUtils.h"
#import "MJConfigUtils.h"
#import "MJFileUtils.h"
#import "MJAccessibilityUtils.h"
#import "HSLogger.h"
#import "variables.h"
#import "secrets.h"

@implementation MJAppDelegate

- (BOOL) applicationShouldHandleReopen:(NSApplication*)theApplication hasVisibleWindows:(BOOL)hasVisibleWindows {
    callDockIconCallback();
    if (HSOpenConsoleOnDockClickEnabled()) {
        [[MJConsoleWindowController singleton] showWindow: nil];
    };
    return NO;
}

-(void)applicationWillFinishLaunching:(NSNotification *)aNotification
{
    // Set up an early event manager handler so we can catch URLs used to launch us
    NSAppleEventManager *appleEventManager = [NSAppleEventManager sharedAppleEventManager];
    [appleEventManager setEventHandler:self
                           andSelector:@selector(handleGetURLEvent:withReplyEvent:)
                         forEventClass:kInternetEventClass andEventID:kAEGetURL];
    self.startupEvent = nil;
    self.startupFile = nil;
    self.openFileDelegate = nil;
    self.updateAvailable = nil;
}

- (void)handleGetURLEvent:(NSAppleEventDescriptor *)event withReplyEvent:(NSAppleEventDescriptor *)replyEvent
{
    self.startupEvent = event;
}

#ifndef NO_INTENTS
- (id)application:(NSApplication *)application handlerForIntent:(INIntent *)intent  API_AVAILABLE(macos(11.0)){
    NSLog(@"handlerForIntent: Checking for HSExecuteLuaIntent");
    if ([intent isKindOfClass:[HSExecuteLuaIntent class]]) {
        NSLog(@"handlerForIntent: Found HSExecuteLuaIntent, dispatching to HSExecuteLuaIntentHandler");
        return ([[HSExecuteLuaIntentHandler alloc] init]);
    }
    return nil;
}
#endif

- (BOOL)application:(NSApplication *)theApplication openFile:(NSString *)fileAndPath {
    if (!fileAndPath.isAbsolutePath) return NO;
    NSString *fileExtension = fileAndPath.pathExtension;
    if ([fileExtension.lowercaseString isEqualToString:@"spoon"]) {
        if (![fileExtension isEqualToString:@"spoon"] ||
            ![[NSUserDefaults standardUserDefaults] boolForKey:@"LESAllowSpoonInstall"]) return NO;
        NSAlert *alert = [NSAlert new];
        alert.messageText = LESLocalized(@"Install or update this Spoon?", @"この Spoon をインストールまたは更新しますか？");
        alert.informativeText = [NSString stringWithFormat:@"%@\n%@", fileAndPath.lastPathComponent,
            LESLocalized(@"Only install code you trust. The previous version will be kept in Spoons/.les-backup-…",
                         @"信頼できるコードのみ導入してください。旧版は Spoons/.les-backup-… に残ります。")];
        [alert addButtonWithTitle:LESLocalized(@"Cancel", @"キャンセル")];
        [alert addButtonWithTitle:LESLocalized(@"Install", @"インストール")];
        if ([alert runModal] != NSAlertSecondButtonReturn) return NO;
        NSString *directory = [MJConfigDirAbsolute() stringByAppendingPathComponent:@"Spoons"];
        if (MJInstallSpoon(fileAndPath, directory)) return YES;
        NSAlert *error = [NSAlert new];
        error.messageText = LESLocalized(@"Cannot install the Spoon", @"Spoon をインストールできません");
        error.informativeText = LESLocalized(@"Check init.lua, permissions, links and available space.",
                                               @"init.lua、権限、リンク、空き容量を確認してください。");
        [error runModal];
        return NO;
    }
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"LESAllowFileOpen"]) return NO;
    NSDictionary *infoDict = [[NSBundle mainBundle] infoDictionary];
    NSArray *supportedExtensions = [infoDict valueForKeyPath:@"CFBundleDocumentTypes.CFBundleTypeExtensions"];
    NSArray *flatSupportedExtensions = [supportedExtensions valueForKeyPath:@"@unionOfArrays.self"];

    // Files to be processed by hs.urlevent
    if ([flatSupportedExtensions containsObject:fileExtension]) {
        if (!self.openFileDelegate) {
            self.startupFile = fileAndPath;
        } else {
            if ([self.openFileDelegate respondsToSelector:@selector(callbackWithURL:senderPID:)]) {
                [self.openFileDelegate callbackWithURL:fileAndPath senderPID:-1];
            }
        }
    } else {
        // Trigger File Dropped to Dock Icon Callback
        fileDroppedToDockIcon(fileAndPath);
    }

    return YES;
}


- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    BOOL isTesting = NO;

    // User is holding down Command (0x37) & Option (0x3A) keys:
    if (CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState,0x3A) && CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState,0x37)) {

        NSAlert *alert = [[NSAlert alloc] init];
        [alert addButtonWithTitle:LESLocalized(@"Cancel", @"キャンセル")];
        NSButton *deleteButton = [alert addButtonWithTitle:LESLocalized(@"Delete Preferences", @"環境設定を削除")];
        deleteButton.hasDestructiveAction = YES;
        [alert setMessageText:LESLocalized(@"Delete the app preferences?", @"アプリの環境設定を削除しますか？")];
        [alert setInformativeText:LESLocalized(
            @"This resets preferences including hs.settings. Files in ~/.les including settings.ini and keys in Keychain are kept.",
            @"hs.settings を含む環境設定を初期化します。settings.ini などの ~/.les 内のファイルとキーチェーンのキーは残ります。")];
        [alert setAlertStyle:NSAlertStyleWarning];

        if ([alert runModal] == NSAlertSecondButtonReturn) {

            // Reset Preferences:
            NSDictionary * allObjects;
            allObjects = [[NSUserDefaults standardUserDefaults] dictionaryRepresentation];
            for(NSString *key in allObjects)
            {
                [[NSUserDefaults standardUserDefaults] removeObjectForKey: key];
            }
            [[NSUserDefaults standardUserDefaults] synchronize];

        }
    }

    [[NSDistributedNotificationCenter defaultCenter] addObserver:self selector:@selector(accessibilityChanged:) name:@"com.apple.accessibility.api" object:nil];

    // Remove our early event manager handler so hs.urlevent can register for it later, if the user has it configured to
    [[NSAppleEventManager sharedAppleEventManager] removeEventHandlerForEventClass:kInternetEventClass andEventID:kAEGetURL];

    if(NSClassFromString(@"XCTest") != nil) {
        // Hammerspoon Tests
        NSLog(@"in testing mode!");
        isTesting = YES;

        NSBundle *mainBundle = [NSBundle mainBundle];
        NSBundle *bundle = [NSBundle bundleWithPath:[NSString stringWithFormat:@"%@/Contents/Plugins/Hammerspoon Tests.xctest", mainBundle.bundlePath]];
        NSString *lsUnitPath = [bundle pathForResource:@"lsunit" ofType:@"lua"];
        const char *fsPath = [lsUnitPath fileSystemRepresentation];

        if (!fsPath) {
            NSLog(@"Unable to find lsunit.lua in Hammerspoon Tests.xctest. We're about to crash, sorry!");
            abort();
        } else {
            NSLog(@"testing lsunit.lua");
        }
        MJConfigFile = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:fsPath length:strlen(fsPath)];
    } else if ([[[NSProcessInfo processInfo] environment] objectForKey:@"XCTESTING"]) {
        // Hammerspoon UI Tests
        NSLog(@"in UI testing mode");
        NSString *initPath = [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingString:@"/Hammerspoon UI Tests-Runner.app/Contents/PlugIns/Hammerspoon UI Tests.xctest/Contents/Resources/init.lua"];
        const char *fsPath = [initPath fileSystemRepresentation];

        if (!fsPath) {
            NSLog(@"Unable to find init.lua in Hammerspoon UI Tests. We're about to crash, sorry!");
            abort();
        } else {
            NSLog(@"UI testing init.lua");
        }
        MJConfigFile = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:fsPath length:strlen(fsPath)];
        [self showConsoleWindow:nil];
    } else {
        // No test environment detected, this is a live user run
        NSString* userMJConfigFile = [[NSUserDefaults standardUserDefaults] stringForKey:@"MJConfigFile"];
        if (userMJConfigFile) MJConfigFile = userMJConfigFile ;

        // Ensure we have a Spoons directory
        NSString *spoonsPath = [MJConfigDirAbsolute() stringByAppendingPathComponent:@"Spoons"];
        // Spoons are optional. Preserve a conflicting file and let the rest
        // of LES start even when this directory cannot be created.
        if (!MJEnsureDirectoryExists(spoonsPath)) {
            NSLog(@"Spoons directory unavailable. Check the configuration folder and its permissions.");
        }
    }

    // Become the handler for events from macOS Services
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"LESAllowServices"]) [NSApp setServicesProvider:self];

    MJEnsureDirectoryExists(MJConfigDir());
    [[NSFileManager defaultManager] changeCurrentDirectoryPath:MJConfigDir()];

    [self registerDefaultDefaults];

    // Become the Sparkle delegate, if it's available
    if (NSClassFromString(@"SUUpdater")) {
        NSString *frameworkPath = [[[NSBundle mainBundle] privateFrameworksPath] stringByAppendingPathComponent:@"Sparkle.framework"];
        if ([[NSBundle bundleWithPath:frameworkPath] load]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wundeclared-selector"
            id sharedUpdater = [NSClassFromString(@"SUUpdater")  performSelector:@selector(sharedUpdater)];
            NSMethodSignature * mySignature = [NSClassFromString(@"SUUpdater") instanceMethodSignatureForSelector:@selector(setDelegate:)];
            NSInvocation * myInvocation = [NSInvocation invocationWithMethodSignature:mySignature];
            [myInvocation setTarget:sharedUpdater];
            // even though signature specifies this, we need to specify it in the invocation, since the signature is re-usable
            // for any method which accepts the same signature list for the target.
            [myInvocation setSelector:@selector(setDelegate:)];
            [myInvocation setArgument:(void *)&self atIndex:2];
            [myInvocation invoke];
#pragma clang diagnostic pop
        }
    }

    MJMenuIconSetup(self.menuBarMenu);
    MJDockIconSetup();
    [[MJConsoleWindowController singleton] setup];
    MJLuaCreate();

    //if (!MJAccessibilityIsEnabled())
    //    [[MJPreferencesWindowController singleton] showWindow: nil];
}

// Dragging & Dropping of Text to Dock Item
-(void) processDockIconDraggedText:(NSPasteboard *)pboard userData:(NSString *)userData error:(NSString **)error {
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"LESAllowServices"]) return;
    NSString *pboardString = [pboard stringForType:NSPasteboardTypeString];
    if (pboardString) textDroppedToDockIcon(pboardString);
}

// Dragging & Dropping of File to Dock Item
-(void) processDockIconDraggedFile:(NSPasteboard *)pboard userData:(NSString *)userData error:(NSString **)error {
    if (![[NSUserDefaults standardUserDefaults] boolForKey:@"LESAllowServices"]) return;
    NSArray<NSURL *> *files = [pboard readObjectsForClasses:@[NSURL.class]
                                                   options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
    for (NSURL *file in files) {
        if (file.isFileURL && file.path.isAbsolutePath) fileDroppedToDockIcon(file.path);
    }
}

- (void) accessibilityChanged:(NSNotification*)note {
    HSNSLOG(@"accessibilityChanged: %@", MJAccessibilityIsEnabled() ? @"ENABLED" : @"DISABLED");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        callAccessibilityStateCallback();
    });
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    MJLuaDestroy();
    return NSTerminateNow;
}

- (void) registerDefaultDefaults {
    [[NSUserDefaults standardUserDefaults]
     registerDefaults: @{@"NSApplicationCrashOnExceptions": @YES,
                         MJShowDockIconKey: @NO,
                         MJShowMenuIconKey: @YES,
                         HSAutoLoadExtensions: @YES,
                         HSUploadCrashDataKey: @NO,
                         HSAppleScriptEnabledKey: @NO,
                         HSOpenConsoleOnDockClickKey: @YES,
                         HSPreferencesDarkModeKey: @NO,
                         HSConsoleDarkModeKey: @NO,
                         }];
}

- (IBAction) reloadConfig:(id)sender {
    MJLuaReplace();
}

- (IBAction) showConsoleWindow:(id)sender {
    LESActivate();
    [[MJConsoleWindowController singleton] showWindow: nil];
}

- (IBAction) showPreferencesWindow:(id)sender {
    LESActivate();
    [[MJPreferencesWindowController singleton] showWindow: nil];
}

- (IBAction) showAboutPanel:(id)sender {
    LESActivate();
    @try {
        [[NSApplication sharedApplication] orderFrontStandardAboutPanel: nil];
    } @catch (NSException *exception) {
        [LuaSkin logError:@"Unable to open About dialog. This may mean your Hammerspoon installation is corrupt. Please re-install it!"];
    }
}

- (IBAction) quitHammerspoon:(id)sender {
    [[NSApplication sharedApplication] terminate:nil];
}

- (void)showConfigOpenError {
    NSAlert *alert = [NSAlert new];
    alert.messageText = LESLocalized(@"Unable to open init.lua", @"init.lua を開けませんでした");
    alert.informativeText = LESLocalized(@"Check the configuration folder permissions and your text editor.",
                                         @"設定フォルダのアクセス権とテキストエディタを確認してください。");
    [alert runModal];
}

- (IBAction) openConfig:(id)sender {
    NSURL *url = [NSURL fileURLWithPath:MJConfigFileFullPath()];
    if (![NSFileManager.defaultManager fileExistsAtPath:url.path] &&
        ![[NSData data] writeToURL:url options:NSDataWritingWithoutOverwriting error:nil]) {
        [self showConfigOpenError];
        return;
    }
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    if ([workspace openURL:url]) return;
    NSURL *editor = [workspace URLForApplicationWithBundleIdentifier:@"com.apple.TextEdit"];
    if (!editor) {
        [self showConfigOpenError];
        return;
    }
    [workspace openURLs:@[url] withApplicationAtURL:editor configuration:NSWorkspaceOpenConfiguration.configuration
        completionHandler:^(NSRunningApplication *app, NSError *error) {
            if (!app || error) dispatch_async(dispatch_get_main_queue(), ^{ [self showConfigOpenError]; });
        }];
}

- (void)showMjolnirMigrationNotification {
    NSAlert *alert = [[NSAlert alloc] init];
    [alert addButtonWithTitle:@"OK"];
    alert.messageText = LESLocalized(@"Previous launch crashed", @"前回の起動時にクラッシュしました");
    alert.informativeText = LESLocalized(
        @"Your init.lua loads Mjolnir modules. See the Hammerspoon API documentation to migrate your configuration.",
        @"init.lua が Mjolnir モジュールを読み込んでいます。Hammerspoon の API ドキュメントに従って設定を移行してください。");
    [alert setAlertStyle:NSAlertStyleCritical];
    [alert runModal];
}

#pragma mark - Sparkle delegate methods
- (void)updater:(id)updater didFindValidUpdate:(id)update {
    NSLog(@"Update found: %@ (Build: %@)", [update valueForKey:@"displayVersionString"], [update valueForKey:@"versionString"]);
    self.updateAvailable = [update valueForKey:@"versionString"];
    self.updateAvailableDisplayVersion = [update valueForKey:@"displayVersionString"];
}

- (void)updaterDidNotFindUpdate:(id)update {
    self.updateAvailable = nil;
    self.updateAvailableDisplayVersion = nil;
}

@end

int main(int argc, const char * argv[]) {
    return NSApplicationMain(argc, argv);
}
