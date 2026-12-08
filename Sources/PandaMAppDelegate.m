/**
 * @file PandaMAppDelegate.m
 * @brief Implementation of the AppDelegate for PandaM
 *
 * Contains startup routines, and other interfaces with the OS
 */

#import <MediaPlayer/MediaPlayer.h>
#import <CFNetwork/CFNetworkErrors.h>

#import "PandaMAppDelegate.h"
// Add this to the top with other imports:
#import <AudioToolbox/AudioToolbox.h>

#import "AuthController.h"
#import "HistoryController.h"
#import "Integration/Keychain.h"
#import "PlaybackController.h"
#import "PreferencesController.h"
#import "StationController.h"
#import "StationsController.h"
#import "Notifications.h"
#import "PandaM-Swift.h"

// strftime_l()
#include <xlocale.h>

#define PANDAM_LOG_DIRECTORY_PATH @"~/Library/Logs/PandaM/"

@interface PandaMAppDelegate ()

@property (readonly) NSString *pandamLogFile;
@property (readonly, nonatomic) FILE *pandamLogFileHandle;
+ (MPMediaItemArtwork *)mediaItemArtworkForImage:(NSImage *)image;
- (void)updateNowPlayingInfoForPlaybackState:(MPNowPlayingPlaybackState)playbackState;
- (void)playbackArtworkChanged:(NSNotification *)notification;

@end

@implementation PandaMAppDelegate

@synthesize stations, auth, playback, pandora, history, station,
             scrobbler, networkManager, preferences;

- (id) init {
  if ((self = [super init])) {
    pandora = [[Pandora alloc] init];
    _debugMode = NO;
  }
  return self;
}

- (void)dealloc {
  if (self.pandamLogFileHandle) {
    fclose(self.pandamLogFileHandle);
  }
}

// dummy callback functions before initializeModernAudioSystem:
static void DummyPropertyListenerProc(void *inClientData,
                                     AudioFileStreamID inAudioFileStream,
                                     AudioFileStreamPropertyID inPropertyID,
                                     UInt32 *ioFlags) {
    // Empty dummy callback
}

static void DummyPacketsProc(void *inClientData,
                           UInt32 inNumberBytes,
                           UInt32 inNumberPackets,
                           const void *inInputData,
                           AudioStreamPacketDescription *inPacketDescriptions) {
    // Empty dummy callback
}

#pragma mark - Audio System Initialization
- (void)initializeModernAudioSystem {
    @autoreleasepool {
        NSLog(@"Initializing modern audio system at app startup...");
        
        // Simplified macOS audio setup without CoreAudio framework dependencies
        AudioComponentDescription descriptions[] = {
            {
                .componentType = kAudioUnitType_Output,
                .componentSubType = kAudioUnitSubType_DefaultOutput,
                .componentManufacturer = kAudioUnitManufacturer_Apple
            },
            {
                .componentType = kAudioUnitType_Output,
                .componentSubType = kAudioUnitSubType_HALOutput,
                .componentManufacturer = kAudioUnitManufacturer_Apple
            },
            {
                .componentType = kAudioUnitType_FormatConverter,
                .componentSubType = kAudioUnitSubType_AUConverter,
                .componentManufacturer = kAudioUnitManufacturer_Apple
            }
        };
        
        int componentCount = sizeof(descriptions) / sizeof(descriptions[0]);
        for (int i = 0; i < componentCount; i++) {
            @autoreleasepool {
                AudioComponent component = AudioComponentFindNext(NULL, &descriptions[i]);
                if (component) {
                    NSLog(@"Modern audio component %d initialized successfully", i);
                } else {
                    NSLog(@"Failed to find audio component %d", i);
                }
            }
        }
        
        // Pre-load AAC decoder - use dispatch to avoid blocking main thread
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            @autoreleasepool {
                AudioFileStreamID testStream;
                OSStatus err = AudioFileStreamOpen(NULL, DummyPropertyListenerProc, DummyPacketsProc,
                                                  kAudioFileAAC_ADTSType, &testStream);
                if (err == 0) {
                    NSLog(@"AAC decoder pre-loaded successfully");
                    AudioFileStreamClose(testStream);
                } else {
                    NSLog(@"AAC decoder pre-load failed: %d", (int)err);
                }
            }
        });
        
        NSLog(@"Modern audio system initialization complete");
    }
}

