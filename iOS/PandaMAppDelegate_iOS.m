//
//  PandaMAppDelegate_iOS.m
//
//  Starts the shared core on iOS: creates the controllers, signs in with the
//  saved details, keeps the audio session and the lock screen in step, and
//  handles Pandora errors the way the Mac delegate does.
//

#import <AVFoundation/AVFoundation.h>
#import <CFNetwork/CFNetworkErrors.h>
#import <MediaPlayer/MediaPlayer.h>

#import "PandaMAppDelegate.h"
#import "AudioStreamer/AudioStreamer.h"
#import "AuthController.h"
#import "HistoryController.h"
#import "Integration/Keychain.h"
#import "NetworkConnection.h"
#import "Notifications.h"
#import "PlaybackController.h"
#import "PreferencesController.h"
#import "StationsController.h"
#import "PandaM-Swift.h"

static PandaMAppDelegate *gSharedDelegate = nil;

PandaMAppDelegate *PMSharedAppDelegate(void) {
  return gSharedDelegate;
}

@implementation PandaMAppDelegate {
  PandoraRequest *lastRequest;
  NSTimer *autoRetry;
  /// Paused by an interruption (a call, Siri), so resume when it ends.
  BOOL resumeAfterInterruption;
}

@synthesize pandora = _pandora, stations = _stations, history = _history,
            auth = _auth, playback = _playback, preferences = _preferences;

+ (PandaMAppDelegate *)shared {
  return gSharedDelegate;
}

- (instancetype)init {
  if ((self = [super init])) {
    gSharedDelegate = self;
    // Live equalizer analysis (iOS only; see ASSpectrumTap).
    [AudioStreamer setSpectrumEnabled:YES];
    _pandora = [[Pandora alloc] init];
    // The Mac app gets these from MainMenu.xib.
    _auth = [[AuthController alloc] init];
    _stations = [[StationsController alloc] init];
    _history = [[HistoryController alloc] init];
    _playback = [[PlaybackController alloc] init];
    _preferences = [[PreferencesController alloc] init];
    _networkManager = [[NetworkConnection alloc] init];
  }
  return self;
}

#pragma mark - Launch

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults registerDefaults:@{
    ENABLED_PROXY:   @PROXY_SYSTEM,
    PROXY_AUDIO:     @"0",
    DESIRED_QUALITY: @QUALITY_MED,
    SORT_STATIONS:   @SORT_RECENT,
  }];

  [self configureAudioSession];

  // Nib-time setup on the Mac (observers, lock screen commands).
  [_playback awakeFromNib];
  [_preferences awakeFromNib];

  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver:self selector:@selector(handlePandoraError:)
                 name:PandoraDidErrorNotification object:nil];
  [center addObserver:self selector:@selector(handleStreamError:)
                 name:ASStreamError object:nil];
  [center addObserver:self selector:@selector(handlePandoraLoggedOut:)
                 name:PandoraDidLogOutNotification object:nil];
  [center addObserver:self selector:@selector(songPlayed:)
                 name:StationDidPlaySongNotification object:nil];
  [center addObserver:self selector:@selector(playbackStateChanged:)
                 name:ASStatusChangedNotification object:nil];
  [center addObserver:self selector:@selector(playbackArtworkChanged:)
                 name:PlaybackArtworkDidChangeNotification object:_playback];

  [PMPlayerModel.shared start];

  NSString *user = [self getSavedUsername];
  NSString *pass = [self getSavedPassword];
  if (user.length == 0 || pass.length == 0) {
    [_auth show];
  } else {
    [self showLoader];
    [_pandora authenticate:user password:pass request:nil];
  }

  [_playback prepareFirst];
  return YES;
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
  [_playback saveState];
  [_history saveSongs];
}

- (void)applicationWillTerminate:(UIApplication *)application {
  [_playback saveState];
  [_playback stop];
  [_history saveSongs];
}

#pragma mark - Audio session

- (void)configureAudioSession {
  AVAudioSession *session = [AVAudioSession sharedInstance];
  NSError *error = nil;
  if (![session setCategory:AVAudioSessionCategoryPlayback
                       mode:AVAudioSessionModeDefault
                    options:0
                      error:&error]) {
    NSLog(@"PandaM: audio session category failed: %@", error);
  }
  if (![session setActive:YES error:&error]) {
    NSLog(@"PandaM: audio session activation failed: %@", error);
  }

  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver:self selector:@selector(audioInterrupted:)
                 name:AVAudioSessionInterruptionNotification object:session];
  [center addObserver:self selector:@selector(audioRouteChanged:)
                 name:AVAudioSessionRouteChangeNotification object:session];
  [center addObserver:self selector:@selector(mediaServicesReset:)
                 name:AVAudioSessionMediaServicesWereResetNotification object:session];
}

