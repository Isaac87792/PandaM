//
//  HistoryController.m
//  PandaM
//
//  Created by Alex Crichton on 10/9/11.
//

#import "HistoryController.h"
#import "FileReader.h"
#import "Notifications.h"
#import "Song.h"

#define HISTORY_LIMIT 20

@interface HistoryController ()
- (void)loadSavedSongsFromPath:(NSString *)historySaveStatePath;
- (nullable NSArray<Song *> *)decodeSavedSongsFromData:(NSData *)data path:(NSString *)path;
- (nullable NSArray<Song *> *)migrateLegacySongsFromData:(NSData *)data error:(NSError * __autoreleasing *)errorOut;
- (void)rewriteSongsArray:(NSArray<Song *> *)songsArray toPath:(NSString *)path;
@end

@implementation HistoryController

@synthesize songs;

- (void) loadSavedSongs {
  NSLogd(@"loading saved songs");
  [self loadSavedSongsFromPath:[HMSAppDelegate stateDirectory:@"history.savestate"]];
}

/* Reads the saved songs and adds them after the ones played this time */
- (void) loadSavedSongsFromPath:(NSString *)historySaveStatePath {
  if (historySaveStatePath == nil) return;

  reader = [FileReader readerForFile:historySaveStatePath completionHandler:^(NSData *data, NSError *err) {
    if (err) return;
    assert(data != nil);

    NSArray<Song *> *decodedSongs = [self decodeSavedSongsFromData:data path:historySaveStatePath];
    if (decodedSongs == nil) {
      self->reader = nil;
      return;
    }
    
    if (self->songs == nil) {
      self->songs = [NSMutableArray array];
    }
    for (Song *song in decodedSongs) {
      if ([self->songs indexOfObject:song] == NSNotFound &&
          [self->songs count] < HISTORY_LIMIT)
        [self->songs addObject:song];
    }

    self->reader = nil;
  }];
  [reader start];
}

- (void) insertObject:(Song *)s inSongsAtIndex:(NSUInteger)index {
  [songs insertObject:s atIndex:index];
}

- (void) removeObjectFromSongsAtIndex:(NSUInteger)index {
  [songs removeObjectAtIndex:index];
}

- (void) addSong:(Song *)song {
  if (songs == nil) {
    [self loadSavedSongs];
    songs = [NSMutableArray array];
  }
  [self insertObject:song inSongsAtIndex:0];

  [[NSDistributedNotificationCenter defaultCenter]
    postNotificationName:HistoryControllerDidPlaySongDistributedNotification
                  object:@"pandam"
                userInfo:[song toDictionary]
                deliverImmediately: YES];

  while ([songs count] > HISTORY_LIMIT) {
    [self removeObjectFromSongsAtIndex:HISTORY_LIMIT];
  }
}

- (BOOL) saveSongs {
  NSString *path = [HMSAppDelegate stateDirectory:@"history.savestate"];
  if (path == nil) {
    return NO;
  }

  // Fix: Use modern archiving method
  NSError *archiveError = nil;
  NSData *archivedData = [NSKeyedArchiver archivedDataWithRootObject:songs
                                              requiringSecureCoding:YES
                                                              error:&archiveError];
  
  if (archiveError || archivedData == nil) {
    NSLog(@"Error archiving songs: %@", archiveError);
    return NO;
  }
  
  // Write the archived data to file
  NSError *writeError = nil;
  NSURL *fileURL = [NSURL fileURLWithPath:path];
  BOOL success = [archivedData writeToURL:fileURL
                                  options:NSDataWritingAtomic
                                    error:&writeError];
  
  if (!success) {
    NSLog(@"Error writing archived songs to file: %@", writeError);
    return NO;
  }
  
  return YES;
}

