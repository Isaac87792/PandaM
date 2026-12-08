//
//  PandaMBackgroundView.m
//  PandaM
//
//  Created by Nicholas Riley on 9/9/16.
//
//

#import "PandaMBackgroundView.h"

@implementation PandaMBackgroundView

- (void)drawRect:(NSRect)dirtyRect {
  // work around ugly drawer background on 10.10
  // - doesn't seem to match any of the standard Apple system colors...
  if (NSAppKitVersionNumber <= NSAppKitVersionNumber10_10_Max) {
    [[NSColor colorWithGenericGamma22White:241/255. alpha:1] setFill];
    NSRectFill(dirtyRect);
  }
}

@end
