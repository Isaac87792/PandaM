#import <XCTest/XCTest.h>
#import <MediaPlayer/MediaPlayer.h>

#import "PandaMAppDelegate.h"
#import "PreferencesController.h"

@interface PandaMAppDelegate (NowPlayingTests)
+ (MPMediaItemArtwork *)mediaItemArtworkForImage:(NSImage *)image;
@end

@interface AppLifecycleTests : XCTestCase
@end

@implementation AppLifecycleTests

- (void)tearDown {
  [[NSUserDefaults standardUserDefaults] removeObjectForKey:STATUS_BAR_ICON];
  [[NSUserDefaults standardUserDefaults] removeObjectForKey:MENU_BAR_ICON];
  [super tearDown];
}

- (void)testClosingLastWindowKeepsPandaMRunningWithStatusItemVisible {
  [[NSUserDefaults standardUserDefaults] setBool:YES forKey:STATUS_BAR_ICON];
  PandaMAppDelegate *delegate = [[PandaMAppDelegate alloc] init];

  XCTAssertFalse([delegate applicationShouldTerminateAfterLastWindowClosed:NSApp]);
}

- (void)testClosingLastWindowKeepsPandaMRunningWithMenuBarIcon {
  [[NSUserDefaults standardUserDefaults] setBool:NO forKey:STATUS_BAR_ICON];
  [[NSUserDefaults standardUserDefaults] setBool:YES forKey:MENU_BAR_ICON];
  PandaMAppDelegate *delegate = [[PandaMAppDelegate alloc] init];

  XCTAssertFalse([delegate applicationShouldTerminateAfterLastWindowClosed:NSApp]);
}

- (void)testClosingLastWindowQuitsPandaMWithoutStatusItem {
  [[NSUserDefaults standardUserDefaults] setBool:NO forKey:STATUS_BAR_ICON];
  [[NSUserDefaults standardUserDefaults] setBool:NO forKey:MENU_BAR_ICON];
  PandaMAppDelegate *delegate = [[PandaMAppDelegate alloc] init];

  XCTAssertTrue([delegate applicationShouldTerminateAfterLastWindowClosed:NSApp]);
}

- (void)testNowPlayingArtworkProvidesTheRequestedImageSize {
  NSImage *sourceImage = [[NSImage alloc] initWithSize:NSMakeSize(600, 600)];
  MPMediaItemArtwork *artwork = [PandaMAppDelegate mediaItemArtworkForImage:sourceImage];

  XCTAssertNotNil(artwork);
  XCTAssertTrue(CGSizeEqualToSize(artwork.bounds.size, CGSizeMake(600, 600)));

  NSImage *requestedImage = [artwork imageWithSize:CGSizeMake(128, 128)];
  XCTAssertNotNil(requestedImage);
  XCTAssertTrue(NSEqualSizes(requestedImage.size, NSMakeSize(128, 128)));
}

@end
