#import <XCTest/XCTest.h>

#import "AuthController.h"

@interface FakePandoraClient : NSObject <AuthPandoraClient>
@property (nonatomic, copy) NSString *lastUsername;
@property (nonatomic, copy) NSString *lastPassword;
@property (nonatomic, assign) NSInteger authenticateCount;
@property (nonatomic, assign) NSInteger logoutCount;
@end

@implementation FakePandoraClient
- (BOOL)authenticate:(NSString *)username password:(NSString *)password request:(PandoraRequest *)request {
  self.lastUsername = username;
  self.lastPassword = password;
  self.authenticateCount += 1;
  return YES;
}
- (void)logout {
  self.logoutCount += 1;
}
@end

@interface FakeCredentialStore : NSObject <AuthCredentialStore>
@property (nonatomic, copy) NSString *savedUsername;
@property (nonatomic, copy) NSString *savedPassword;
@end

@implementation FakeCredentialStore
- (void)saveUsername:(NSString *)username password:(NSString *)password {
  self.savedUsername = username;
  self.savedPassword = password;
}
@end

@interface TestAuthController : AuthController
@property (nonatomic, assign) BOOL didShowView;
@end

@implementation TestAuthController
- (void)show {
  self.didShowView = YES;
}
@end

@interface AuthControllerTests : XCTestCase
@end

@implementation AuthControllerTests

- (TestAuthController *)makeControllerWithClient:(FakePandoraClient **)clientOut store:(FakeCredentialStore **)storeOut {
  TestAuthController *controller = [[TestAuthController alloc] init];
  FakePandoraClient *client = [[FakePandoraClient alloc] init];
  FakeCredentialStore *store = [[FakeCredentialStore alloc] init];
  controller.pandoraClient = client;
  controller.credentialStore = store;
  controller.notificationCenter = [[NSNotificationCenter alloc] init];

  if (clientOut) {
    *clientOut = client;
  }
  if (storeOut) {
    *storeOut = store;
  }
  return controller;
}

- (void)testSigningInInvokesPandoraClient {
  FakePandoraClient *client = nil;
  TestAuthController *controller = [self makeControllerWithClient:&client store:NULL];

  [controller authenticateWithUsername:@"user@example.com" password:@"secret"];

  XCTAssertEqual(client.authenticateCount, 1);
  XCTAssertEqualObjects(client.lastUsername, @"user@example.com");
  XCTAssertEqualObjects(client.lastPassword, @"secret");
}

- (void)testAuthenticationFailedShowsSignIn {
  TestAuthController *controller = [self makeControllerWithClient:NULL store:NULL];

  [controller authenticationFailed:nil error:@"Invalid login"];

  XCTAssertTrue(controller.didShowView);
}

- (void)testAuthenticationSucceededSavesTheDetailsThatSignedIn {
  FakePandoraClient *client = nil;
  FakeCredentialStore *store = nil;
  TestAuthController *controller = [self makeControllerWithClient:&client store:&store];
  [controller authenticateWithUsername:@"user@example.com" password:@"pw"];

  [controller authenticationSucceeded:nil];

  XCTAssertEqualObjects(store.savedUsername, @"user@example.com");
  XCTAssertEqualObjects(store.savedPassword, @"pw");
}

- (void)testAuthenticationSucceededSavesNothingWhenSignedInFromTheKeychain {
  FakeCredentialStore *store = nil;
  TestAuthController *controller = [self makeControllerWithClient:NULL store:&store];

  [controller authenticationSucceeded:nil];

  XCTAssertNil(store.savedUsername);
  XCTAssertNil(store.savedPassword);
}

- (void)testLogoutInvokesClient {
  FakePandoraClient *client = nil;
  TestAuthController *controller = [self makeControllerWithClient:&client store:NULL];

  [controller logout:controller];

  XCTAssertEqual(client.logoutCount, 1);
}

@end
