#import "FileReader.h"
#import "Pandora/Station.h"
#import "PlaybackController.h"
#import "PreferencesController.h"
#import "StationsController.h"
#import "Notifications.h"

@interface StationsController ()
- (void)sortStations;
- (BOOL)playSavedStation;
@end

@implementation StationsController

- (id) init {
  [[NSNotificationCenter defaultCenter]
    addObserver:self
    selector:@selector(stationsLoaded:)
    name:PandoraDidLoadStationsNotification
    object:nil];

  [[NSNotificationCenter defaultCenter]
    addObserver:self
    selector:@selector(stationCreated:)
    name:PandoraDidCreateStationNotification
    object:nil];

  return self;
}

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item {
  return [[self pandora] isAuthenticated];
}

#pragma mark - Miscellaneous helpers

- (Pandora*) pandora {
  return [HMSAppDelegate pandora];
}

- (Station*) playingStation {
  return [[HMSAppDelegate playback] playing];
}

- (void) reset {
  [[NSUserDefaults standardUserDefaults] removeObjectForKey:LAST_STATION_KEY];
}

- (int) stationIndex:(Station *)station {
  unsigned i;
  Station *cur;
  NSArray *arr = [[self pandora] stations];
  for (i = 0; i < [arr count]; i++) {
    cur = arr[i];

    if ([[station stationId] isEqual: [cur stationId]]) {
      return i;
    }
  }
  return -1;
}

/* Play the last saved station from the last launch */
- (BOOL) playSavedStation {
  NSString *lastPlayed = [[NSUserDefaults standardUserDefaults]
                          stringForKey:LAST_STATION_KEY];

  if (lastPlayed == nil) {
    return NO;
  }
  __block Station *last = nil;

  for (Station *cur in [[self pandora] stations]) {
    if ([lastPlayed isEqual: [cur stationId]]) {
      last = cur;
      break;
    }
  }
  if (last == nil) return NO;

  /* Restore station saved state on application startup */
  static int tried_restore = 0;
  if (!tried_restore) {
    tried_restore = 1;
    NSString *saved_state =
      [HMSAppDelegate stateDirectory:@"station.savestate"];
    if (saved_state != nil) {
      reader = [FileReader readerForFile:saved_state
                       completionHandler:^(NSData *data, NSError *err) {
        if (err == nil) {
      // Fix: Use modern unarchiving method instead of deprecated one
        NSError *unarchiveError = nil;
        Station *s = [NSKeyedUnarchiver unarchivedObjectOfClass:[Station class]
                                                       fromData:data
                                                          error:&unarchiveError];
        if (unarchiveError == nil && s != nil && [last isEqual:s]) {
          last = s;
          [last setRadio:[self pandora]];
        }
      }
        [[HMSAppDelegate playback] playStation:last];
        return;
      }];
      [reader start];
      return YES;
    }
  }
  [[HMSAppDelegate playback] playStation:last];
  return YES;
}

#pragma mark - Other callbacks

- (void) stationCreated: (NSNotification*) not {
  Station *s = [not userInfo][@"station"];
  [[HMSAppDelegate playback] playStation:s];
}

- (void) sortStations {
  [[self pandora] sortStations:PREF_KEY_INT(SORT_STATIONS)];
}

/* Called whenever stations finish loading from pandora */
- (void) stationsLoaded: (NSNotification*) not {
  if (![NSThread isMainThread]) {
    __weak typeof(self) weakSelf = self;
    NSString *name = not.name;
    id object = not.object;
    NSDictionary *userInfo = not.userInfo;
    dispatch_async(dispatch_get_main_queue(), ^{
      NSNotification *relay = [NSNotification notificationWithName:name object:object userInfo:userInfo];
      [weakSelf stationsLoaded:relay];
    });
    return;
  }

  [self sortStations];

  if ([self playingStation] == nil) {
    [self playSavedStation];
  }
}

#pragma mark - Actions

/* Called after the user has authenticated */
- (void) show {
  [HMSAppDelegate showLoader];
  [self refreshList:nil];
}

/* Asks Pandora for the station list again (the Reload menu item) */
- (IBAction)refreshList: (id)sender {
  [[self pandora] fetchStations];
}

@end
