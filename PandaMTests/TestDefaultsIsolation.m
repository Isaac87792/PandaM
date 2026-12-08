#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import <unistd.h>

/*
 * The tests run inside the app itself, so [NSUserDefaults standardUserDefaults]
 * is the user's real PandaM settings. Without this file, a test that sets or
 * removes a setting (screen lock pausing, the menu bar icon, the sort order...)
 * changes the real preferences.
 *
 * When the test bundle loads, standardUserDefaults is pointed at a settings
 * file of its own in the temporary folder, so the app code and the tests never
 * touch the real ones. The file is named after the process, so the parallel
 * test hosts each get their own, and it starts empty before every test.
 */

static NSUserDefaults *gIsolatedDefaults = nil;
static NSString *gIsolatedSuite = nil;

@interface NSUserDefaults (PandaMTestIsolation)
+ (NSUserDefaults *)pandamIsolatedStandardUserDefaults;
@end

@implementation NSUserDefaults (PandaMTestIsolation)
+ (NSUserDefaults *)pandamIsolatedStandardUserDefaults {
  return gIsolatedDefaults;
}
@end

@interface PandaMTestDefaultsIsolation : NSObject <XCTestObservation>
@end

@implementation PandaMTestDefaultsIsolation

+ (void)load {
  NSUserDefaults *real = [NSUserDefaults standardUserDefaults];
  NSString *name = [NSString stringWithFormat:@"pandam-unit-tests-%d", (int)getpid()];
  NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];

  // An absolute path keeps the file in the temporary folder.
  gIsolatedSuite = path;
  gIsolatedDefaults = [[NSUserDefaults alloc] initWithSuiteName:gIsolatedSuite];
  if (gIsolatedDefaults == nil) {
    gIsolatedSuite = name;
    gIsolatedDefaults = [[NSUserDefaults alloc] initWithSuiteName:gIsolatedSuite];
  }
  NSAssert(gIsolatedDefaults != nil, @"Could not make the isolated test settings");
  [self removeLeftoverFiles];

  // The defaults the app registers (they are not saved anywhere) stay visible.
  NSDictionary *registered = [real volatileDomainForName:NSRegistrationDomain];
  if (registered != nil) {
    [gIsolatedDefaults registerDefaults:registered];
  }
  [self wipe];

  Method original = class_getClassMethod([NSUserDefaults class], @selector(standardUserDefaults));
  Method isolated = class_getClassMethod([NSUserDefaults class],
                                         @selector(pandamIsolatedStandardUserDefaults));
  method_exchangeImplementations(original, isolated);

  static PandaMTestDefaultsIsolation *observer;
  observer = [[PandaMTestDefaultsIsolation alloc] init];
  [[XCTestObservationCenter sharedTestObservationCenter] addTestObserver:observer];
  atexit_b(^{
    [self wipe];
    [[NSFileManager defaultManager] removeItemAtPath:[gIsolatedSuite stringByAppendingPathExtension:@"plist"]
                                               error:nil];
  });
}

/* A host that was stopped without cleaning up leaves its file behind; delete the
   files of processes that no longer exist. */
+ (void)removeLeftoverFiles {
  NSString *folder = NSTemporaryDirectory();
  NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:nil];
  for (NSString *file in names) {
    if (![file hasPrefix:@"pandam-unit-tests-"] || ![file hasSuffix:@".plist"]) {
      continue;
    }
    NSString *number = [[file stringByDeletingPathExtension] substringFromIndex:[@"pandam-unit-tests-" length]];
    pid_t pid = (pid_t)[number intValue];
    if (pid > 0 && kill(pid, 0) == 0) {
      continue;
    }
    [[NSFileManager defaultManager] removeItemAtPath:[folder stringByAppendingPathComponent:file] error:nil];
  }
}

/* Forgets every setting a test (or the app) saved. */
+ (void)wipe {
  [gIsolatedDefaults removePersistentDomainForName:gIsolatedSuite];
  [gIsolatedDefaults synchronize];
}

- (void)testCaseWillStart:(XCTestCase *)testCase {
  [[self class] wipe];
}

@end
