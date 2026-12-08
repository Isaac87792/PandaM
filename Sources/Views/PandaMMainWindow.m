//
//  PandaMMainWindow.m
//  PandaM
//
//  Created by Nicholas Riley on 9/10/16.
//
//

#import "PandaMMainWindow.h"

@implementation PandaMMainWindow

- (void)sendEvent:(NSEvent *)theEvent {
  if ([theEvent type] == NSEventTypeKeyDown) {

    // don't ever let space bar get through to the field editor so it can be used for play/pause
    if ([[theEvent characters] isEqualToString:@" "] && ([theEvent modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask) == 0) {
      [[NSApp mainMenu] performKeyEquivalent:theEvent];
      return;
    }
  }
  [super sendEvent:theEvent];
}

@end
