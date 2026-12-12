//
//  ASSpectrumTap.m
//  PandaM
//

#import "ASSpectrumTap.h"

#import <Accelerate/Accelerate.h>
#import <os/lock.h>

/// Frames analysed at once: 2048 at 44.1 kHz is about 46 ms.
#define SPECTRUM_LOG2N 11
#define SPECTRUM_N (1 << SPECTRUM_LOG2N)
/// Frames kept from the tap (twice the window, so a full one is always ready).
#define SPECTRUM_RING (SPECTRUM_N * 2)
/// Bands are spread between these frequencies.
#define SPECTRUM_LOW_HZ 40.0
#define SPECTRUM_HIGH_HZ 16000.0
/// How many decibels below the loudest recent band count as silence.
#define SPECTRUM_RANGE_DB 36.0  // narrower = more contrast between beats

@implementation ASSpectrumTap {
  AudioQueueProcessingTapRef _tap;
  AudioStreamBasicDescription _format;

  // Written on the audio thread, read on the main thread.
  os_unfair_lock _lock;
  float _left[SPECTRUM_RING];
  float _right[SPECTRUM_RING];
  NSUInteger _written;  // frames written in total

  // Main thread only.
  FFTSetup _fft;
  float _window[SPECTRUM_N];
  float _reference;  // loudest recent band, in dB (automatic gain)
}

static void ASSpectrumTapCallback(void *clientData, AudioQueueProcessingTapRef tap,
                                  UInt32 inNumberFrames, AudioTimeStamp *ioTimeStamp,
                                  AudioQueueProcessingTapFlags *ioFlags,
                                  UInt32 *outNumberFrames, AudioBufferList *ioData) {
  // A siphon only looks: the audio plays on untouched.
  *outNumberFrames = inNumberFrames;
  ASSpectrumTap *me = (__bridge ASSpectrumTap *)clientData;
  [me takeFrames:inNumberFrames from:ioData];
}

- (instancetype)initWithQueue:(AudioQueueRef)queue {
  if ((self = [super init])) {
    _lock = OS_UNFAIR_LOCK_INIT;
    _reference = -20;
    UInt32 maxFrames = 0;
    OSStatus status = AudioQueueProcessingTapNew(
        queue, ASSpectrumTapCallback, (__bridge void *)self,
        kAudioQueueProcessingTap_PostEffects | kAudioQueueProcessingTap_Siphon,
        &maxFrames, &_format, &_tap);
    if (status != noErr || _tap == NULL) {
      NSLog(@"Spectrum tap unavailable (%d)", (int)status);
      return nil;
    }
    _fft = vDSP_create_fftsetup(SPECTRUM_LOG2N, kFFTRadix2);
    vDSP_hann_window(_window, SPECTRUM_N, vDSP_HANN_NORM);
  }
  return self;
}

- (void)invalidate {
  if (_tap != NULL) {
    AudioQueueProcessingTapDispose(_tap);
    _tap = NULL;
  }
}

- (void)dealloc {
  [self invalidate];
  if (_fft != NULL) vDSP_destroy_fftsetup(_fft);
}

#pragma mark - Audio thread