static BOOL PMRunningUnitTests(void) {
  return NSProcessInfo.processInfo.environment[@"XCTestConfigurationFilePath"] != nil;
}

#pragma mark - NSApplicationDelegate

- (BOOL) applicationShouldHandleReopen:(NSApplication *)theApplication
                    hasVisibleWindows:(BOOL)flag {
  if (!flag) {
    [PMWindowManager.shared showMainWindow];
  }

  return YES;
}

- (NSMenu *)applicationDockMenu:(NSApplication *)sender {
  NSMenu *menu = [[NSMenu alloc] init];
  NSMenuItem *menuItem;
  Song *song = [[playback playing] playingSong];
  if (song != nil) {
    [menu addItemWithTitle:@"Now Playing" action:nil keyEquivalent:@""];
    [menu addItemWithTitle:[@"   " stringByAppendingString:song.title] action:nil keyEquivalent:@""];
    [menu addItemWithTitle:[@"   " stringByAppendingString:song.artist] action:nil keyEquivalent:@""];
    [menu addItem:[NSMenuItem separatorItem]];
  }
  NSString *title;
  if ([[playback playing] isPaused] || song == nil) {
    title = @"Play";
  } else {
    title = @"Pause";
  }
  menuItem = [menu addItemWithTitle:title
                             action:@selector(playpause:)
                      keyEquivalent:@""];
  [menuItem setTarget:playback];
  menuItem = [menu addItemWithTitle:@"Like"
                             action:@selector(like:)
                      keyEquivalent:@""];
  [menuItem setTarget:playback];
  if ([[song nrating] intValue] == 1) {
    menuItem.state = NSControlStateValueOn;
  }
  menuItem = [menu addItemWithTitle:@"Dislike"
                             action:@selector(dislike:)
                      keyEquivalent:@""];
  [menuItem setTarget:playback];
  menuItem = [menu addItemWithTitle:@"Skip to Next Song"
                             action:@selector(next:)
                      keyEquivalent:@""];
  [menuItem setTarget:playback];
  menuItem = [menu addItemWithTitle:@"Tired of Song"
                             action:@selector(tired:)
                      keyEquivalent:@""];
  [menuItem setTarget:playback];
  return menu;
}

#pragma mark -

- (void) showLoader {
  [PMPlayerModel.shared noteLoading];
}

- (void) migrateDefaults:(NSUserDefaults*) defaults {
  NSDictionary *map = @{
    @"pandam.please-scrobble":          PLEASE_SCROBBLE,
    @"pandam.please-scrobble-likes":    PLEASE_SCROBBLE_LIKES,
    @"pandam.only-scrobble-likes":      ONLY_SCROBBLE_LIKED,
    @"pandam.please-growl":             PLEASE_GROWL,
    @"pandam.please-growl-new":         PLEASE_GROWL_NEW,
    @"pandam.please-growl-play":        PLEASE_GROWL_PLAY,
    @"pandam.audio-quality":            DESIRED_QUALITY
  };

  NSDictionary *d = [defaults dictionaryRepresentation];

  for (NSString *key in d) {
    NSString *newKey = map[key];
    if (newKey == nil) continue;
    [defaults setObject:[defaults objectForKey:key]
                 forKey:map[key]];
    [defaults removeObjectForKey:key];
  }

  NSString *s = [defaults objectForKey:@"pandam.audio-quality"];
  if (s == nil) return;
  if ([s isEqualToString:@"high"]) {
    [defaults setInteger:QUALITY_HIGH forKey:DESIRED_QUALITY];
  } else if ([s isEqualToString:@"med"]) {
    [defaults setInteger:QUALITY_MED forKey:DESIRED_QUALITY];
  } else if ([s isEqualToString:@"low"]) {
    [defaults setInteger:QUALITY_LOW forKey:DESIRED_QUALITY];
  }
}

#pragma mark - NSApplication notifications

