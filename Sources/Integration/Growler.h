//
//  Growler.h
//  PandaM
//

//#import <Growl/GrowlApplicationBridge.h>

@class Song;

#define GROWLER [HMSAppDelegate growler]

@interface Growler : NSObject<GrowlApplicationBridgeDelegate,
                              NSUserNotificationCenterDelegate>

- (void) growl:(Song*)song withImage:(NSData*)image isNew:(BOOL) n;

@end