/// Copies the frames into the ring as left and right floats. Skips them if
/// the main thread holds the lock, rather than wait on the audio thread.
- (void)takeFrames:(UInt32)frames from:(AudioBufferList *)list {
  if (frames == 0 || list == NULL || list->mNumberBuffers == 0) return;
  if (!os_unfair_lock_trylock(&_lock)) return;

  BOOL isFloat = (_format.mFormatFlags & kAudioFormatFlagIsFloat) != 0;
  BOOL interleaved = (_format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0;
  UInt32 channels = MAX(1u, _format.mChannelsPerFrame);

  for (UInt32 i = 0; i < frames; i++) {
    float l = 0, r = 0;
    if (interleaved) {
      UInt32 rightIndex = channels > 1 ? 1 : 0;
      if (isFloat) {
        const float *data = list->mBuffers[0].mData;
        l = data[i * channels];
        r = data[i * channels + rightIndex];
      } else {
        const SInt16 *data = list->mBuffers[0].mData;
        l = data[i * channels] / 32768.0f;
        r = data[i * channels + rightIndex] / 32768.0f;
      }
    } else {
      UInt32 rightBuffer = list->mNumberBuffers > 1 ? 1 : 0;
      if (isFloat) {
        l = ((const float *)list->mBuffers[0].mData)[i];
        r = ((const float *)list->mBuffers[rightBuffer].mData)[i];
      } else {
        l = ((const SInt16 *)list->mBuffers[0].mData)[i] / 32768.0f;
        r = ((const SInt16 *)list->mBuffers[rightBuffer].mData)[i] / 32768.0f;
      }
    }
    NSUInteger at = _written % SPECTRUM_RING;
    _left[at] = l;
    _right[at] = r;
    _written++;
  }
  os_unfair_lock_unlock(&_lock);
}

#pragma mark - Analysis (main thread)

/// Power of each frequency bin (N/2 of them) for one signal.
- (void)power:(const float *)signal into:(float *)power {
  float windowed[SPECTRUM_N];
  vDSP_vmul(signal, 1, _window, 1, windowed, 1, SPECTRUM_N);

  float real[SPECTRUM_N / 2], imag[SPECTRUM_N / 2];
  DSPSplitComplex split = { real, imag };
  vDSP_ctoz((const DSPComplex *)windowed, 2, &split, 1, SPECTRUM_N / 2);
  vDSP_fft_zrip(_fft, &split, 1, SPECTRUM_LOG2N, kFFTDirection_Forward);
  split.imagp[0] = 0;  // packed Nyquist term; ignore it
  vDSP_zvmags(&split, 1, power, 1, SPECTRUM_N / 2);
}

- (BOOL)bands:(float *)bands count:(NSUInteger)count {
  if (count == 0 || _fft == NULL) return NO;

  float left[SPECTRUM_N], right[SPECTRUM_N];
  os_unfair_lock_lock(&_lock);
  NSUInteger written = _written;
  if (written >= SPECTRUM_N) {
    NSUInteger start = written - SPECTRUM_N;
    for (NSUInteger i = 0; i < SPECTRUM_N; i++) {
      NSUInteger at = (start + i) % SPECTRUM_RING;
      left[i] = _left[at];
      right[i] = _right[at];
    }
  }
  os_unfair_lock_unlock(&_lock);
  if (written < SPECTRUM_N) return NO;

  // Both channels count: left and right power added together.
  float leftPower[SPECTRUM_N / 2], rightPower[SPECTRUM_N / 2];
  [self power:left into:leftPower];
  [self power:right into:rightPower];

  double rate = _format.mSampleRate > 0 ? _format.mSampleRate : 44100;
  double binHz = rate / SPECTRUM_N;
  double ratio = SPECTRUM_HIGH_HZ / SPECTRUM_LOW_HZ;

  float levelDB[count];
  float loudest = -200;
  for (NSUInteger b = 0; b < count; b++) {
    double lo = SPECTRUM_LOW_HZ * pow(ratio, (double)b / count);
    double hi = SPECTRUM_LOW_HZ * pow(ratio, (double)(b + 1) / count);
    NSUInteger first = MAX(1, (NSUInteger)floor(lo / binHz));
    NSUInteger last = MIN(SPECTRUM_N / 2 - 1, MAX(first, (NSUInteger)ceil(hi / binHz)));
    double sum = 0;
    for (NSUInteger k = first; k <= last; k++) sum += leftPower[k] + rightPower[k];
    // Higher bands hold less energy; tilt up 3 dB an octave so the bars
    // look even across the range.
    double tilt = 3.0 * log2(sqrt(lo * hi) / 1000.0);
    levelDB[b] = 10 * log10(sum / (last - first + 1) + 1e-12) + tilt;
    loudest = MAX(loudest, levelDB[b]);
  }

  // Automatic gain: follow the loudest band up at once, let it fall slowly.
  _reference = MAX(loudest, _reference - 0.3f);
  float floorDB = _reference - SPECTRUM_RANGE_DB;
  for (NSUInteger b = 0; b < count; b++) {
    bands[b] = fminf(1, fmaxf(0, (levelDB[b] - floorDB) / SPECTRUM_RANGE_DB));
  }
  return YES;
}

@end