- (void)applicationWillFinishLaunching:(NSNotification *)notification {
#if DEBUG
  // Snapshot mode draws the new screens with sample data and quits before
  // anything signs in or saves state.
  if ([PMSnapshots runIfRequested]) {
    exit(0);
  }
#endif
  
  // Initialize modern audio system BEFORE anything else:
  [self initializeModernAudioSystem];

  // Must do this before the app is activated, or the menu bar doesn't draw.
  // <http://stackoverflow.com/questions/7596643/>
  [self updateStatusItemVisibility:nil];
}

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
  NSUInteger flags = ([NSEvent modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask);
  BOOL isOptionPressed = (flags == NSEventModifierFlagOption);
  
  if (isOptionPressed && [self configureLogFile]) {
    _debugMode = YES;
    HMSLog("Starting in debug mode. Log file: %@", self.pandamLogFile);
  }

  [NSApp activateIgnoringOtherApps:YES];

  NSNotificationCenter *notificationCenter = [NSNotificationCenter defaultCenter];

  [notificationCenter addObserver:self selector:@selector(handlePandoraError:)
                             name:PandoraDidErrorNotification object:nil];

  [notificationCenter addObserver:self selector:@selector(handleStreamError:)
                             name:ASStreamError object:nil];

  [notificationCenter addObserver:self selector:@selector(handlePandoraLoggedOut:)
                             name:PandoraDidLogOutNotification object:nil];

  [notificationCenter addObserver:self selector:@selector(songPlayed:)
                             name:StationDidPlaySongNotification object:nil];

  [notificationCenter addObserver:self selector:@selector(playbackStateChanged:)
                             name:ASStatusChangedNotification object:nil];

  [notificationCenter addObserver:self selector:@selector(playbackArtworkChanged:)
                             name:PlaybackArtworkDidChangeNotification object:playback];

  // The new SwiftUI interface's shared state; it only listens to the core.
  [PMPlayerModel.shared start];

  // See http://developer.apple.com/mac/library/qa/qa2004/qa1340.html
  [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver: self
      selector: @selector(receiveSleepNote:)
      name: NSWorkspaceWillSleepNotification object: NULL];

  // Unit tests run inside the app: never sign in there.
  BOOL underTest = PMRunningUnitTests();
  NSString *savedUsername = [self getSavedUsername];
  NSString *savedPassword = [self getSavedPassword];
  if (underTest) {
    // Leave the interface on its loading screen.
  } else if (savedPassword == nil || [savedPassword isEqualToString:@""] ||
      savedUsername == nil || [savedUsername isEqualToString:@""]) {
    [auth show];
  } else {
    [self showLoader];
    [pandora authenticate:[self getSavedUsername]
                 password:[self getSavedPassword]
                  request:nil];
  }

  NSDictionary *app_defaults = @{
    PLEASE_SCROBBLE:            @"0",
    ONLY_SCROBBLE_LIKED:        @"0",
    PLEASE_GROWL:               @"1",
    PLEASE_GROWL_PLAY:          @"0",
    PLEASE_GROWL_NEW:           @"1",
    ENABLED_PROXY:              @PROXY_SYSTEM,
    PROXY_AUDIO:                @"0",
    DESIRED_QUALITY:            @QUALITY_MED,
    SORT_STATIONS:              @SORT_NAME_ASC,
    GROWL_TYPE:                 @GROWL_TYPE_OSX,
    MENU_BAR_ICON:              @YES
  };

  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults registerDefaults:app_defaults];
  [self migrateDefaults:defaults];
  [PMMenuBarController.shared setVisible:PREF_KEY_BOOL(MENU_BAR_ICON)];
  [playback prepareFirst];

  [self updateAlwaysOnTop:nil];
  [PMWindowManager.shared showLaunchWindow];
}

// Required for macOS 10.15+ (Catalina and later)
- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)app {
    return YES;
}

- (void)applicationWillResignActive:(NSNotification *)aNotification {
  [playback saveState];
  [history saveSongs];
}

- (void)applicationWillTerminate:(NSNotification *)aNotification {
    [playback saveState];
    [playback stop];
    [history saveSongs];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    // While the menu bar icon is showing, PandaM keeps playing with no window
    // open; the icon brings a window back.
    return !(PREF_KEY_BOOL(STATUS_BAR_ICON) || PREF_KEY_BOOL(MENU_BAR_ICON));
}

