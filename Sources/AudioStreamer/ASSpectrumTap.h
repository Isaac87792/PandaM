//
//  ASSpectrumTap.h
//  PandaM
//
//  Listens to the decoded audio an AudioQueue plays (a read-only processing
//  tap) and turns the latest moment of it into equalizer bands.
//
//  Used by the iOS app only (see +[AudioStreamer setSpectrumEnabled:]).
//

#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ASSpectrumTap : NSObject

/// Installs the tap on the queue; nil if the queue refuses it.
- (nullable instancetype)initWithQueue:(AudioQueueRef)queue;

/// Removes the tap. Call before the queue is disposed.
- (void)invalidate;

/**
 * The latest bands, each 0 to 1, from low (left) to high (right).
 *
 * @return NO until enough audio has played.
 */
- (BOOL)bands:(float *)bands count:(NSUInteger)count;

@end

NS_ASSUME_NONNULL_END
