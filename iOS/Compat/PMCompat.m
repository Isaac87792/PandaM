//
//  PMCompat.m
//
//  Bodies for the AppKit stand-ins declared in Compat/Cocoa/Cocoa.h.
//

#import <Cocoa/Cocoa.h>

@implementation NSNotificationCenter (PMDistributedCompat)

- (void)postNotificationName:(NSNotificationName)name
                      object:(NSString *)object
                    userInfo:(NSDictionary *)userInfo
          deliverImmediately:(BOOL)deliverImmediately {
  [self postNotificationName:name object:object userInfo:userInfo];
}

@end