#pragma mark -

- (NSString*) getSavedUsername {
  // Unit tests run inside the app; they must never see the real sign-in.
  if (PMRunningUnitTests()) return nil;
  return [[NSUserDefaults standardUserDefaults] stringForKey:USERNAME_KEY];
}

- (NSString*) getSavedPassword {
  if (PMRunningUnitTests()) return nil;
  NSString *user = [self getSavedUsername];
  if (user.length == 0) return nil;
  return KeychainGetPassword(user);
}

- (void) saveUsername: (NSString*) username password: (NSString*) password {
  [[NSUserDefaults standardUserDefaults] setObject:username forKey:USERNAME_KEY];
  KeychainSetItem(username, password);
}

- (void) retry:(id)sender {
  [autoRetry invalidate];
  autoRetry = nil;
  if (lastRequest != nil) {
    [pandora sendRequest:lastRequest];
    lastRequest = nil;
    if ([playback playing] && ([[playback playing] isPlaying] ||
                               [[playback playing] isPaused])) {
      [PMPlayerModel.shared noteReady];
    } else {
      [self showLoader];
    }
  }
}

- (void) tryRetry {
  if (lastRequest != nil) {
    [self retry:nil];
  }
}

- (NSString*) stateDirectory:(NSString *)file {
  NSFileManager *fileManager = [NSFileManager defaultManager];

  NSString *folder = @"~/Library/Application Support/PandaM/";
  folder = [folder stringByExpandingTildeInPath];
  BOOL hasFolder = YES;

  if ([fileManager fileExistsAtPath: folder] == NO) {
    hasFolder = [fileManager createDirectoryAtPath:folder
                       withIntermediateDirectories:YES
                                        attributes:nil
                                             error:NULL];
  }

  if (!hasFolder) {
    return nil;
  }

  return [folder stringByAppendingPathComponent: file];
}

#pragma mark - Actions

- (IBAction) updateAlwaysOnTop:(id)sender {
  [PMWindowManager.shared applyAlwaysOnTop];
}

- (IBAction) activate:(id)sender {
  // The SwiftUI windows replaced the old main window.
  [PMWindowManager.shared showMainWindow];
}

- (IBAction)showMainWindow:(id)sender {
  [self activate:nil];
}

#pragma mark - Status item display

- (IBAction) updateStatusItemVisibility:(id)sender {
  /* Transform the application appropriately */
  ProcessSerialNumber psn = { 0, kCurrentProcess };
  if (!PREF_KEY_BOOL(STATUS_BAR_ICON)) {
    TransformProcessType(&psn, kProcessTransformToForegroundApplication);

    if (sender != nil) {
      /* If we're not executing at process launch, then the menu bar will be shown
         but be unusable until we switch to another application and back to PandaM */
      
      // Fix: Use modern NSWorkspace API instead of deprecated method
      NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
      NSURL *dockURL = [workspace URLForApplicationWithBundleIdentifier:@"com.apple.dock"];
      
      if (dockURL) {
        NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
        [workspace openApplicationAtURL:dockURL
                          configuration:configuration
                      completionHandler:^(NSRunningApplication * _Nullable app, NSError * _Nullable error) {
          if (error) {
            NSLog(@"Failed to launch Dock: %@", error);
          }
        }];
      } else {
        NSLog(@"Could not find Dock application");
      }
      
      [NSApp activateIgnoringOtherApps:YES];
    }
    [self updateDockIcon:sender];
    return;
  }

  if (sender != nil) {
    /* If we're not executing at process launch, then the menu bar will remain visible
       but unusable; hide/show PandaM to fix it */
    /* Causes underlying window to activate briefly, but no other solution I could find */
    [NSApp hide:nil];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
      TransformProcessType(&psn, kProcessTransformToUIElementApplication);
      dispatch_async(dispatch_get_main_queue(), ^{
        [NSApp activateIgnoringOtherApps:YES];
        [[NSApp mainWindow] makeKeyAndOrderFront:nil]; // restores mouse cursor
      });
    });
  }

  // The menu bar icon itself is PMMenuBarController (always available, not
  // only in menu-bar-only mode), so no second status item is made here.
}

