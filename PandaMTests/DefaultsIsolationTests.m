#import <XCTest/XCTest.h>

/* Checks that TestDefaultsIsolation.m keeps the tests away from the real settings. */
@interface DefaultsIsolationTests : XCTestCase
@end

@implementation DefaultsIsolationTests

- (NSString *)appID {
  return [[NSBundle mainBundle] bundleIdentifier];
}

- (void)testSettingsSavedByATestAreNotWrittenToTheRealPreferences {
  NSString *key = @"pandam.unit-test.isolation-probe";
  [[NSUserDefaults standardUserDefaults] setObject:@"probe" forKey:key];

  XCTAssertEqualObjects([[NSUserDefaults standardUserDefaults] stringForKey:key], @"probe");
  CFPropertyListRef real = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                     (__bridge CFStringRef)[self appID]);
  XCTAssertTrue(real == NULL, @"The real PandaM preferences must not see test settings");
  if (real != NULL) {
    CFRelease(real);
    CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL, (__bridge CFStringRef)[self appID]);
  }
}

@end
