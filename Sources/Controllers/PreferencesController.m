#import "PreferencesController.h"
#import "PandaM-Swift.h"
#import "URLConnection.h"

@interface PreferencesController () {
  NSInteger lastEnabledProxy;
}
@end

@implementation PreferencesController

- (void)awakeFromNib {
  [super awakeFromNib];
  lastEnabledProxy = PREF_KEY_INT(ENABLED_PROXY);

  [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(proxyServerValidityChanged:) name:URLConnectionProxyValidityChangedNotification object:nil];
}

- (IBAction)proxySettingsChanged:(id)sender {
  BOOL proxyValid = NO;
  // Start empty so an unknown saved proxy type (old or damaged preference)
  // fails validation cleanly instead of validating an uninitialized port.
  NSString *proxyHost = nil;
  NSInteger proxyPort = 0;
  NSInteger enabledProxy = PREF_KEY_INT(ENABLED_PROXY);

  switch (enabledProxy) {
    case PROXY_SYSTEM:
      proxyValid = YES;
      break;
    case PROXY_HTTP:
      proxyHost = PREF_KEY_VALUE(PROXY_HTTP_HOST);
      proxyPort = PREF_KEY_INT(PROXY_HTTP_PORT);
      break;
    case PROXY_SOCKS:
      proxyHost = PREF_KEY_VALUE(PROXY_SOCKS_HOST);
      proxyPort = PREF_KEY_INT(PROXY_SOCKS_PORT);
      break;
    default:
      break;
  }
  if (!proxyValid) {
    [URLConnection validateProxyHostAsync:proxyHost port:proxyPort];
  }

  if (enabledProxy != lastEnabledProxy || sender != nil) {
    [URLConnection resetCachedProxySessions];
  }
  lastEnabledProxy = enabledProxy;
}

- (void)proxyServerValidityChanged:(NSNotification *)notification {
  BOOL proxyServerValid = [notification.userInfo[@"isValid"] boolValue];
  if (!proxyServerValid) {
    [PMWindowManager.shared showNetworkSettings];
  }
}

@end