- (NSImage *) buildPlayPauseAlbumArtImage:(NSSize)size {
    
  NSImage *icon;

  // Build base image
  NSData *data = [playback lastImg];
  icon = (data) ? [[NSImage alloc] initWithData:data] :
                  [NSImage imageNamed:@"missing-album"];
  [icon setSize:size];
  
  // draw the overlay image (if there is album art)
  if (data && PREF_KEY_BOOL(ALBUM_ART_PLAY_PAUSE)) {
    NSImage *overlay = [NSImage imageNamed:(playback.playing.isPlaying) ?
                        @"play" : @"pause"];
    
    int playPauseSize = size.width * 2 / 3;
    int playPauseOffset = (size.width - playPauseSize)/ 2;
    
    NSSize overlaySize = {.width = playPauseSize, .height = playPauseSize};
    [overlay setSize:overlaySize];
    
    [icon lockFocus];
    CGContextSetShadowWithColor([NSGraphicsContext currentContext].CGContext,
                                CGSizeMake(0, 0), 120, [NSColor whiteColor].CGColor);
    [overlay drawInRect:NSMakeRect(playPauseOffset, playPauseOffset,
                                   [overlay size].width, [overlay size].height)
               fromRect:NSZeroRect
              operation:NSCompositingOperationSourceOver
               fraction:1.0];
    [icon unlockFocus];
  }
  
  return icon;
}

- (IBAction) updateDockIcon:(id)sender {
  if (PREF_KEY_BOOL(DOCK_ICON_ALBUM_ART)) {
    NSSize size = {.width = 1024, .height = 1024};
    [NSApp setApplicationIconImage:[self buildPlayPauseAlbumArtImage:size]];
  } else {
    [NSApp setApplicationIconImage:nil];
  }
}

#pragma mark - Internal notifications

- (void) songPlayed:(NSNotification*) not {
  MPNowPlayingInfoCenter *nowPlayingInfoCenter = [MPNowPlayingInfoCenter defaultCenter];
  [self updateNowPlayingInfoForPlaybackState:nowPlayingInfoCenter.playbackState];
}

+ (MPMediaItemArtwork *)mediaItemArtworkForImage:(NSImage *)image {
  if (image == nil || image.size.width <= 0 || image.size.height <= 0) {
    return nil;
  }

  NSImage *sourceImage = [image copy];
  return [[MPMediaItemArtwork alloc]
      initWithBoundsSize:sourceImage.size
          requestHandler:^NSImage *(CGSize requestedSize) {
    if (requestedSize.width <= 0 || requestedSize.height <= 0) {
      return sourceImage;
    }

    NSImage *requestedImage = [sourceImage copy];
    requestedImage.size = NSSizeFromCGSize(requestedSize);
    return requestedImage;
  }];
}

- (void)updateNowPlayingInfoForPlaybackState:(MPNowPlayingPlaybackState)nowPlayingState {
  if (![MPNowPlayingInfoCenter class]) {
    return;
  }

  MPNowPlayingInfoCenter *nowPlayingInfoCenter = [MPNowPlayingInfoCenter defaultCenter];
  Station *playing = [playback playing];
  Song *song = [playing playingSong];
  if (song == nil) {
    nowPlayingInfoCenter.playbackState = MPNowPlayingPlaybackStateUnknown;
    nowPlayingInfoCenter.nowPlayingInfo = nil;
    return;
  }

  double progress = 0, duration = 0;
  [playing progress:&progress];
  [playing duration:&duration];

  NSMutableDictionary *nowPlayingInfo = [@{
    MPNowPlayingInfoPropertyMediaType: @(MPNowPlayingInfoMediaTypeAudio),
    MPMediaItemPropertyArtist: song.artist ?: @"",
    MPMediaItemPropertyAlbumTitle: song.album ?: @"",
    MPMediaItemPropertyTitle: song.title ?: @"",
    MPNowPlayingInfoPropertyElapsedPlaybackTime: @(progress),
    MPNowPlayingInfoPropertyPlaybackRate: @(nowPlayingState == MPNowPlayingPlaybackStatePlaying ? 1. : 0.),
    MPMediaItemPropertyPlaybackDuration: @(duration)
  } mutableCopy];

  if (playback.artImage != nil && playback.artImageSong == song) {
    MPMediaItemArtwork *artwork = [[self class] mediaItemArtworkForImage:playback.artImage];
    if (artwork != nil) {
      nowPlayingInfo[MPMediaItemPropertyArtwork] = artwork;
    }
  }

  nowPlayingInfoCenter.nowPlayingInfo = nowPlayingInfo;
  nowPlayingInfoCenter.playbackState = nowPlayingState;
}

