/**
 * @file PlaybackController.m
 * @brief Implementation of the playback interface for playing/pausing
 *        songs
 *
 * Handles all information regarding playing a station, setting ratings for
 * songs, and listening for notifications. Deals with all user input related
 * to these actions as well
 */

#import <MediaPlayer/MediaPlayer.h>
//#import "Integration/Growler.h"
#import "HistoryController.h"
#import "ImageLoader.h"
#import "PlaybackController.h"
#import "StationsController.h"
#import "PreferencesController.h"
#import "Notifications.h"

BOOL playOnStart = YES;

@interface PlaybackController ()
- (void)configureRemoteCommands;
- (MPRemoteCommandHandlerStatus)performRemoteCommandAction:(BOOL (^)(void))action;
@end

@implementation PlaybackController

@synthesize playing;
@synthesize lastImg;
@synthesize remoteCommandCenter;
@synthesize stationModeService = _stationModeService;

+ (void) setPlayOnStart: (BOOL)play {
  playOnStart = play;
}

+ (BOOL) playOnStart {
  return playOnStart;
}

- (instancetype)init {
  if ((self = [super init])) {
    // Full volume until prepareFirst applies the saved level.
    volumeLevel = 100;
  }
  return self;
}

- (void) awakeFromNib {
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];

  // Progress also decides when a song is scrobbled, so it runs whether or not
  // a window is showing.
  [self startUpdatingProgress];

  [center
     addObserver:self
     selector:@selector(songPlayed:)
     name:StationDidPlaySongNotification
     object:nil];

  // NSDistributedNotificationCenter is for interprocess communication.
  [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                      selector:@selector(pauseOnScreensaverStart:)
                                                          name:AppleScreensaverDidStartDistributedNotification
                                                        object:nil];
  [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                      selector:@selector(playOnScreensaverStop:)
                                                          name:AppleScreensaverDidStopDistributedNotification
                                                        object:nil];
  [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                      selector:@selector(pauseOnScreenLock:)
                                                          name:AppleScreenIsLockedDistributedNotification
                                                        object:nil];
  [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                      selector:@selector(playOnScreenUnlock:)
                                                          name:AppleScreenIsUnlockedDistributedNotification
                                                        object:nil];

  [self configureRemoteCommands];
}

- (MPRemoteCommandHandlerStatus)performRemoteCommandAction:(BOOL (^)(void))action {
  __block BOOL handled = NO;
  dispatch_block_t actionOnMainThread = ^{
    handled = action();
  };
  if ([NSThread isMainThread]) {
    actionOnMainThread();
  } else {
    dispatch_sync(dispatch_get_main_queue(), actionOnMainThread);
  }
  return handled ? MPRemoteCommandHandlerStatusSuccess : MPRemoteCommandHandlerStatusNoSuchContent;
}

- (void)configureRemoteCommands {
  remoteCommandCenter = [MPRemoteCommandCenter sharedCommandCenter];
  __weak typeof(self) weakSelf = self;

  remoteCommandCenter.playCommand.enabled = YES;
  [remoteCommandCenter.playCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    __strong typeof(weakSelf) strongSelf = weakSelf;
    if (strongSelf == nil) {
      return MPRemoteCommandHandlerStatusCommandFailed;
    }
    return [strongSelf performRemoteCommandAction:^BOOL{
      if (strongSelf->playing == nil) {
        return NO;
      }
      return [strongSelf play] || [strongSelf->playing isPlaying];
    }];
  }];

  remoteCommandCenter.pauseCommand.enabled = YES;
  [remoteCommandCenter.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    __strong typeof(weakSelf) strongSelf = weakSelf;
    if (strongSelf == nil) {
      return MPRemoteCommandHandlerStatusCommandFailed;
    }
    return [strongSelf performRemoteCommandAction:^BOOL{
      return [strongSelf pause] || [strongSelf->playing isPaused];
    }];
  }];

  remoteCommandCenter.togglePlayPauseCommand.enabled = YES;
  [remoteCommandCenter.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    __strong typeof(weakSelf) strongSelf = weakSelf;
    if (strongSelf == nil) {
      return MPRemoteCommandHandlerStatusCommandFailed;
    }
    return [strongSelf performRemoteCommandAction:^BOOL{
      if (strongSelf->playing == nil) {
        return NO;
      }
      [strongSelf playpause:nil];
      return YES;
    }];
  }];

  remoteCommandCenter.nextTrackCommand.enabled = YES;
  [remoteCommandCenter.nextTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    __strong typeof(weakSelf) strongSelf = weakSelf;
    if (strongSelf == nil) {
      return MPRemoteCommandHandlerStatusCommandFailed;
    }
    return [strongSelf performRemoteCommandAction:^BOOL{
      if (strongSelf->playing == nil) {
        return NO;
      }
      [strongSelf next:nil];
      return YES;
    }];
  }];

  [remoteCommandCenter.likeCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    __strong typeof(weakSelf) strongSelf = weakSelf;
    if (strongSelf == nil) {
      return MPRemoteCommandHandlerStatusCommandFailed;
    }
    return [strongSelf performRemoteCommandAction:^BOOL{
      if (strongSelf->playing == nil || [strongSelf->playing playingSong] == nil) {
        return NO;
      }
      [strongSelf like:nil];
      return YES;
    }];
  }];
  [remoteCommandCenter.dislikeCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
    __strong typeof(weakSelf) strongSelf = weakSelf;
    if (strongSelf == nil) {
      return MPRemoteCommandHandlerStatusCommandFailed;
    }
    return [strongSelf performRemoteCommandAction:^BOOL{
      if (strongSelf->playing == nil || [strongSelf->playing playingSong] == nil) {
        return NO;
      }
      [strongSelf dislike:nil];
      return YES;
    }];
  }];
}

