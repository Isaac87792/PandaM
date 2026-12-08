//
//  HistoryController.h
//  PandaM
//
//  Created by Alex Crichton on 10/9/11.
//

@class FileReader;
@class Song;

/// Keeps the most recently played songs (newest first) and saves them between runs.
@interface HistoryController : NSObject {
  FileReader *reader;
}

@property NSMutableArray *songs;

- (void) addSong: (Song*) song;
- (BOOL) saveSongs;

- (void) insertObject:(Song *)s inSongsAtIndex:(NSUInteger)index;
- (void) removeObjectFromSongsAtIndex:(NSUInteger)index;

@end