- (void)playbackArtworkChanged:(NSNotification *)notification {
  Song *artworkSong = notification.userInfo[@"song"];
  if (artworkSong != playback.playing.playingSong) {
    return;
  }

  MPNowPlayingInfoCenter *nowPlayingInfoCenter = [MPNowPlayingInfoCenter defaultCenter];
  [self updateNowPlayingInfoForPlaybackState:nowPlayingInfoCenter.playbackState];
}

- (void)playbackStateChanged:(NSNotification*) not {
  AudioStreamer *stream = [not object];
  BOOL streamIsPlaying = [stream isPlaying];
  if (!PREF_KEY_BOOL(STATUS_BAR_ICON)) {
    [self updateDockIcon:nil];
  }

  MPNowPlayingPlaybackState nowPlayingState = MPNowPlayingPlaybackStateUnknown;
  if (streamIsPlaying)
    nowPlayingState = MPNowPlayingPlaybackStatePlaying;
  else if ([stream isPaused])
    nowPlayingState = MPNowPlayingPlaybackStatePaused;
  else if ([stream isDone])
    nowPlayingState = MPNowPlayingPlaybackStateStopped;

  [self updateNowPlayingInfoForPlaybackState:nowPlayingState];
}

- (void) receiveSleepNote: (NSNotification*) note {
  [[playback playing] pause];
}

- (void) handleStreamError: (NSNotification*) notification {
  Station *stationFromError = [playback playing];

  NSString *err = nil;
  if ([stationFromError respondsToSelector:@selector(streamNetworkError)]) {
    err = [stationFromError streamNetworkError];
  } else {
    NSNumber *code = notification.userInfo[ASStreamErrorCodeKey];
    err = code != nil ? [NSString stringWithFormat:@"Stream error (%@)", code] : @"Stream error";
  }

  [PMPlayerModel.shared noteError:err ?: @"Stream error"];
  [PMWindowManager.shared showAttention];
}

