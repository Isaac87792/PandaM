//
//  ASAudioTap.m
//  PandaM
//

#import "ASAudioTap.h"

#import <Accelerate/Accelerate.h>
#import <os/lock.h>
#import <stdatomic.h>

/// Frames analysed at once: 2048 at 44.1 kHz is about 46 ms.
#define SPECTRUM_LOG2N 11
#define SPECTRUM_N (1 << SPECTRUM_LOG2N)
/// Frames kept from the tap (twice the window, so a full one is always ready).
#define SPECTRUM_RING (SPECTRUM_N * 2)
/// Bands are spread between these frequencies.
#define SPECTRUM_LOW_HZ 40.0
// 12 kHz, not 16: streamed audio holds almost nothing above that, so the
// top bars never moved.
#define SPECTRUM_HIGH_HZ 12000.0
/// How many decibels below the loudest recent band count as silence.
#define SPECTRUM_RANGE_DB 36.0  // narrower = more contrast between beats
/// Most bands followed one by one; more than this share the loudest band's gain.
#define SPECTRUM_MAX_BANDS 128
/// How far a band's own gain may lift it above the loudest band's: quiet
/// treble bands still move, while near-silent ones stay down.
#define SPECTRUM_BAND_LIFT_DB 24.0

/// Sound-style bands, as on a hi-fi graphic equalizer.
static const double kStyleHz[AS_STYLE_BANDS] = {
  32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000
};
#define MAX_CHANNELS 2

/// The chosen sound style, shared by every tap. Written on the main thread;
/// each tap's audio thread copies it when the version moves on.
static os_unfair_lock gStyleLock = OS_UNFAIR_LOCK_INIT;
static float gStyleGains[AS_STYLE_BANDS];
static BOOL gStyleLateNight = NO;
static atomic_int gStyleVersion = 1;

/// One biquad filter section (RBJ cookbook), normalised so a0 = 1.
typedef struct {
  double b0, b1, b2, a1, a2;
} Biquad;

@implementation ASAudioTap {
  AudioQueueProcessingTapRef _tap;
  AudioStreamBasicDescription _format;
  BOOL _analyze;

  // Audio thread only: the style as last copied, and the filters built from it.
  int _styleVersion;
  BOOL _styleActive;
  BOOL _lateNight;
  float _preamp;
  Biquad _filters[AS_STYLE_BANDS];
  double _z1[MAX_CHANNELS][AS_STYLE_BANDS];
  double _z2[MAX_CHANNELS][AS_STYLE_BANDS];
  float _envelope;  // Late Night compressor level

  // Written on the audio thread, read on the main thread.
  os_unfair_lock _lock;
  float _left[SPECTRUM_RING];
  float _right[SPECTRUM_RING];
  NSUInteger _written;  // frames written in total

  // Main thread only.
  FFTSetup _fft;
  float _window[SPECTRUM_N];
  float _reference;  // loudest recent band, in dB (automatic gain)
  float _bandReference[SPECTRUM_MAX_BANDS];  // each band's own recent peak, in dB
  NSUInteger _bandReferenceCount;  // band count those peaks were taken at
}

+ (void)setStyleGains:(const float *)gainsDB lateNight:(BOOL)lateNight {
  os_unfair_lock_lock(&gStyleLock);
  for (int i = 0; i < AS_STYLE_BANDS; i++) {
    gStyleGains[i] = gainsDB ? gainsDB[i] : 0;
  }
  gStyleLateNight = lateNight;
  os_unfair_lock_unlock(&gStyleLock);
  atomic_fetch_add(&gStyleVersion, 1);
}

static void ASAudioTapCallback(void *clientData, AudioQueueProcessingTapRef tap,
                               UInt32 inNumberFrames, AudioTimeStamp *ioTimeStamp,
                               AudioQueueProcessingTapFlags *ioFlags,
                               UInt32 *outNumberFrames, AudioBufferList *ioData) {
  // This tap sits in the audio path: fetch the audio, shape it, pass it on.
  OSStatus status = AudioQueueProcessingTapGetSourceAudio(
      tap, inNumberFrames, ioTimeStamp, ioFlags, outNumberFrames, ioData);
  if (status != noErr) return;
  ASAudioTap *me = (__bridge ASAudioTap *)clientData;
  [me shape:*outNumberFrames in:ioData];
  [me takeFrames:*outNumberFrames from:ioData];
}

