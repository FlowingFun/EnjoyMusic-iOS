#pragma once
#include <math.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

// All coefficients and state belong to one item. No allocations, locks or
// callbacks into Swift on the render thread.
enum { QNBands = 10, QNChannels = 2 };
typedef struct {
    double b0, b1, b2, a1, a2;
    double x[QNChannels], y[QNChannels];
} QNSection;
typedef struct {
    float db[QNBands];
    QNSection filter[QNBands];
    int count;
    double trim;
} QNTone;

static inline void QNConfigure(QNTone *bank, double rate) {
    const double hz[QNBands] = {31,63,125,250,500,1000,2000,4000,8000,16000};
    memset(bank->filter, 0, sizeof bank->filter);
    bank->count = 0;
    bank->trim = 1;
    if (!isfinite(rate) || rate < 8000 || rate > 384000) return;
    double maxGain = 0;
    for (int i=0; i<QNBands; i++) {
        double gain = bank->db[i];
        if (hz[i] >= rate*0.48 || !isfinite(gain) || gain == 0 || fabs(gain)>9) continue;
        maxGain = fmax(maxGain, gain);
        double a = pow(10, gain/40), w = 6.283185307179586 * hz[i]/rate;
        double alpha = sin(w)/(2*1.41), a0 = 1+alpha/a;
        QNSection *s = &bank->filter[bank->count++];
        s->b0 = (1+alpha*a)/a0;
        s->b1 = s->a1 = -2*cos(w)/a0;
        s->b2 = (1-alpha*a)/a0;
        s->a2 = (1-alpha/a)/a0;
    }
    bank->trim = pow(10, -maxGain*1.40/20);
}

static inline void QNProcess(QNTone *bank, float *data, size_t frames, size_t stride, size_t channel) {
    if (!data || !bank->count || channel >= QNChannels) return;
    for (size_t i=0; i<frames; ++i) {
        double v = data[i*stride] * bank->trim;
        for (int j=0; j<bank->count; ++j) {
            QNSection *s = &bank->filter[j];
            double output = v*s->b0 + s->x[channel];
            s->x[channel] = v*s->b1 + s->y[channel] - output*s->a1;
            s->y[channel] = v*s->b2 - output*s->a2;
            v = output;
        }
        data[i*stride] = (float)fmax(-1, fmin(1, v));
    }
}

#ifdef __OBJC__
#import <AVFoundation/AVFoundation.h>
#import <MediaToolbox/MediaToolbox.h>

static void QNInit(MTAudioProcessingTapRef tap, void *info, void **storage) {
    *storage = info;
}
static void QNRelease(MTAudioProcessingTapRef tap) {
    free(MTAudioProcessingTapGetStorage(tap));
}
static void QNPrepare(MTAudioProcessingTapRef tap, CMItemCount maxFrames,
                      const AudioStreamBasicDescription *asbd) {
    QNTone *tone = MTAudioProcessingTapGetStorage(tap);
    bool ok = asbd->mFormatID == kAudioFormatLinearPCM && asbd->mBitsPerChannel == 32 &&
              (asbd->mFormatFlags & kAudioFormatFlagIsFloat) &&
              !(asbd->mFormatFlags & kAudioFormatFlagIsBigEndian) && asbd->mChannelsPerFrame <= QNChannels;
    QNConfigure(tone, ok ? asbd->mSampleRate : 0);
}
static void QNRender(MTAudioProcessingTapRef tap, CMItemCount requested, MTAudioProcessingTapFlags flags,
                     AudioBufferList *buffers, CMItemCount *actual, MTAudioProcessingTapFlags *outFlags) {
    *actual = 0;
    if (MTAudioProcessingTapGetSourceAudio(tap, requested, buffers, outFlags, NULL, actual) != noErr || *actual <= 0) return;
    QNTone *bank = MTAudioProcessingTapGetStorage(tap);
    if (!bank->count) return;
    if (*outFlags & kMTAudioProcessingTapFlag_StartOfStream) {
        for (int j=0; j<bank->count; j++) {
            memset(bank->filter[j].x, 0, sizeof bank->filter[j].x);
            memset(bank->filter[j].y, 0, sizeof bank->filter[j].y);
        }
    }
    size_t channel = 0;
    for (UInt32 i=0; i<buffers->mNumberBuffers; ++i) {
        AudioBuffer b = buffers->mBuffers[i];
        if (!b.mData || !b.mNumberChannels || b.mNumberChannels+channel > QNChannels ||
            (size_t)*actual > b.mDataByteSize/(sizeof(float)*b.mNumberChannels)) return;
        for (UInt32 c=0; c<b.mNumberChannels; ++c) {
            QNProcess(bank, (float *)b.mData+c, (size_t)*actual, b.mNumberChannels, channel++);
        }
    }
}

static inline AVAudioMix * _Nullable QNMakeMix(AVAssetTrack * _Nonnull track, const float * _Nonnull gains) {
    QNTone *tone = calloc(1,sizeof(QNTone));
    if (!tone) return nil;
    memcpy(tone->db, gains, sizeof tone->db);
    MTAudioProcessingTapCallbacks callbacks = {
        kMTAudioProcessingTapCallbacksVersion_0, tone, QNInit, QNRelease, QNPrepare, NULL, QNRender
    };
    MTAudioProcessingTapRef tap = NULL;
    if (MTAudioProcessingTapCreate(kCFAllocatorDefault,&callbacks,kMTAudioProcessingTapCreationFlag_PreEffects,&tap) != noErr) {
        free(tone);
        return nil;
    }
    AVMutableAudioMixInputParameters *params = [AVMutableAudioMixInputParameters audioMixInputParametersWithTrack:track];
    params.audioTapProcessor = tap;
    CFRelease(tap);
    AVMutableAudioMix *mix = [AVMutableAudioMix audioMix];
    mix.inputParameters = @[params];
    return mix;
}
#endif
