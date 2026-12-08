//
//  LegacyMigration.m
//  PandaM
//

#import "LegacyMigration.h"
#import <Security/Security.h>
#import "Integration/Keychain.h"

// The app's earlier identities. These names stay here only so existing data
// can be carried over.
static NSString * const kLegacyDefaultsDomain = @"com.dtseto.ApolloGene";
static NSString * const kLegacyKeychainService = @"Hermes";
static NSString * const kLegacyLastFMItem = @"hermes-lastfm-sk";
static NSString * const kLegacySupportFolder = @"~/Library/Application Support/Hermes";

static NSString * const kMigratedKey = @"pandam.legacyMigrated";
static NSString * const kUsernameKey = @"pandora.username";
static NSString * const kLastFMItem = @"pandam-lastfm-sk";
static NSString * const kSupportFolder = @"~/Library/Application Support/PandaM";

static NSString *RenamedKey(NSString *key) {
  for (NSString *prefix in @[@"hermes.", @"hermes-"]) {
    if ([key hasPrefix:prefix]) {
      NSString *rest = [key substringFromIndex:prefix.length];
      return [[@"pandam" stringByAppendingString:[prefix substringFromIndex:6]]
              stringByAppendingString:rest];
    }
  }
  return key;
}

static NSString *LegacyPassword(NSString *account) {
  NSDictionary *query = @{
    (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
    (__bridge id)kSecAttrService: kLegacyKeychainService,
    (__bridge id)kSecAttrAccount: account,
    (__bridge id)kSecReturnData: @YES,
    (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
  };
  CFTypeRef result = NULL;
  if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) != errSecSuccess) {
    return nil;
  }
  NSData *data = CFBridgingRelease(result);
  return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

static void CopyKeychainItem(NSString *oldAccount, NSString *newAccount) {
  if (oldAccount.length == 0 || KeychainGetPassword(newAccount) != nil) return;
  NSString *secret = LegacyPassword(oldAccount);
  if (secret.length > 0) {
    KeychainSetItem(newAccount, secret);
  }
}

void PMMigrateLegacyDataIfNeeded(void) {
  // Unit tests run inside the app; they must not touch real settings or the
  // keychain.
  if (NSProcessInfo.processInfo.environment[@"XCTestConfigurationFilePath"] != nil) return;

  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  if ([defaults boolForKey:kMigratedKey]) return;

  // Settings: copy every old key the new domain doesn't have yet.
  NSDictionary *old = [defaults persistentDomainForName:kLegacyDefaultsDomain];
  NSDictionary *current = [defaults persistentDomainForName:NSBundle.mainBundle.bundleIdentifier] ?: @{};
  // Last.fm scrobbling is off by default; it is not carried over.
  NSSet *notCopied = [NSSet setWithObjects:@"pleaseScrobble", @"pleaseScrobbleLikes",
                      @"onlyScrobbleLiked", @"hermes.please-scrobble",
                      @"hermes.please-scrobble-likes", @"hermes.only-scrobble-likes", nil];
  for (NSString *key in old) {
    if ([notCopied containsObject:key]) continue;
    NSString *newKey = RenamedKey(key);
    if (current[newKey] == nil) {
      [defaults setObject:old[key] forKey:newKey];
    }
  }

  // Sign-ins: the Pandora password (stored under the username) and the
  // Last.fm session key. Reading the old item may make macOS ask once.
  CopyKeychainItem([defaults stringForKey:kUsernameKey], [defaults stringForKey:kUsernameKey]);
  CopyKeychainItem(kLegacyLastFMItem, kLastFMItem);

  // Saved stations and history.
  NSFileManager *fm = NSFileManager.defaultManager;
  NSString *from = [kLegacySupportFolder stringByExpandingTildeInPath];
  NSString *to = [kSupportFolder stringByExpandingTildeInPath];
  if ([fm fileExistsAtPath:from] && ![fm fileExistsAtPath:to]) {
    NSError *error = nil;
    if (![fm copyItemAtPath:from toPath:to error:&error]) {
      NSLog(@"PandaM: could not copy saved state: %@", error.localizedDescription);
    }
  }

  [defaults setBool:YES forKey:kMigratedKey];
}