- (instancetype)initWithQueue:(AudioQueueRef)queue analyze:(BOOL)analyze {
  if ((self = [super init])) {
    _lock = OS_UNFAIR_LOCK_INIT;
    _reference = -20;
    _analyze = analyze;
    _styleVersion = 0;  // copy the style on the first callback
    UInt32 maxFrames = 0;
    OSStatus status = AudioQueueProcessingTapNew(
        queue, ASAudioTapCallback, (__bridge void *)self,
        kAudioQueueProcessingTap_PreEffects, &maxFrames, &_format, &_tap);
    if (status != noErr || _tap == NULL) {
      NSLog(@"Audio tap unavailable (%d)", (int)status);
      return nil;
    }
    if (analyze) {
      _fft = vDSP_create_fftsetup(SPECTRUM_LOG2N, kFFTRadix2);
      vDSP_hann_window(_window, SPECTRUM_N, vDSP_HANN_NORM);
    }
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

#pragma mark - Sound style (audio thread)

/// Peaking filter, or a shelf for the lowest and highest bands.
static Biquad makeBand(int band, double gainDB, double rate) {
  double f = MIN(kStyleHz[band], rate * 0.45);
  double A = pow(10, gainDB / 40);
  double w = 2 * M_PI * f / rate;
  double cw = cos(w), sw = sin(w);
  double b0, b1, b2, a0, a1, a2;
  if (band == 0 || band == AS_STYLE_BANDS - 1) {
    double alpha = sw / 2 * sqrt(2);  // shelf slope 1
    double s = 2 * sqrt(A) * alpha;
    if (band == 0) {  // low shelf
      b0 = A * ((A + 1) - (A - 1) * cw + s);
      b1 = 2 * A * ((A - 1) - (A + 1) * cw);
      b2 = A * ((A + 1) - (A - 1) * cw - s);
      a0 = (A + 1) + (A - 1) * cw + s;
      a1 = -2 * ((A - 1) + (A + 1) * cw);
      a2 = (A + 1) + (A - 1) * cw - s;
    } else {  // high shelf
      b0 = A * ((A + 1) + (A - 1) * cw + s);
      b1 = -2 * A * ((A - 1) + (A + 1) * cw);
      b2 = A * ((A + 1) + (A - 1) * cw - s);
      a0 = (A + 1) - (A - 1) * cw + s;
      a1 = 2 * ((A - 1) - (A + 1) * cw);
      a2 = (A + 1) - (A - 1) * cw - s;
    }
  } else {
    double alpha = sw / (2 * 1.1);  // Q about one octave wide
    b0 = 1 + alpha * A;
    b1 = -2 * cw;
    b2 = 1 - alpha * A;
    a0 = 1 + alpha / A;
    a1 = -2 * cw;
    a2 = 1 - alpha / A;
  }
  return (Biquad){ b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0 };
}

/// Picks up a new style if one was chosen. Never waits for the lock.
- (void)refreshStyle {
  int version = atomic_load(&gStyleVersion);
  if (version == _styleVersion) return;
  if (!os_unfair_lock_trylock(&gStyleLock)) return;
  float gains[AS_STYLE_BANDS];
  memcpy(gains, gStyleGains, sizeof gains);
  BOOL lateNight = gStyleLateNight;
  os_unfair_lock_unlock(&gStyleLock);

  double rate = _format.mSampleRate > 0 ? _format.mSampleRate : 44100;
  float loudest = 0;
  BOOL active = lateNight;
  for (int b = 0; b < AS_STYLE_BANDS; b++) {
    _filters[b] = makeBand(b, gains[b], rate);
    loudest = MAX(loudest, gains[b]);
    if (gains[b] != 0) active = YES;
  }
  // Turn the whole sound down by the biggest boost so peaks cannot clip.
  _preamp = powf(10, -loudest / 20);
  _lateNight = lateNight;
  if (active && !_styleActive) {
    memset(_z1, 0, sizeof _z1);
    memset(_z2, 0, sizeof _z2);
    _envelope = 0;
  }
  _styleActive = active;
  _styleVersion = version;
}

/// Applies the style to float audio in place. Off: the audio is untouched.
- (void)shape:(UInt32)frames in:(AudioBufferList *)list {
  [self refreshStyle];
  if (!_styleActive || frames == 0 || list == NULL || list->mNumberBuffers == 0) return;
  if ((_format.mFormatFlags & kAudioFormatFlagIsFloat) == 0) return;  // float only

  BOOL interleaved = (_format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0;
  UInt32 channels = MIN((UInt32)MAX_CHANNELS, MAX(1u, _format.mChannelsPerFrame));
  double rate = _format.mSampleRate > 0 ? _format.mSampleRate : 44100;
  // Late Night: gentle compressor so quiet parts come up and loud ones stay down.
  float attack = expf(-1.0f / (0.005f * rate));
  float release = expf(-1.0f / (0.200f * rate));
  const float threshold = powf(10, -24.0f / 20), ratio = 4, makeup = powf(10, 9.0f / 20);

  for (UInt32 i = 0; i < frames; i++) {
    float *samples[MAX_CHANNELS];
    for (UInt32 c = 0; c < channels; c++) {
      if (interleaved) {
        samples[c] = (float *)list->mBuffers[0].mData + i * _format.mChannelsPerFrame + c;
      } else {
        UInt32 buffer = MIN(c, list->mNumberBuffers - 1);
        samples[c] = (float *)list->mBuffers[buffer].mData + i;
      }
    }
    float peak = 0;
    for (UInt32 c = 0; c < channels; c++) {
      double x = *samples[c] * _preamp;
      for (int b = 0; b < AS_STYLE_BANDS; b++) {
        Biquad f = _filters[b];
        // Transposed direct form II.
        double y = f.b0 * x + _z1[c][b];
        _z1[c][b] = f.b1 * x - f.a1 * y + _z2[c][b];
        _z2[c][b] = f.b2 * x - f.a2 * y;
        x = y;
      }
      *samples[c] = (float)x;
      peak = fmaxf(peak, fabsf((float)x));
    }
    if (_lateNight) {
      float coeff = peak > _envelope ? attack : release;
      _envelope = coeff * _envelope + (1 - coeff) * peak;
      float gain = makeup;
      if (_envelope > threshold) {
        gain *= powf(_envelope / threshold, 1.0f / ratio - 1);
      }
      for (UInt32 c = 0; c < channels; c++) {
        *samples[c] = fmaxf(-1, fminf(1, *samples[c] * gain));
      }
    }
  }
}

#pragma mark - Analysis feed (audio thread)

/// Copies the frames into the ring as left and right floats. Skips them if
/// the main thread holds the lock, rather than wait on the audio thread.
- (void)takeFrames:(UInt32)frames from:(AudioBufferList *)list {
  if (!_analyze) return;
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
  // Stop short of what the stream can hold: a half-rate stream (AAC+ decoded
  // without its treble layer) has nothing above about 10 kHz, so its last
  // bar never moved.
  double high = MIN(SPECTRUM_HIGH_HZ, rate * 0.42);
  double ratio = high / SPECTRUM_LOW_HZ;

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
  // Each band also follows its own peak, so quiet treble bands are judged
  // against themselves, lifted at most SPECTRUM_BAND_LIFT_DB.
  if (count != _bandReferenceCount) {
    for (NSUInteger b = 0; b < SPECTRUM_MAX_BANDS; b++) _bandReference[b] = -200;
    _bandReferenceCount = count;
  }
  for (NSUInteger b = 0; b < count; b++) {
    float reference = _reference;
    if (b < SPECTRUM_MAX_BANDS) {
      _bandReference[b] = MAX(levelDB[b], _bandReference[b] - 0.3f);
      reference = MAX(_bandReference[b], _reference - (float)SPECTRUM_BAND_LIFT_DB);
    }
    float floorDB = reference - SPECTRUM_RANGE_DB;
    bands[b] = fminf(1, fmaxf(0, (levelDB[b] - floorDB) / SPECTRUM_RANGE_DB));
  }
  return YES;
}

@end
