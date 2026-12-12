//
//  Cocoa.h (iOS stand-in)
//
//  The shared Objective-C core imports <Cocoa/Cocoa.h>. The iOS target puts
//  this folder first on its header search path, so those imports get UIKit
//  plus the few AppKit names the core uses in code that also builds on iOS.
//  Mac-only code paths are fenced with #if !TARGET_OS_IPHONE instead.
//

#pragma once

#import <TargetConditionals.h>
#import <UIKit/UIKit.h>

#if TARGET_OS_IPHONE

@compatibility_alias NSImage UIImage;

// No cross-process notifications on iOS; the observers simply never fire.
@compatibility_alias NSDistributedNotificationCenter NSNotificationCenter;

@interface NSNotificationCenter (PMDistributedCompat)
/// Posts in-process only (see iOS/Compat/PMCompat.m).
- (void)postNotificationName:(NSNotificationName)name
                      object:(nullable NSString *)object
                    userInfo:(nullable NSDictionary *)userInfo
          deliverImmediately:(BOOL)deliverImmediately;
@end

// Menu validation does not exist on iOS; keep the protocol names so the
// controllers' interfaces still compile.
@protocol NSValidatedUserInterfaceItem <NSObject>
- (SEL)action;
- (NSInteger)tag;
@end

@protocol NSUserInterfaceValidations <NSObject>
@optional
- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item;
@end

#endif
