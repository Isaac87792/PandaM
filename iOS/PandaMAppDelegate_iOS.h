//
//  PandaMAppDelegate_iOS.h
//
//  The iOS app delegate. It offers the same calls the shared core makes on
//  the Mac delegate (HMSAppDelegate), and owns the controllers that the Mac
//  app gets from MainMenu.xib.
//

#import <UIKit/UIKit.h>
#import "Pandora.h"

#define USERNAME_KEY @"pandora.username"

@class StationsController;
@class AuthController;
@class PlaybackController;
@class HistoryController;
@class PandoraRequest;
@class NetworkConnection;
@class PreferencesController;

NS_ASSUME_NONNULL_BEGIN

@interface PandaMAppDelegate : UIResponder <UIApplicationDelegate>

/// The one delegate; set when UIKit creates it.
@property (class, readonly, nullable) PandaMAppDelegate *shared;

@property (readonly, nullable) Pandora *pandora;
@property (readonly, nullable) StationsController *stations;
@property (readonly, nullable) HistoryController *history;
@property (readonly, nullable) AuthController *auth;
@property (readonly, nullable) PlaybackController *playback;
@property (readonly, nullable) NetworkConnection *networkManager;
@property (readonly, nullable) PreferencesController *preferences;
@property (readonly) BOOL debugMode;

- (void) saveUsername: (NSString*) username password: (NSString*) password;
- (void) showLoader;
- (nullable NSString*) stateDirectory: (NSString*) file;

- (nullable NSString*) getSavedUsername;
- (nullable NSString*) getSavedPassword;

- (void) tryRetry;
- (void) retry:(nullable id)sender;
/// No dock on iOS; kept because the shared playback controller calls it.
- (void) updateDockIcon:(nullable id)sender;
- (void) logMessage:(NSString *)message;

@end

/// HMSAppDelegate in the shared core (safe to call from any thread).
FOUNDATION_EXPORT PandaMAppDelegate * _Nullable PMSharedAppDelegate(void);

NS_ASSUME_NONNULL_END
