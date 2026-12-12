// PandaM app delegate
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
// The iOS app has its own delegate with the same calls (iOS/).
#import "PandaMAppDelegate_iOS.h"
#else
#import "Pandora.h"
// add cocoa
#import <Cocoa/Cocoa.h>


#define USERNAME_KEY @"pandora.username"

@class StationsController;
@class AuthController;
@class PlaybackController;
@class HistoryController;
@class StationController;
@class PandoraRequest;
//@class Growler;
@class NetworkConnection;
@class PreferencesController;

@interface PandaMAppDelegate : NSObject <NSApplicationDelegate> {
  /* The last Pandora request that failed, kept so Retry can send it again */
  PandoraRequest *lastRequest;
  NSTimer *autoRetry;
}

@property (readonly) Pandora *pandora;
@property (readonly) IBOutlet StationsController *stations;
@property (readonly) IBOutlet HistoryController *history;
@property (readonly) IBOutlet AuthController *auth;
@property (readonly) IBOutlet PlaybackController *playback;
@property (readonly) IBOutlet StationController *station;
//@property (readonly) IBOutlet Growler *growler;
@property (readonly) IBOutlet NetworkConnection *networkManager;
@property (readonly) IBOutlet PreferencesController *preferences;
@property (readonly) BOOL debugMode;

- (void) saveUsername: (NSString*) username password: (NSString*) password;
- (void) showLoader;
- (NSString*) stateDirectory: (NSString*) file;

- (NSString*) getSavedUsername;
- (NSString*) getSavedPassword;
- (NSImage*) buildPlayPauseAlbumArtImage:(NSSize)size;

- (void) tryRetry;

- (IBAction) retry:(id)sender;
- (IBAction) activate:(id)sender;
- (IBAction) updateStatusItemVisibility:(id)sender;
- (IBAction) updateAlwaysOnTop:(id)sender;
- (IBAction) updateDockIcon:(id)sender;
/**
 * Log message to PandaM-specific logging facility.
 *
 * @param message the NSString to log
 */
- (void)logMessage:(NSString *)message;

@end

#endif // TARGET_OS_IPHONE
