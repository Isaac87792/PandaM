//
//  Keychain_iOS.m
//
//  iOS version of Integration/Keychain.m: the same two calls over the
//  SecItem API (the Mac file uses the macOS-only login keychain calls).
//

#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import "Integration/Keychain.h"

static NSMutableDictionary *KeychainQuery(NSString *username) {
  return [@{
    (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
    (__bridge id)kSecAttrService: @KEYCHAIN_SERVICE_NAME,
    (__bridge id)kSecAttrAccount: username ?: @"",
  } mutableCopy];
}

BOOL KeychainSetItem(NSString *username, NSString *password) {
  if (username.length == 0) return NO;
  NSMutableDictionary *query = KeychainQuery(username);
  if (password.length == 0) {
    OSStatus status = SecItemDelete((__bridge CFDictionaryRef)query);
    return status == errSecSuccess || status == errSecItemNotFound;
  }
  NSData *data = [password dataUsingEncoding:NSUTF8StringEncoding];
  NSDictionary *update = @{ (__bridge id)kSecValueData: data };
  OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query,
                                  (__bridge CFDictionaryRef)update);
  if (status == errSecItemNotFound) {
    query[(__bridge id)kSecValueData] = data;
    query[(__bridge id)kSecAttrAccessible] =
        (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
  }
  return status == errSecSuccess;
}

NSString *KeychainGetPassword(NSString *username) {
  if (username.length == 0) return nil;
  NSMutableDictionary *query = KeychainQuery(username);
  query[(__bridge id)kSecReturnData] = @YES;
  query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
  CFTypeRef result = NULL;
  if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) != errSecSuccess) {
    return nil;
  }
  NSData *data = (__bridge_transfer NSData *)result;
  return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}