- (nullable NSArray<Song *> *)decodeSavedSongsFromData:(NSData *)data path:(NSString *)path {
  NSError *unarchiveError = nil;
  NSArray<Song *> *songsArray = [NSKeyedUnarchiver unarchivedArrayOfObjectsOfClass:[Song class]
                                                                          fromData:data
                                                                             error:&unarchiveError];
  if (songsArray != nil) {
    return songsArray;
  }

  if (unarchiveError) {
    NSLog(@"Error unarchiving saved songs with secure coder: %@", unarchiveError);
  }

  NSError *migrationError = nil;
  NSArray<Song *> *legacySongs = [self migrateLegacySongsFromData:data error:&migrationError];
  if (legacySongs != nil) {
    NSLog(@"Migrated legacy saved songs archive containing %lu entries", (unsigned long)legacySongs.count);
    [self rewriteSongsArray:legacySongs toPath:path];
    return legacySongs;
  }

    if (migrationError) {
    NSLog(@"Failed to migrate saved songs archive: %@", migrationError);
  } else {
    NSLog(@"Failed to unarchive saved songs - data may be corrupted");
  }

  NSFileManager *fileManager = [NSFileManager defaultManager];
  if ([fileManager fileExistsAtPath:path]) {
    NSError *removeError = nil;
    if (![fileManager removeItemAtPath:path error:&removeError]) {
      NSLog(@"Unable to delete corrupted history archive at %@: %@", path, removeError);
    } else {
      NSLog(@"Deleted corrupted history archive at %@; will rebuild.", path);
    }
  }

  [self rewriteSongsArray:@[] toPath:path];
  return @[];
}

- (nullable NSArray<Song *> *)migrateLegacySongsFromData:(NSData *)data error:(NSError * __autoreleasing *)errorOut {
  NSError *legacyError = nil;
  NSKeyedUnarchiver *legacyUnarchiver = [[NSKeyedUnarchiver alloc] initForReadingFromData:data
                                                                                    error:&legacyError];
  if (legacyUnarchiver == nil) {
    if (errorOut) {
      *errorOut = legacyError;
    }
    return nil;
  }

  legacyUnarchiver.requiresSecureCoding = NO;
  id rootObject = [legacyUnarchiver decodeObjectForKey:NSKeyedArchiveRootObjectKey];
  if (rootObject == nil) {
    rootObject = [legacyUnarchiver decodeObjectForKey:@"root"];
  }
  if (rootObject == nil) {
    rootObject = [legacyUnarchiver decodeObjectForKey:@"songs"];
  }
  [legacyUnarchiver finishDecoding];

  if ([rootObject isKindOfClass:[NSDictionary class]]) {
    NSDictionary *dictionary = (NSDictionary *)rootObject;
    id candidate = dictionary[@"root"] ?: dictionary[@"songs"];
    if ([candidate isKindOfClass:[NSArray class]]) {
      rootObject = candidate;
    }
  }

  if ([rootObject isKindOfClass:[NSArray class]]) {
    return rootObject;
  }

  if (errorOut) {
    *errorOut = [NSError errorWithDomain:@"HistoryControllerLegacy"
                                    code:-1
                                userInfo:@{NSLocalizedDescriptionKey: @"Legacy archive missing song array."}];
  }
  return nil;
}

- (void)rewriteSongsArray:(NSArray<Song *> *)songsArray toPath:(NSString *)path {
  if (path.length == 0 || songsArray == nil) {
    return;
  }

  NSError *archiveError = nil;
  NSData *archivedData = [NSKeyedArchiver archivedDataWithRootObject:songsArray
                                             requiringSecureCoding:YES
                                                             error:&archiveError];
  if (archivedData == nil) {
    NSLog(@"Failed to rewrite migrated songs archive: %@", archiveError);
    return;
  }

  NSError *writeError = nil;
  BOOL success = [archivedData writeToURL:[NSURL fileURLWithPath:path]
                                   options:NSDataWritingAtomic
                                     error:&writeError];
  if (!success) {
    NSLog(@"Failed to persist migrated songs archive: %@", writeError);
  }
}

@end