- (void)audioInterrupted:(NSNotification *)note {
  dispatch_async(dispatch_get_main_queue(), ^{
    NSUInteger type = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
    Station *station = [self->_playback playing];
    if (type == AVAudioSessionInterruptionTypeBegan) {
      self->resumeAfterInterruption = [station isPlaying];
      [station pause];
    } else if (type == AVAudioSessionInterruptionTypeEnded) {
      NSUInteger options = [note.userInfo[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue];
      if (self->resumeAfterInterruption &&
          (options & AVAudioSessionInterruptionOptionShouldResume)) {
        [[AVAudioSession sharedInstance] setActive:YES error:nil];
        [station play];
      }
      self->resumeAfterInterruption = NO;
    }
  });
}

/// Pause when headphones are pulled out, as other music apps do.
- (void)audioRouteChanged:(NSNotification *)note {
  NSUInteger reason = [note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue];
  if (reason == AVAudioSessionRouteChangeReasonOldDeviceUnavailable) {
    dispatch_async(dispatch_get_main_queue(), ^{
      [[self->_playback playing] pause];
    });
  }
}

- (void)mediaServicesReset:(NSNotification *)note {
  dispatch_async(dispatch_get_main_queue(), ^{
    [self configureAudioSession];
  });
}

#pragma mark - Calls the shared core makes

- (NSString *)getSavedUsername {
  return [[NSUserDefaults standardUserDefaults] stringForKey:USERNAME_KEY];
}

- (NSString *)getSavedPassword {
  NSString *user = [self getSavedUsername];
  if (user.length == 0) return nil;
  return KeychainGetPassword(user);
}

- (void)saveUsername:(NSString *)username password:(NSString *)password {
  NSString *old = [self getSavedUsername];
  if (username.length == 0 && old.length > 0) {
    KeychainSetItem(old, @"");  // signing out: forget the password
  }
  [[NSUserDefaults standardUserDefaults] setObject:username forKey:USERNAME_KEY];
  if (username.length > 0) KeychainSetItem(username, password);
}

- (void)showLoader {
  [PMPlayerModel.shared noteLoading];
}

- (void)retry:(id)sender {
  [autoRetry invalidate];
  autoRetry = nil;
  if (lastRequest != nil) {
    [_pandora sendRequest:lastRequest];
    lastRequest = nil;
    Station *playing = [_playback playing];
    if (playing && ([playing isPlaying] || [playing isPaused])) {
      [PMPlayerModel.shared noteReady];
    } else {
      [self showLoader];
    }
  }
}

- (void)tryRetry {
  if (lastRequest != nil) [self retry:nil];
}

- (NSString *)stateDirectory:(NSString *)file {
  NSURL *support = [[[NSFileManager defaultManager]
      URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] firstObject];
  NSString *folder = [support.path stringByAppendingPathComponent:@"PandaM"];
  if (folder == nil) return nil;
  if (![[NSFileManager defaultManager] createDirectoryAtPath:folder
                                 withIntermediateDirectories:YES
                                                  attributes:nil
                                                       error:NULL]) {
    return nil;
  }
  return [folder stringByAppendingPathComponent:file];
}

- (void)updateDockIcon:(id)sender {
}

- (void)logMessage:(NSString *)message {
#if DEBUG
  NSLog(@"%@", message);
#endif
}

#pragma mark - Lock screen and Control Center

- (void)songPlayed:(NSNotification *)note {
  [self updateNowPlayingInfo];
}

- (void)playbackArtworkChanged:(NSNotification *)note {
  Song *artworkSong = note.userInfo[@"song"];
  if (artworkSong == _playback.playing.playingSong) [self updateNowPlayingInfo];
}

- (void)playbackStateChanged:(NSNotification *)note {
  [self updateNowPlayingInfo];
}

- (void)updateNowPlayingInfo {
  MPNowPlayingInfoCenter *center = [MPNowPlayingInfoCenter defaultCenter];
  Station *playing = [_playback playing];
  Song *song = [playing playingSong];
  if (song == nil) {
    center.nowPlayingInfo = nil;
    return;
  }

  double progress = 0, duration = 0;
  [playing progress:&progress];
  [playing duration:&duration];

  NSMutableDictionary *info = [@{
    MPNowPlayingInfoPropertyMediaType: @(MPNowPlayingInfoMediaTypeAudio),
    MPMediaItemPropertyArtist: song.artist ?: @"",
    MPMediaItemPropertyAlbumTitle: song.album ?: @"",
    MPMediaItemPropertyTitle: song.title ?: @"",
    MPNowPlayingInfoPropertyElapsedPlaybackTime: @(progress),
    MPNowPlayingInfoPropertyPlaybackRate: @([playing isPlaying] ? 1.0 : 0.0),
    MPMediaItemPropertyPlaybackDuration: @(duration),
  } mutableCopy];

  UIImage *art = _playback.artImage;
  if (art != nil && _playback.artImageSong == song && art.size.width > 0) {
    info[MPMediaItemPropertyArtwork] =
        [[MPMediaItemArtwork alloc] initWithBoundsSize:art.size
                                        requestHandler:^UIImage *(CGSize size) {
          return art;
        }];
  }
  center.nowPlayingInfo = info;
}

#pragma mark - Errors (same handling as the Mac delegate)

- (void)handleStreamError:(NSNotification *)notification {
  Station *station = [_playback playing];
  NSString *err = nil;
  if ([station respondsToSelector:@selector(streamNetworkError)]) {
    err = [station streamNetworkError];
  } else {
    NSNumber *code = notification.userInfo[ASStreamErrorCodeKey];
    err = code != nil ? [NSString stringWithFormat:@"Stream error (%@)", code] : @"Stream error";
  }
  [PMPlayerModel.shared noteError:err ?: @"Stream error"];
}

- (void)handlePandoraError:(NSNotification *)notification {
  if (![NSThread isMainThread]) {
    dispatch_async(dispatch_get_main_queue(), ^{
      [self handlePandoraError:notification];
    });
    return;
  }

  NSDictionary *info = notification.userInfo;
  NSString *err = info[@"error"];
  NSNumber *pandoraCode = info[@"pandoraCode"];
  NSNumber *nsErrorCode = info[@"nsErrorCode"];
  NSString *nsErrorDomain = info[@"nsErrorDomain"];
  NSLogd(@"error received %@", info);

  lastRequest = nil;
  int code = [pandoraCode intValue];
  if (pandoraCode != nil) {
    NSString *other = [Pandora stringForErrorCode:code];
    if (other != nil) err = other;
  } else if ([nsErrorDomain isEqualToString:NSURLErrorDomain] &&
             nsErrorCode.integerValue == NSURLErrorTimedOut) {
    err = @"The request timed out. Check your network, then try again.";
  } else if ([nsErrorDomain isEqualToString:NSURLErrorDomain] &&
             nsErrorCode.integerValue == NSURLErrorNotConnectedToInternet) {
    err = @"You're offline. PandaM will try again when the network is back.";
  }

  if (pandoraCode != nil) {
    switch (code) {
      case INVALID_SYNC_TIME:
      case INVALID_AUTH_TOKEN: {
        NSString *user = [self getSavedUsername];
        NSString *pass = [self getSavedPassword];
        if (user == nil || pass == nil) {
          [[_playback playing] pause];
          [_auth authenticationFailed:notification error:err];
        } else {
          PandoraRequest *originalRequest = [[_pandora lastFailedRequest] copy];
          dispatch_async(dispatch_get_main_queue(), ^{
            [self->_pandora logoutNoNotify];
            [self->_pandora authenticate:user password:pass request:originalRequest];
          });
        }
        return;
      }
      case INVALID_PARTNER_LOGIN:
      case INVALID_USERNAME:
      case INVALID_PASSWORD:
        [[_playback playing] pause];
        [_auth authenticationFailed:notification error:err];
        return;
      default:
        break;
    }
  }

  lastRequest = [_pandora lastFailedRequest];
  [PMPlayerModel.shared noteError:err];
  [autoRetry invalidate];
  // Codes 0 and 1039 mean too many playlist requests; retrying makes it worse.
  if (code != 0 && code != 1039) {
    autoRetry = [NSTimer scheduledTimerWithTimeInterval:20
                                                 target:self
                                               selector:@selector(retry:)
                                               userInfo:nil
                                                repeats:NO];
  }
}

- (void)handlePandoraLoggedOut:(NSNotification *)notification {
  [_stations reset];
  [_playback reset];
  [self saveUsername:@"" password:@""];
  [_auth show];
}

@end
