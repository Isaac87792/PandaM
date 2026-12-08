#import <XCTest/XCTest.h>

@interface MenuNibIntegrityTests : XCTestCase

@end

@implementation MenuNibIntegrityTests

- (NSXMLDocument *)mainMenuDocumentWithError:(NSError **)error {
  NSString *testFilePath = [NSString stringWithUTF8String:__FILE__];
  NSURL *projectRootURL = [[NSURL fileURLWithPath:testFilePath] URLByDeletingLastPathComponent].URLByDeletingLastPathComponent;
  NSURL *mainMenuURL = [projectRootURL URLByAppendingPathComponent:@"Resources/Base.lproj/MainMenu.xib"];
  NSData *data = [NSData dataWithContentsOfURL:mainMenuURL options:0 error:error];
  if (data == nil) {
    return nil;
  }
  return [[NSXMLDocument alloc] initWithData:data options:0 error:error];
}

- (NSString *)destinationForFileOwnerOutlet:(NSString *)property document:(NSXMLDocument *)document {
  NSString *xpath = [NSString stringWithFormat:@"//customObject[@id='-2']/connections/outlet[@property='%@']/@destination", property];
  NSError *error = nil;
  NSArray<NSXMLNode *> *nodes = [document nodesForXPath:xpath error:&error];
  XCTAssertNil(error);
  XCTAssertEqual(nodes.count, 1, @"Expected exactly one %@ outlet on NSApplication File's Owner", property);
  return nodes.firstObject.stringValue;
}

- (void)testMainMenuNibConnectsApplicationMenuOutlets {
  NSError *error = nil;
  NSXMLDocument *document = [self mainMenuDocumentWithError:&error];
  XCTAssertNotNil(document);
  XCTAssertNil(error);

  XCTAssertEqualObjects([self destinationForFileOwnerOutlet:@"mainMenu" document:document], @"29");
  XCTAssertEqualObjects([self destinationForFileOwnerOutlet:@"servicesMenu" document:document], @"130");
  XCTAssertEqualObjects([self destinationForFileOwnerOutlet:@"windowsMenu" document:document], @"24");
}

- (void)testMainMenuNibKeepsTopLevelMenuItems {
  NSError *error = nil;
  NSXMLDocument *document = [self mainMenuDocumentWithError:&error];
  XCTAssertNotNil(document);
  XCTAssertNil(error);

  NSArray<NSXMLNode *> *topLevelItems = [document nodesForXPath:@"//menu[@id='29']/items/menuItem" error:&error];
  XCTAssertNil(error);

  NSArray<NSString *> *expectedTitles = @[@"PandaM", @"File", @"Edit", @"Pandora", @"Window", @"Help"];
  NSMutableArray<NSString *> *actualTitles = [[NSMutableArray alloc] initWithCapacity:topLevelItems.count];
  for (NSXMLNode *item in topLevelItems) {
    NSString *title = [[(NSXMLElement *)item attributeForName:@"title"] stringValue];
    if (title != nil) {
      [actualTitles addObject:title];
    }
  }

  for (NSString *title in expectedTitles) {
    XCTAssertTrue([actualTitles containsObject:title], @"MainMenu.xib is missing top-level menu item %@", title);
  }
}

- (void)testPandoraMenuKeepsPlaybackItems {
  NSError *error = nil;
  NSXMLDocument *document = [self mainMenuDocumentWithError:&error];
  XCTAssertNotNil(document);
  XCTAssertNil(error);

  // Station management moved to the expanded window; playback stays here.
  NSDictionary<NSString *, NSString *> *expectedActions = @{
    @"Like": @"like:",
    @"Dislike": @"dislike:",
    @"Skip to Next Song": @"next:",
    @"Tired of Song": @"tired:"
  };

  for (NSString *title in expectedActions) {
    NSString *xpath = [NSString stringWithFormat:@"//menu[@id='873']/items/menuItem[@title='%@']/connections/action[@selector='%@' and @target='835']",
                       title,
                       expectedActions[title]];
    NSArray<NSXMLNode *> *nodes = [document nodesForXPath:xpath error:&error];
    XCTAssertNil(error);
    XCTAssertEqual(nodes.count, 1, @"Pandora menu item %@ should be wired to PlaybackController", title);
  }
}

- (void)testSignOutItemCallsLogout {
  NSError *error = nil;
  NSXMLDocument *document = [self mainMenuDocumentWithError:&error];
  XCTAssertNotNil(document);
  NSArray<NSXMLNode *> *nodes = [document nodesForXPath:@"//action[@id='1517']" error:&error];
  XCTAssertEqual(nodes.count, 1);
  NSString *selector = [[(NSXMLElement *)nodes.firstObject attributeForName:@"selector"] stringValue];
  XCTAssertEqualObjects(selector, @"logout:");
  XCTAssertTrue([NSClassFromString(@"AuthController") instancesRespondToSelector:NSSelectorFromString(selector)],
                @"Sign Out must call a method AuthController has");
}

- (void)testMainMenuNibDoesNotForceAquaAppearance {
  NSError *error = nil;
  NSXMLDocument *document = [self mainMenuDocumentWithError:&error];
  XCTAssertNotNil(document);
  XCTAssertNil(error);

  NSArray<NSXMLNode *> *forcedAquaElements =
      [document nodesForXPath:@"//*[@appearanceType='aqua']" error:&error];
  XCTAssertNil(error);
  XCTAssertEqual(forcedAquaElements.count, 0,
                 @"MainMenu.xib should inherit the system appearance");
}

- (void)testOldMainWindowAndPreferencesAreGone {
  NSError *error = nil;
  NSXMLDocument *document = [self mainMenuDocumentWithError:&error];
  XCTAssertNotNil(document);
  XCTAssertNil(error);

  // The SwiftUI windows replaced these (phase 5 of the playback build plan).
  NSArray<NSXMLNode *> *oldWindows =
      [document nodesForXPath:@"//window[@id='371' or @id='1112' or @id='902'] | //drawer" error:&error];
  XCTAssertNil(error);
  XCTAssertEqual(oldWindows.count, 0, @"The old main window, Preferences window and drawers must stay removed");

  NSArray<NSXMLNode *> *dangling =
      [document nodesForXPath:@"//outlet[@destination='371'] | //action[@target='1112']" error:&error];
  XCTAssertNil(error);
  XCTAssertEqual(dangling.count, 0, @"No connection may point at a removed window");
}

@end