/* Don't run the timer when playback is paused, the window is hidden, etc. */
- (void) stopUpdatingProgress {
  [progressUpdateTimer invalidate];
  progressUpdateTimer = nil;
}

- (void) startUpdatingProgress {
  if (progressUpdateTimer != nil) return;
  __weak typeof(self) weakSelf = self;
  NSTimer *timer = [NSTimer
    timerWithTimeInterval:1
                 repeats:YES
                   block:^(NSTimer * _Nonnull t) {
      __strong typeof(weakSelf) strongSelf = weakSelf;
      if (!strongSelf) {
        return;
      }
      [strongSelf updateProgress:t];
    }];
  [[NSRunLoop currentRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
  progressUpdateTimer = timer;
}

- (void) prepareFirst {
  NSInteger saved = [[NSUserDefaults standardUserDefaults]
                     integerForKey:@"pandam.volume"];
  if (saved == 0) {
    saved = 100;
  }
  [self setIntegerVolume:saved];
}

- (Pandora*) pandora {
  return [HMSAppDelegate pandora];
}

- (id<PlaybackStationModeService>)stationModeService {
  if (_stationModeService != nil) {
    return _stationModeService;
  }
  return (id<PlaybackStationModeService>)[self pandora];
}

- (void) reset {
  [self playStation:nil];

  NSString *path = [HMSAppDelegate stateDirectory:@"station.savestate"];
  [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
}

- (void)dealloc {
  [progressUpdateTimer invalidate];
  progressUpdateTimer = nil;
}

- (BOOL) saveState {
  NSString *path = [HMSAppDelegate stateDirectory:@"station.savestate"];
  if (path == nil) {
    return NO;
  }

  // Fix: Use modern archiving method
  NSError *archiveError = nil;
  NSData *archivedData = [NSKeyedArchiver archivedDataWithRootObject:[self playing]
                                              requiringSecureCoding:YES
                                                              error:&archiveError];

  if (archiveError || archivedData == nil) {
    NSLog(@"Error archiving playing station: %@", archiveError);
    return NO;
  }

  // Write the archived data to file
  NSError *writeError = nil;
  NSURL *fileURL = [NSURL fileURLWithPath:path];
  BOOL success = [archivedData writeToURL:fileURL
                                  options:NSDataWritingAtomic
                                    error:&writeError];

  if (!success) {
    NSLog(@"Error writing playing station to file: %@", writeError);
    return NO;
  }

  return YES;
}

/* Called once a second; decides when the song has played long enough to scrobble */
- (void)updateProgress: (NSTimer *)updatedTimer {
  double prog, dur;

  if (![playing progress:&prog] || ![playing duration:&dur]) {
    return;
  }

  /* See http://www.last.fm/api/scrobbling#when-is-a-scrobble-a-scrobble for
     figuring out when a track should be scrobbled */
  if (!scrobbleSent && dur > 30 && (prog * 2 > dur || prog > 4 * 60)) {
    scrobbleSent = YES;
    [SCROBBLER scrobble:[playing playingSong] state:FinalStatus];
  }
}

// nil = no image available
- (void)setArtImage:(NSImage *)artImage {
  Song *song = [playing playingSong];
  self->_artImage = artImage;
  self->_artImageSong = song;
  if (artImage != nil) {
    artImage.accessibilityDescription = [[playing playingSong] title];
  }

  NSMutableDictionary *userInfo = [NSMutableDictionary dictionaryWithObject:artImage ?: [NSNull null]
                                                                      forKey:@"artwork"];
  if (song != nil) {
    userInfo[@"song"] = song;
  }
  [[NSNotificationCenter defaultCenter] postNotificationName:PlaybackArtworkDidChangeNotification
                                                      object:self
                                                    userInfo:userInfo];
}

/*
 * Called whenever a song starts playing: loads its artwork and records it in
 * the history
 */
- (void)songPlayed: (NSNotification *)aNotification {
  Song *song = [playing playingSong];
  assert(song != nil);

  song.playDate = [NSDate date];

  /* Prevent a flicker by not loading the same image twice */
  if (lastImgSrc == nil || ![lastImgSrc isEqualToString:[song art]]) {
    if ([song art] == nil || [[song art] isEqual: @""]) {
      [self setArtImage:nil];
    } else {
      lastImgSrc = [song art];
      lastImg = nil;
      [[ImageLoader loader] loadImageURL:lastImgSrc
                                callback:^(NSData *data) {
        // A cancelled request can still finish while the next track is starting.
        // Never let that late callback replace the current track's artwork.
        if ([self->playing playingSong] != song) {
          return;
        }
        NSImage *image = nil;
        self->lastImg = data;
        if (data != nil) {
          image = [[NSImage alloc] initWithData:data];
        }

        // The Dock icon can show the album art.
        if (!PREF_KEY_BOOL(STATUS_BAR_ICON)) {
          [HMSAppDelegate updateDockIcon:nil];
        }
        [self setArtImage:image];
      }];
    }
  } else {
    NSLogd(@"Skipping loading image");
    // The same album image can legitimately be shared by consecutive tracks.
    // Re-associate it so Now Playing can safely publish it for the new song.
    [self setArtImage:self.artImage];
  }

  scrobbleSent = NO;

  if (remoteCommandCenter != nil) {
    remoteCommandCenter.likeCommand.active = ([[song nrating] intValue] == 1);
  }

  [[HMSAppDelegate history] addSong:song];
}

/* Plays a new station, or nil to play no station (e.g., if station deleted) */
- (void) playStation: (Station*) station {
  NSLog(@"🎵 playStation called for: %@ (from: %@)", [station name], [NSThread callStackSymbols]);

  if ([playing stationId] == [station stationId]) {
    return;
  }

  if (playing) {
    [playing stop];
    [[ImageLoader loader] cancel:[[playing playingSong] art]];
  }

  playing = station;
  [self refreshStationModesForStation:station];

  if (station == nil) {
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:LAST_STATION_KEY];
    lastImgSrc = nil;
    return;
  }

  [[NSUserDefaults standardUserDefaults] setObject:[station stationId]
                                            forKey:LAST_STATION_KEY];

  [HMSAppDelegate showLoader];

  if (playOnStart) {
    [station play];
  } else {
    playOnStart = YES;
  }
  [playing setVolume:volumeLevel/100.0];
}

- (BOOL) play {
  if ([playing isPlaying]) {
    return NO;
  } else {
    [playing play];
    //[GROWLER growl:[playing playingSong] withImage:lastImg isNew:NO];
    return YES;
  }
}

- (BOOL) pause {
  if ([playing isPlaying]) {
    [playing pause];
    return YES;
  } else {
    return NO;
  }
}

- (void) stop {
  [playing stop];
}

- (void) rate:(Song *)song as:(BOOL)liked {
  if (!song || [[song station] shared]) return;
  int rating = liked ? 1 : -1;

  // Should we delete the rating?
  if ([[song nrating] intValue] == rating) {
    rating = 0;
  }

  BOOL songIsPlaying = [playing playingSong] == song;

  if (rating == -1) {
    [[self pandora] rateSong:song as:NO];
    if (songIsPlaying) {
      [self next:nil];
    }
  }
  else if (rating == 0) {
    [[self pandora] deleteRating:song];
  }
  else if (rating == 1) {
    [[self pandora] rateSong:song as:YES];
  }
}

/* Toggle between playing and pausing */
- (IBAction)playpause: (id) sender {
  if ([playing isPlaying]) {
    [self pause];
  } else {
    [self play];
  }
}

/* Stop this song and go to the next */
- (IBAction)next: (id) sender {
  if ([playing playingSong] != nil) {
    [[ImageLoader loader] cancel:[[playing playingSong] art]];
  }

  [playing next];
}

/* Like button was hit */
- (IBAction)like: (id) sender {
  Song *song = [playing playingSong];
  if (!song) return;
  [self rate:song as:YES];
}

/* Dislike button was hit */
- (IBAction)dislike: (id) sender {
  Song *song = [playing playingSong];
  if (!song) return;

  /* Remaining songs in the queue are probably related to this one. If we
     dislike this one, remove all related songs to grab another set */
  [playing clearSongList];
  [self rate:song as:NO];
}

/* We are tired of the currently playing song, play another */
- (IBAction)tired: (id) sender {
  if (playing == nil || [playing playingSong] == nil) {
    return;
  }

  [[self pandora] tiredOfSong:[playing playingSong]];
  [self next:sender];
}

#pragma mark - Station Modes

/* Asks for the modes of the station that is about to play; the new interface
   listens for the reply on its own. */
- (void)refreshStationModesForStation:(Station *)station {
  if (station == nil) {
    return;
  }
  [[self stationModeService] fetchStationModesForStation:station];
}

- (IBAction)selectStationMode:(id)sender {
  NSString *modeIdentifier = [sender isKindOfClass:[NSMenuItem class]]
                               ? [(NSMenuItem *)sender representedObject]
                               : nil;
  Station *station = playing;
  id<PlaybackStationModeService> service = [self stationModeService];
  if (![modeIdentifier isKindOfClass:[NSString class]] ||
      modeIdentifier.length == 0 ||
      station.stationId.length == 0 ||
      ![service isAuthenticated]) {
    return;
  }

  if (![service setMode:modeIdentifier forStation:station]) {
    return;
  }

  [station clearSongList];
  [self next:sender];
}

- (void) setIntegerVolume: (NSInteger) vol {
  if (vol < 0) { vol = 0; }
  if (vol > 100) { vol = 100; }
  volumeLevel = vol;
  [playing setVolume:vol/100.0];
  [[NSUserDefaults standardUserDefaults] setInteger:vol
                                             forKey:@"pandam.volume"];
}

- (NSInteger) integerVolume {
  return volumeLevel;
}

- (void) pauseOnScreensaverStart:(NSNotification *)aNotification {
  if (!PREF_KEY_BOOL(PAUSE_ON_SCREENSAVER_START)) {
    return;
  }

  if ([self pause]){
    self.pausedByScreensaver = YES;
  }
}

- (void) playOnScreensaverStop:(NSNotification *)aNotification {
  if (!PREF_KEY_BOOL(PLAY_ON_SCREENSAVER_STOP)) {
    return;
  }

  if (self.pausedByScreensaver) {
    [self play];
  }
  self.pausedByScreensaver = NO;
}

- (void) pauseOnScreenLock:(NSNotification *)aNotification {
  if (!PREF_KEY_BOOL(PAUSE_ON_SCREEN_LOCK)) {
    return;
  }

  BOOL didPause = [self pause];
  if (!didPause && playing != nil) {
    [playing pause];
    didPause = YES;
  }
  if (didPause) {
    self.pausedByScreenLock = YES;
  }
}

- (void) playOnScreenUnlock:(NSNotification *)aNotification {
  if (!PREF_KEY_BOOL(PLAY_ON_SCREEN_UNLOCK)) {
    return;
  }

  if (self.pausedByScreenLock) {
    [self play];
  }
  self.pausedByScreenLock = NO;
}

- (IBAction)increaseVolume:(id)sender {
  [self setIntegerVolume:[self integerVolume] + 5];
}

- (IBAction)decreaseVolume:(id)sender {
  [self setIntegerVolume:[self integerVolume] - 5];
}

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item {
  if (![[self stationModeService] isAuthenticated]) {
    return NO;
  }

  SEL action = [item action];

  NSObject *validatedObject = (NSObject *)item;

  if (action == @selector(selectStationMode:)) {
    NSString *modeIdentifier = [validatedObject isKindOfClass:[NSMenuItem class]]
                                 ? [(NSMenuItem *)validatedObject representedObject]
                                 : nil;
    return playing.stationId.length > 0 &&
           [modeIdentifier isKindOfClass:[NSString class]] &&
           modeIdentifier.length > 0;
  }

  if (action == @selector(playpause:)) {
    BOOL hasPlayableStation = (playing != nil);
    NSString *title = [playing isPaused] ? @"Play" : @"Pause";

    if ([validatedObject isKindOfClass:[NSMenuItem class]]) {
      NSMenuItem *menuItem = (NSMenuItem *)validatedObject;
      [menuItem setTitle:title];
    }

    return hasPlayableStation;
  }

  if (action == @selector(next:) || action == @selector(tired:)) {
    return playing != nil;
  }

  if (action == @selector(like:) || action == @selector(dislike:)) {
    Song *song = [playing playingSong];
    BOOL canRate = song && ![playing shared];

    if ([validatedObject isKindOfClass:[NSMenuItem class]]) {
      NSMenuItem *menuItem = (NSMenuItem *)validatedObject;
      if (canRate) {
        NSInteger rating = [[song nrating] integerValue];
        if (action == @selector(like:)) {
          menuItem.state = (rating == 1) ? NSControlStateValueOn : NSControlStateValueOff;
        } else {
          menuItem.state = (rating == -1) ? NSControlStateValueOn : NSControlStateValueOff;
        }
      } else {
        menuItem.state = NSControlStateValueOff;
      }
    }

    return canRate;
  }

  return YES;
}

@end
