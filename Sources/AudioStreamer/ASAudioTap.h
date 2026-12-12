//
//  ASAudioTap.h
//  PandaM
//
//  Sits in an AudioQueue's audio path (a processing tap) and does two jobs:
//
//  - Sound style: a 10-band equalizer (32 Hz to 16 kHz) applied to what
//    plays, set for every tap at once with +setStyleGains:lateNight:. With
//    every gain at 0 and Late Night off, the audio passes through untouched.
//  - Analysis (optional): turns the latest moment of the shaped audio into
//    bands for the animated equalizer.
//

#import <AudioToolbox/AudioToolbox.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Number of sound-style bands.
#define AS_STYLE_BANDS 10

@interface ASAudioTap : NSObject

/// Sets the sound style for all playback: AS_STYLE_BANDS gains in dB (NULL
/// for flat), low to high. Late Night adds a gentle compressor. Takes effect
/// within a few milliseconds, mid-song.
+ (void)setStyleGains:(nullable const float *)gainsDB lateNight:(BOOL)lateNight;

/// Installs the tap on the queue; nil if the queue refuses it.
- (nullable instancetype)initWithQueue:(AudioQueueRef)queue analyze:(BOOL)analyze;

/// Removes the tap. Call before the queue is disposed.
- (void)invalidate;

/**
 * The latest bands, each 0 to 1, from low (left) to high (right).
 *
 * @return NO until enough audio has played, or when not analysing.
 */
- (BOOL)bands:(float *)bands count:(NSUInteger)count;

@end

NS_ASSUME_NONNULL_END
