/**
 * @file PreferencesController.h
 * @brief Headers for the PreferencesController class and the keys of the
 *        saved settings
 */

/* The keys of the saved settings (written by the Settings window) */

#define PLEASE_SCROBBLE            @"pleaseScrobble"
#define PLEASE_SCROBBLE_LIKES      @"pleaseScrobbleLikes"
#define ONLY_SCROBBLE_LIKED        @"onlyScrobbleLiked"
#define PLEASE_GROWL               @"pleaseGrowl"
#define PLEASE_GROWL_NEW           @"pleaseGrowlNew"
#define PLEASE_GROWL_PLAY          @"pleaseGrowlPlay"
#define DESIRED_QUALITY            @"audioQuality"
#define ENABLED_PROXY              @"enabledProxy"
#define PROXY_HTTP_HOST            @"httpProxyHost"
#define PROXY_HTTP_PORT            @"httpProxyPort"
#define PROXY_SOCKS_HOST           @"socksProxyHost"
#define PROXY_SOCKS_PORT           @"socksProxyPort"
#define PROXY_AUDIO                @"proxyAudio"
#define SORT_STATIONS              @"sortStations"
#define GROWL_TYPE                 @"notificationType"
#define DOCK_ICON_ALBUM_ART        @"dockIconAlbumArt"
#define ALBUM_ART_PLAY_PAUSE       @"albumArtPlayPause"
#define STATUS_BAR_ICON            @"statusBarIcon"
#define STATUS_BAR_SHOW_SONG       @"statusBarShowSongTitle"
#define MENU_BAR_ICON              @"pandam.menuBarIcon"
#define ALWAYS_ON_TOP              @"alwaysOnTop"
#define PAUSE_ON_SCREENSAVER_START @"pauseOnScreensaverStart"
#define PLAY_ON_SCREENSAVER_STOP   @"playOnScreensaverStop"
#define PAUSE_ON_SCREEN_LOCK       @"pauseOnScreenLock"
#define PLAY_ON_SCREEN_UNLOCK      @"playOnScreenUnlock"

/* If observing a value, then the method which is implemented is:
   observeValueForKeyPath:(NSString*) ofObject:(id) change:(NSDictionary*)
                  context:(void*) */
#define PREFERENCES              [NSUserDefaults standardUserDefaults]
#define PREF_KEY_VALUE(x)        [PREFERENCES valueForKey:(x)]
#define PREF_KEY_BOOL(x)         [PREFERENCES boolForKey:(x)]
#define PREF_KEY_INT(x)          [PREFERENCES integerForKey:(x)]
#define PREF_KEY_SET_BOOL(x, y)  [PREFERENCES setBool:y forKey:x]
#define PREF_KEY_SET_INT(x, y)   [PREFERENCES setInteger:y forKey:x]

#define QUALITY_HIGH 0
#define QUALITY_MED  1
#define QUALITY_LOW  2

#define PROXY_SYSTEM 0
#define PROXY_HTTP   1
#define PROXY_SOCKS  2

#define SORT_DATE_ASC 0
#define SORT_DATE_DSC 1
#define SORT_NAME_ASC 2
#define SORT_NAME_DSC 3
#define SORT_RECENT   4   // most recently played first

/// Station token -> NSDate it last started playing (for SORT_RECENT).
#define STATION_LAST_PLAYED        @"pandam.stationLastPlayed"

#define GROWL_TYPE_GROWL 0
#define GROWL_TYPE_OSX   1

/// Checks the proxy settings (changed in Settings) and clears cached proxy
/// connections; tells the user when the proxy is unusable.
@interface PreferencesController : NSObject

- (IBAction) proxySettingsChanged:(id)sender;

@end