- (void) handlePandoraError: (NSNotification*) notification {
  
  // Log thread information
  NSLog(@"[DEBUG] handlePandoraError called on thread: %@, isMainThread: %d",
         [NSThread currentThread], [NSThread isMainThread]);
  

  // Ensure we're on the main thread for UI operations
  if (![NSThread isMainThread]) {
    NSLog(@"[DEBUG] Dispatching handlePandoraError to main thread");
    dispatch_async(dispatch_get_main_queue(), ^{
      [self handlePandoraError:notification];
    });
    return;
  }

  
  NSDictionary *info = [notification userInfo];
  NSString *err      = info[@"error"];
  NSNumber *pandoraCode = info[@"pandoraCode"];
  NSNumber *nsErrorCode = info[@"nsErrorCode"];
  NSString *nsErrorDomain = info[@"nsErrorDomain"];
  NSLogd(@"error received %@", info);
  NSLog(@"[DEBUG] Pandora error code: %@, network error domain: %@, network error code: %@, error message: %@",
        pandoraCode, nsErrorDomain, nsErrorCode, err);
  /* If this is a generic error (like a network error) it's possible to retry.
   Otherewise if it's a Pandora error (with a code listed) there's likely
   nothing we can do about it */
  lastRequest = nil;
  int code = [pandoraCode intValue];
  BOOL manualProxyEnabled = PREF_KEY_INT(ENABLED_PROXY) != PROXY_SYSTEM;
  if (pandoraCode != nil) {
    NSString *other = [Pandora stringForErrorCode:code];
    if (other != nil) {
      NSLog(@"[DEBUG] Using mapped error string: %@ for code: %d", other, code);
      err = other;
    }
  } else if ([nsErrorDomain isEqualToString:NSURLErrorDomain] &&
             nsErrorCode.integerValue == NSURLErrorTimedOut) {
    if (manualProxyEnabled) {
      err = NSLocalizedString(@"The proxy did not complete the Pandora request before it timed out. Check the proxy address, port, and login, then try again.",
                              @"Manual proxy timeout error");
    } else {
      err = NSLocalizedString(@"The Pandora request timed out. Check your network or system proxy settings, then try again.",
                              @"Network timeout error");
    }
  } else if (manualProxyEnabled &&
             [nsErrorDomain isEqualToString:NSURLErrorDomain] &&
             (nsErrorCode.integerValue == NSURLErrorServerCertificateHasBadDate ||
              nsErrorCode.integerValue == NSURLErrorServerCertificateUntrusted ||
              nsErrorCode.integerValue == NSURLErrorServerCertificateHasUnknownRoot ||
              nsErrorCode.integerValue == NSURLErrorServerCertificateNotYetValid)) {
    err = NSLocalizedString(@"The proxy or network supplied an invalid certificate for Pandora. PandaM refused the connection to protect your login.",
                            @"Manual proxy TLS certificate error");
  } else if (manualProxyEnabled &&
             [nsErrorDomain isEqualToString:(NSString *)kCFErrorDomainCFNetwork] &&
             (nsErrorCode.integerValue == kCFErrorHTTPProxyConnectionFailure ||
              nsErrorCode.integerValue == kCFErrorHTTPSProxyConnectionFailure ||
              nsErrorCode.integerValue == kCFStreamErrorHTTPSProxyFailureUnexpectedResponseToCONNECTMethod)) {
    err = NSLocalizedString(@"The proxy refused or could not create a secure connection to Pandora. Check that it supports HTTPS CONNECT and permits Pandora connections.",
                            @"Manual HTTP proxy tunnel error");
  } else if (manualProxyEnabled &&
             (([nsErrorDomain isEqualToString:(NSString *)kCFErrorDomainCFNetwork] &&
               nsErrorCode.integerValue == kCFErrorHTTPBadProxyCredentials) ||
              ([nsErrorDomain isEqualToString:@"HTTPError"] &&
               nsErrorCode.integerValue == 407))) {
    err = NSLocalizedString(@"The proxy rejected its login credentials. Check the proxy username and password, then try again.",
                            @"Manual proxy credentials error");
  } else if (manualProxyEnabled &&
             [nsErrorDomain isEqualToString:NSURLErrorDomain] &&
             (nsErrorCode.integerValue == NSURLErrorCannotConnectToHost ||
              nsErrorCode.integerValue == NSURLErrorNetworkConnectionLost ||
              nsErrorCode.integerValue == NSURLErrorNotConnectedToInternet)) {
    err = NSLocalizedString(@"PandaM could not connect through the proxy. Check the proxy address, port, availability, and network connection.",
                            @"Manual proxy connection error");
  }

  if (pandoraCode != nil) {
    NSLog(@"[DEBUG] Handling specific error code: %d", code);

    switch (code) {
      case INVALID_SYNC_TIME:
      case INVALID_AUTH_TOKEN: {
        NSLog(@"[DEBUG] Auth token or sync time invalid, attempting reauth");
        NSString *user = [self getSavedUsername];
        NSString *pass = [self getSavedPassword];
        if (user == nil || pass == nil) {
          NSLog(@"[DEBUG] No saved credentials, showing auth failure");
          [[playback playing] pause];
          [auth authenticationFailed:notification error:err];
        } else {
          // Create a local copy of the request
          PandoraRequest *originalRequest = [[pandora lastFailedRequest] copy];
          NSLog(@"[DEBUG] Have credentials, reauthing with request: %@", originalRequest);
          
          // Do logout and re-auth with proper sequencing
          dispatch_async(dispatch_get_main_queue(), ^{
            NSLog(@"[DEBUG] Performing logout and reauth");
            [self->pandora logoutNoNotify];
            [self->pandora authenticate:user
                              password:pass
                               request:originalRequest];
          });
        }
        return;
      }


        /* Oddly enough, the same error code is given our for invalid login
         information as is for invalid partner login information... */
      case INVALID_PARTNER_LOGIN:
      case INVALID_USERNAME:
      case INVALID_PASSWORD:
        NSLog(@"[DEBUG] Invalid credentials, showing auth failure");

        [[playback playing] pause];
        [auth authenticationFailed:notification error:err];
        return;

      case NO_SEEDS_LEFT:
        NSLog(@"[DEBUG] No seeds left error, handling in station controller");

        [station seedFailedDeletion:notification];
        return;

      default:
        NSLog(@"[DEBUG] Unhandled specific error code: %d", code);
        break;
    }
  }
  NSLog(@"[DEBUG] General error handling, showing error view");
  lastRequest = [pandora lastFailedRequest];
  [PMPlayerModel.shared noteError:err];
  [PMWindowManager.shared showAttention];
  [autoRetry invalidate];

  // From the unofficial Pandora API documentation ( http://6xq.net/playground/pandora-apidoc/json/errorcodes/ ):
  // code 0 == INTERNAL, "It can denote that your account has been temporarily blocked due to having too frequent station.getPlaylist calls."
  // code 1039 == PLAYLIST_EXCEEDED, "Returned on excessive calls to station.getPlaylist. Error self clears (probably 1 hour)."
  if (code != 0 && code != 1039) {
    NSLog(@"[DEBUG] Setting up auto-retry for error code: %d", code);
    autoRetry = [NSTimer scheduledTimerWithTimeInterval:20
                                                 target:self
                                               selector:@selector(retry:)
                                               userInfo:nil
                                                repeats:NO];
  }
}

