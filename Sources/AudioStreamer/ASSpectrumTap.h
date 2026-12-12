//
//  ASSpectrumTap.h
//  PandaM
//
//  Listens to the decoded audio an AudioQueue plays (a read-only processing
//  tap) and turns the latest moment of it into equalizer bands: one set for
//  the music and one for an estimate of the vocals.
//
//  The vocal estimate is the voice-range sound that sits in the centre of
//  the stereo mix (equal in left and right). It is a guess, not a true
//  separation: centred guitars or solo instruments can look like vocals.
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
 * The latest bands, each 0 to 1, on one frequency grid from low (left) to
 * high (right). `vocals` is zero outside the voice range.
 *
 * @return NO until enough audio has played.
 */
- (BOOL)music:(float *)music vocals:(float *)vocals count:(NSUInteger)count;

@end

NS_ASSUME_NONNULL_END
