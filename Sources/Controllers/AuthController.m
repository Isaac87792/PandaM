#import "AuthController.h"
#import "PandaM-Swift.h"
#import "PlaybackController.h"
#import "StationsController.h"
#import "Notifications.h"

@implementation AuthController {
  NSString *_pendingUsername;
  NSString *_pendingPassword;
}

- (id) init {
  self = [super init]; // Fix: Call super init
  if (self) {
    _notificationCenter = [NSNotificationCenter defaultCenter];

    [self.notificationCenter
      addObserver:self
      selector:@selector(authenticationSucceeded:)
      name:PandoraDidAuthenticateNotification
      object:nil];

  }
  return self;
}

// Fix: Add dealloc to remove observers
- (void)dealloc {
  [self.notificationCenter removeObserver:self];
}

- (void)authenticationFailed:(NSNotification*)notification error:(NSString*)err {
  [self show];
  [PMPlayerModel.shared noteSignInNeeded:err];
}

- (void) authenticationSucceeded: (NSNotification*) notification {
  PandaMAppDelegate *delegate = HMSAppDelegate;
  if (_pendingUsername.length > 0 && _pendingPassword.length > 0) {
    [[self credentialStore] saveUsername:_pendingUsername password:_pendingPassword];
  }
  _pendingUsername = nil;
  _pendingPassword = nil;

  [[delegate stations] show];
  [PlaybackController setPlayOnStart:YES];
}

- (void) authenticateWithUsername:(NSString *)user password:(NSString *)pass {
  _pendingUsername = [user copy];
  _pendingPassword = [pass copy];
  [[self pandoraClient] authenticate:user password:pass request:nil];
}

/* Show the sign-in window */
- (void) show {
  [PMPlayerModel.shared noteSignInNeeded:nil];
  [PMWindowManager.shared showSignIn];
}

/* Log out the current session */
- (IBAction) logout: (id) sender {
  [[self pandoraClient] logout];
}

// Fix: Replace deprecated validateMenuItem with validateUserInterfaceItem
- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item {
  PandaMAppDelegate *delegate = HMSAppDelegate;

  if (![[delegate pandora] isAuthenticated]) {
    return NO;
  }

  return YES;
}

- (NSNotificationCenter *)notificationCenter {
  if (_notificationCenter == nil) {
    _notificationCenter = [NSNotificationCenter defaultCenter];
  }
  return _notificationCenter;
}

- (id<AuthPandoraClient>)pandoraClient {
  if (_pandoraClient == nil) {
    _pandoraClient = (id<AuthPandoraClient>)[HMSAppDelegate pandora];
  }
  return _pandoraClient;
}

- (id<AuthCredentialStore>)credentialStore {
  if (_credentialStore == nil) {
    _credentialStore = (id<AuthCredentialStore>)HMSAppDelegate;
  }
  return _credentialStore;
}

@end
