#import <Cocoa/Cocoa.h>

#import "Pandora/Station.h"
#import "Integration/Scrobbler.h"

@class Song;
@class MPRemoteCommandCenter;

@protocol PlaybackStationModeService <NSObject>
- (BOOL)isAuthenticated;
- (BOOL)fetchStationModesForStation:(Station *)station;
- (BOOL)setMode:(NSString *)modeIdentifier forStation:(Station *)station;
@end

@interface PlaybackController : NSObject <NSUserInterfaceValidations> {
  NSTimer *progressUpdateTimer;
  BOOL scrobbleSent;
  NSString *lastImgSrc;
  NSData *lastImg;
  NSInteger volumeLevel;
  id<PlaybackStationModeService> _stationModeService;
}

@property (readonly) Station *playing;
@property (readonly) NSData *lastImg;
@property (nonatomic, retain) NSImage *artImage;
@property (nonatomic, readonly) Song *artImageSong;
@property BOOL pausedByScreensaver;
@property BOOL pausedByScreenLock;

@property (readonly) MPRemoteCommandCenter *remoteCommandCenter;
@property (nonatomic, strong) id<PlaybackStationModeService> stationModeService;

+ (void) setPlayOnStart: (BOOL)play;
+ (BOOL) playOnStart;

- (void) reset;
- (void) playStation: (Station*) station;
- (BOOL) saveState;
- (void) prepareFirst;

- (BOOL) play;
- (BOOL) pause;
- (void) stop;
- (void) setIntegerVolume: (NSInteger) volume;
- (NSInteger) integerVolume;
- (void) pauseOnScreensaverStart: (NSNotification *) aNotification;
- (void) playOnScreensaverStop: (NSNotification *) aNotification;
- (void) pauseOnScreenLock: (NSNotification *) aNotification;
- (void) playOnScreenUnlock: (NSNotification *) aNotification;

- (void) rate:(Song *)song as:(BOOL)liked;

- (IBAction)playpause: (id) sender;
- (IBAction)next: (id) sender;
- (IBAction)like: (id) sender;
- (IBAction)dislike: (id) sender;
- (IBAction)tired: (id) sender;
- (IBAction)selectStationMode:(id)sender;
- (IBAction)increaseVolume:(id)sender;
- (IBAction)decreaseVolume:(id)sender;

@end
