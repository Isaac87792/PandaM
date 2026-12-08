#import <XCTest/XCTest.h>

#import "PreferencesController.h"
#import "StationsController.h"
#import "Pandora/Station.h"

@interface StationsController ()
- (void)stationsLoaded:(NSNotification *)not;
@end

@interface StubPandoraForStations : NSObject
@property (nonatomic, strong) NSArray *stations;
@property (nonatomic, assign) NSInteger lastSortMode;
@property (nonatomic, assign) NSInteger sortCallCount;
@end

@implementation StubPandoraForStations

- (instancetype)init {
  if ((self = [super init])) {
    _stations = @[];
  }
  return self;
}

- (NSArray *)stations {
  return _stations ?: @[];
}

- (void)sortStations:(NSInteger)mode {
  self.lastSortMode = mode;
  self.sortCallCount += 1;
}

@end

@interface TestableStationsController : StationsController
@property (nonatomic, strong) StubPandoraForStations *stubPandora;
@property (nonatomic, strong) Station *stubPlayingStation;
@property (nonatomic, assign) BOOL playSavedStationResult;
@property (nonatomic, assign) NSUInteger playSavedStationCount;
@property (nonatomic, assign) BOOL playSavedStationCalledOnMainThread;
@end

@implementation TestableStationsController

- (Pandora *)pandora {
  return (Pandora *)self.stubPandora;
}

- (Station *)playingStation {
  return self.stubPlayingStation;
}

- (BOOL)playSavedStation {
  self.playSavedStationCount += 1;
  self.playSavedStationCalledOnMainThread = [NSThread isMainThread];
  return self.playSavedStationResult;
}

@end

@interface StationsControllerTests : XCTestCase
@end

@implementation StationsControllerTests

- (void)setUp {
  [super setUp];
  [[NSUserDefaults standardUserDefaults] removeObjectForKey:SORT_STATIONS];
}

- (void)tearDown {
  [[NSUserDefaults standardUserDefaults] removeObjectForKey:SORT_STATIONS];
  [super tearDown];
}

- (TestableStationsController *)makeController {
  TestableStationsController *controller = [[TestableStationsController alloc] init];
  controller.stubPandora = [[StubPandoraForStations alloc] init];
  controller.playSavedStationResult = NO;
  return controller;
}

- (void)testStationsLoadedRestoresTheSavedStationWhenNothingIsPlaying {
  TestableStationsController *controller = [self makeController];
  controller.stubPlayingStation = nil;

  [controller stationsLoaded:nil];

  XCTAssertEqual(controller.playSavedStationCount, 1U);
}

- (void)testStationsLoadedLeavesActivePlaybackAlone {
  TestableStationsController *controller = [self makeController];
  controller.stubPlayingStation = [[Station alloc] init];

  [controller stationsLoaded:nil];

  XCTAssertEqual(controller.playSavedStationCount, 0U);
}

- (void)testStationsLoadedSortsByTheSavedSortOrder {
  TestableStationsController *controller = [self makeController];
  [[NSUserDefaults standardUserDefaults] setInteger:SORT_NAME_DSC
                                             forKey:SORT_STATIONS];

  [controller stationsLoaded:nil];

  XCTAssertEqual(controller.stubPandora.sortCallCount, 1);
  XCTAssertEqual(controller.stubPandora.lastSortMode, SORT_NAME_DSC);
}

- (void)testStationsLoadedDispatchesToMainThreadWhenCalledInBackground {
  TestableStationsController *controller = [self makeController];
  controller.stubPlayingStation = nil;

  XCTestExpectation *expectation = [self expectationWithDescription:@"stationsLoaded on main"];

  dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
    [controller stationsLoaded:nil];
    dispatch_async(dispatch_get_main_queue(), ^{
      [expectation fulfill];
    });
  });

  [self waitForExpectationsWithTimeout:1 handler:nil];

  XCTAssertEqual(controller.playSavedStationCount, 1U);
  XCTAssertTrue(controller.playSavedStationCalledOnMainThread, @"UI work must occur on the main thread.");
}

@end