- (void) handlePandoraLoggedOut: (NSNotification*) notification {
  [stations reset];
  [playback reset];
  [station editStation:nil];

  /* Remove our credentials */
  [self saveUsername:@"" password:@""];
  [auth show];
}

#pragma mark - Logging facility

- (BOOL)configureLogFile {
  NSString *pandamStandardizedLogPath = [PANDAM_LOG_DIRECTORY_PATH stringByStandardizingPath];
  NSError *error = nil;
  BOOL logPathCreated = [[NSFileManager defaultManager] createDirectoryAtPath:pandamStandardizedLogPath
                                                  withIntermediateDirectories:YES
                                                                   attributes:nil
                                                                        error:&error];
  if (!logPathCreated) {
    NSLog(@"PandaM: failed to create logging directory \"%@\". Logging is disabled.", pandamStandardizedLogPath);
    return NO;
  }
  
#define CURRENTTIMEBYTES 50
  // Use unlocalized, fixed-format date functions as prescribed in
  // "Data Formatting Guide" section "Consider Unix Functions for Fixed-Format, Unlocalized Dates"
  // https://developer.apple.com/library/ios/documentation/cocoa/Conceptual/DataFormatting/Articles/dfDateFormatting10_4.html
  time_t now;
  struct tm *localNow;
  char currentDateTime[CURRENTTIMEBYTES];
  
  time(&now);
  localNow = localtime(&now);
  strftime_l(currentDateTime, CURRENTTIMEBYTES, "%Y-%m-%d_%H:%M:%S_%z", localNow, NULL);
  
  _pandamLogFile = [[NSString stringWithFormat:@"%@/PandaMLog_%s.log", PANDAM_LOG_DIRECTORY_PATH, currentDateTime] stringByStandardizingPath];
  static dispatch_once_t onceTokenForOpeningLogFile = 0;
  dispatch_once(&onceTokenForOpeningLogFile, ^{
    self->_pandamLogFileHandle = fopen([self.pandamLogFile cStringUsingEncoding:NSUTF8StringEncoding], "a");
    setvbuf(self.pandamLogFileHandle, NULL, _IOLBF, 0);
  });
  return YES;
}

- (void)logMessage:(NSString *)message {
#if DEBUG
    // Keep old behavior of DEBUG mode.
    NSLog(@"%@", message);
#endif
    
    if (self.debugMode) {
      if (self.pandamLogFileHandle) {
        fprintf(self.pandamLogFileHandle, "%s\n", [message cStringUsingEncoding:NSUTF8StringEncoding]);
      } else {
#ifndef DEBUG
        // Fall back on NSLog if the log file did not open properly.
        NSLog(@"%@", message);
#endif
      }
    }
}

@end
