#define LAST_STATION_KEY @"pandam.last-station"

@class FileReader;
@class Station;

/// Loads the station list after sign-in, restores the station that was playing
/// last time, and starts a newly created station.
@interface StationsController : NSObject <NSUserInterfaceValidations> {
  FileReader *reader;
}

- (void) show;
- (void) reset;

- (IBAction)refreshList: (id)sender;

- (int) stationIndex: (Station*) station;

@end
