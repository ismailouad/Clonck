#include "ClonckDSP.h"

#include <math.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

typedef struct {
    bool active;
    uint32_t bufferIndex;
    double phase;
    double phaseStep;
    float gainL;
    float gainR;
    uint64_t bankGen;
} ClonckActiveVoice;

struct ClonckDSPEngine {
    _Atomic double sampleRate;
    _Atomic float targetVolume;
    _Atomic float spatialWidth;
    _Atomic float roomAmbience;
    _Atomic bool muted;
    _Atomic uint64_t bankGeneration;
    _Atomic(ClonckSampleBank *) activeBank;

    /* Trigger ring buffer: producer serialized via unfair lock (never touches audio thread);
       audio thread only loads writeIdx atomically and stores readIdx atomically. */
    os_unfair_lock producerLock;
    ClonckVoiceTrigger ring[CLONCK_RING_CAPACITY];
    _Atomic uint32_t ringWriteIdx;
    _Atomic uint32_t ringReadIdx;
    _Atomic uint32_t silenceEpoch;
    uint32_t lastHandledSilenceEpoch;

    /* Audio-thread-only state */
    ClonckActiveVoice voices[CLONCK_MAX_VOICES];
    uint64_t activeVoicesBankGen;
    float smoothedVolume;
    float delayL[CLONCK_DELAY_SIZE];
    float delayR[CLONCK_DELAY_SIZE];
    uint32_t delayWriteIdx;
    float reflLpL;
    float reflLpR;

    /* Telemetry */
    _Atomic float peakLevel;
    _Atomic uint32_t activeVoiceCount;
};

static inline float clampf(float x, float lo, float hi) {
    return x < lo ? lo : (x > hi ? hi : x);
}

static inline float soft_limit(float x) {
    /* Smooth linear-to-saturated limiting past 0.85 so rapid chords never clip harshly */
    float ax = fabsf(x);
    if (ax <= 0.85f) {
        return x;
    }
    float sign = x >= 0.0f ? 1.0f : -1.0f;
    float excess = ax - 0.85f;
    return sign * (0.85f + 0.14f * tanhf(excess / 0.25f));
}

ClonckDSPEngine *clonck_dsp_create(double sampleRate) {
    ClonckDSPEngine *engine = (ClonckDSPEngine *)calloc(1, sizeof(ClonckDSPEngine));
    if (!engine) return NULL;

    double sr = sampleRate > 8000.0 ? sampleRate : 48000.0;
    atomic_init(&engine->sampleRate, sr);
    atomic_init(&engine->targetVolume, 0.8f);
    atomic_init(&engine->spatialWidth, 0.75f);
    atomic_init(&engine->roomAmbience, 0.35f);
    atomic_init(&engine->muted, false);
    atomic_init(&engine->bankGeneration, 0);
    atomic_init(&engine->activeBank, NULL);
    atomic_init(&engine->ringWriteIdx, 0);
    atomic_init(&engine->ringReadIdx, 0);
    atomic_init(&engine->silenceEpoch, 0);
    atomic_init(&engine->peakLevel, 0.0f);
    atomic_init(&engine->activeVoiceCount, 0);

    engine->producerLock = OS_UNFAIR_LOCK_INIT;
    engine->smoothedVolume = 0.8f;
    return engine;
}

void clonck_dsp_destroy(ClonckDSPEngine *engine) {
    if (!engine) return;
    ClonckSampleBank *bank = atomic_exchange_explicit(&engine->activeBank, NULL, memory_order_acq_rel);
    if (bank) {
        clonck_sample_bank_destroy(bank);
    }
    free(engine);
}

void clonck_dsp_set_params(
    ClonckDSPEngine *engine,
    float masterVolume,
    float spatialWidth,
    float roomAmbience,
    bool muted
) {
    if (!engine) return;
    atomic_store_explicit(&engine->targetVolume, clampf(masterVolume, 0.0f, 1.5f), memory_order_relaxed);
    atomic_store_explicit(&engine->spatialWidth, clampf(spatialWidth, 0.0f, 1.0f), memory_order_relaxed);
    atomic_store_explicit(&engine->roomAmbience, clampf(roomAmbience, 0.0f, 1.0f), memory_order_relaxed);
    atomic_store_explicit(&engine->muted, muted, memory_order_relaxed);
}

void clonck_dsp_set_sample_rate(ClonckDSPEngine *engine, double sampleRate) {
    if (!engine || sampleRate < 8000.0) return;
    atomic_store_explicit(&engine->sampleRate, sampleRate, memory_order_relaxed);
}

ClonckSampleBank *clonck_sample_bank_create(
    const float *const *buffers,
    const uint32_t *lengths,
    uint32_t count,
    double sampleRate
) {
    if (!buffers || !lengths || count == 0) return NULL;
    ClonckSampleBank *bank = (ClonckSampleBank *)calloc(1, sizeof(ClonckSampleBank));
    if (!bank) return NULL;

    uint32_t clampedCount = count > CLONCK_MAX_SLOTS ? CLONCK_MAX_SLOTS : count;
    bank->count = clampedCount;
    bank->sampleRate = sampleRate > 8000.0 ? sampleRate : 48000.0;

    for (uint32_t i = 0; i < clampedCount; i++) {
        uint32_t len = lengths[i];
        if (len > 0 && buffers[i] != NULL) {
            /* Allocate 4 extra zero-padded guard samples for safe cubic/linear interpolation */
            float *copy = (float *)calloc((size_t)len + 4, sizeof(float));
            if (copy) {
                memcpy(copy, buffers[i], (size_t)len * sizeof(float));
                bank->buffers[i].samples = copy;
                bank->buffers[i].length = len;
            }
        }
    }
    return bank;
}

void clonck_sample_bank_destroy(ClonckSampleBank *bank) {
    if (!bank) return;
    for (uint32_t i = 0; i < bank->count; i++) {
        if (bank->buffers[i].samples) {
            free((void *)bank->buffers[i].samples);
        }
    }
    free(bank);
}

ClonckSampleBank *clonck_dsp_swap_bank(ClonckDSPEngine *engine, ClonckSampleBank *newBank) {
    if (!engine) return NULL;
    atomic_fetch_add_explicit(&engine->bankGeneration, 1, memory_order_acq_rel);
    return atomic_exchange_explicit(&engine->activeBank, newBank, memory_order_acq_rel);
}

bool clonck_dsp_trigger(
    ClonckDSPEngine *engine,
    uint32_t bufferIndex,
    float gain,
    float pitchRate,
    float pan
) {
    if (!engine) return false;
    if (atomic_load_explicit(&engine->muted, memory_order_relaxed)) {
        return false;
    }

    os_unfair_lock_lock(&engine->producerLock);
    uint32_t w = atomic_load_explicit(&engine->ringWriteIdx, memory_order_relaxed);
    uint32_t r = atomic_load_explicit(&engine->ringReadIdx, memory_order_acquire);
    if (w - r >= CLONCK_RING_CAPACITY) {
        os_unfair_lock_unlock(&engine->producerLock);
        return false;
    }

    ClonckVoiceTrigger *slot = &engine->ring[w & (CLONCK_RING_CAPACITY - 1)];
    slot->bufferIndex = bufferIndex;
    slot->gain = clampf(gain, 0.0f, 2.0f);
    slot->pitchRate = clampf(pitchRate, 0.35f, 2.5f);
    slot->pan = clampf(pan, -1.0f, 1.0f);

    atomic_store_explicit(&engine->ringWriteIdx, w + 1, memory_order_release);
    os_unfair_lock_unlock(&engine->producerLock);
    return true;
}

void clonck_dsp_silence_all(ClonckDSPEngine *engine) {
    if (!engine) return;
    atomic_fetch_add_explicit(&engine->silenceEpoch, 1, memory_order_release);
}

static void spawn_voice(
    ClonckDSPEngine *engine,
    const ClonckSampleBank *bank,
    uint64_t gen,
    const ClonckVoiceTrigger *trig,
    double engineSR,
    float width
) {
    if (!bank || trig->bufferIndex >= bank->count) return;
    const ClonckAudioBuffer *buf = &bank->buffers[trig->bufferIndex];
    if (!buf->samples || buf->length < 2) return;

    /* Find free slot, or steal the furthest-progressed voice */
    int targetIdx = -1;
    double maxProgress = -1.0;
    for (int i = 0; i < CLONCK_MAX_VOICES; i++) {
        if (!engine->voices[i].active) {
            targetIdx = i;
            break;
        }
        double prog = engine->voices[i].phase / (double)bank->buffers[engine->voices[i].bufferIndex].length;
        if (prog > maxProgress) {
            maxProgress = prog;
            targetIdx = i;
        }
    }
    if (targetIdx < 0) return;

    /* Equal-power stereo panning scaled by spatialWidth (anchored cleanly across keyboard width) */
    float effectivePan = clampf(trig->pan * width * 0.72f, -1.0f, 1.0f);
    double angle = ((double)effectivePan + 1.0) * (M_PI * 0.25);
    float gainL = trig->gain * (float)cos(angle);
    float gainR = trig->gain * (float)sin(angle);

    double srRatio = bank->sampleRate / engineSR;
    ClonckActiveVoice *v = &engine->voices[targetIdx];
    v->active = true;
    v->bufferIndex = trig->bufferIndex;
    v->phase = 0.0;
    v->phaseStep = (double)trig->pitchRate * srRatio;
    v->gainL = gainL;
    v->gainR = gainR;
    v->bankGen = gen;
}

void clonck_dsp_render(
    ClonckDSPEngine *engine,
    float *outL,
    float *outR,
    uint32_t frameCount
) {
    if (!engine || !outL || !outR || frameCount == 0) return;

    const ClonckSampleBank *bank = atomic_load_explicit(&engine->activeBank, memory_order_acquire);
    uint64_t gen = atomic_load_explicit(&engine->bankGeneration, memory_order_acquire);

    /* If sample bank changed, drop stale voices safely before reading new bank */
    if (gen != engine->activeVoicesBankGen) {
        memset(engine->voices, 0, sizeof(engine->voices));
        engine->activeVoicesBankGen = gen;
    }

    uint32_t curSilence = atomic_load_explicit(&engine->silenceEpoch, memory_order_acquire);
    if (curSilence != engine->lastHandledSilenceEpoch) {
        memset(engine->voices, 0, sizeof(engine->voices));
        engine->lastHandledSilenceEpoch = curSilence;
    }

    double engineSR = atomic_load_explicit(&engine->sampleRate, memory_order_relaxed);
    if (engineSR < 8000.0) engineSR = 48000.0;
    float targetVol = atomic_load_explicit(&engine->targetVolume, memory_order_relaxed);
    float width = atomic_load_explicit(&engine->spatialWidth, memory_order_relaxed);
    float ambience = atomic_load_explicit(&engine->roomAmbience, memory_order_relaxed);
    bool muted = atomic_load_explicit(&engine->muted, memory_order_relaxed);
    if (muted) targetVol = 0.0f;

    /* Drain pending trigger events from lock-free ring buffer */
    uint32_t r = atomic_load_explicit(&engine->ringReadIdx, memory_order_relaxed);
    uint32_t w = atomic_load_explicit(&engine->ringWriteIdx, memory_order_acquire);
    while (r != w) {
        ClonckVoiceTrigger trig = engine->ring[r & (CLONCK_RING_CAPACITY - 1)];
        if (bank && !muted) {
            spawn_voice(engine, bank, gen, &trig, engineSR, width);
        }
        r++;
    }
    atomic_store_explicit(&engine->ringReadIdx, r, memory_order_release);

    /* Phase-coherent acoustic desk warmth & natural speaker crossfeed coefficients (zero comb delay) */
    float warmAlpha = 1.0f - expf(-2.0f * (float)M_PI * 380.0f / (float)engineSR);
    float warmBoost = ambience * 0.28f;
    float crossMix  = ambience * 0.09f;
    float blockPeak = 0.0f;
    uint32_t activeVoices = 0;

    for (uint32_t f = 0; f < frameCount; f++) {
        engine->smoothedVolume += (targetVol - engine->smoothedVolume) * 0.008f;

        float sumL = 0.0f;
        float sumR = 0.0f;

        if (bank && engine->smoothedVolume > 1e-5f) {
            for (int i = 0; i < CLONCK_MAX_VOICES; i++) {
                ClonckActiveVoice *v = &engine->voices[i];
                if (!v->active) continue;

                const ClonckAudioBuffer *buf = &bank->buffers[v->bufferIndex];
                uint32_t idx = (uint32_t)v->phase;
                if (idx >= buf->length) {
                    v->active = false;
                    continue;
                }

                /* Linear interpolation with zero-padded guard sample at buf->length */
                float frac = (float)(v->phase - (double)idx);
                float s0 = buf->samples[idx];
                float s1 = buf->samples[idx + 1];
                float sample = s0 + (s1 - s0) * frac;

                sumL += sample * v->gainL;
                sumR += sample * v->gainR;

                v->phase += v->phaseStep;
                if ((uint32_t)v->phase >= buf->length) {
                    v->active = false;
                }
            }
        }

        /* Zero-delay acoustic speaker crosstalk & warm low-mid desk body */
        float dryL = sumL + sumR * crossMix;
        float dryR = sumR + sumL * crossMix;

        engine->reflLpL += warmAlpha * (dryL - engine->reflLpL);
        engine->reflLpR += warmAlpha * (dryR - engine->reflLpR);

        float shapedL = dryL + engine->reflLpL * warmBoost;
        float shapedR = dryR + engine->reflLpR * warmBoost;

        float finalL = soft_limit(shapedL * engine->smoothedVolume);
        float finalR = soft_limit(shapedR * engine->smoothedVolume);

        outL[f] = finalL;
        outR[f] = finalR;

        float absMax = fmaxf(fabsf(finalL), fabsf(finalR));
        if (absMax > blockPeak) blockPeak = absMax;
    }

    for (int i = 0; i < CLONCK_MAX_VOICES; i++) {
        if (engine->voices[i].active) activeVoices++;
    }

    float prevPeak = atomic_load_explicit(&engine->peakLevel, memory_order_relaxed);
    float decayed = fmaxf(blockPeak, prevPeak * 0.85f);
    atomic_store_explicit(&engine->peakLevel, decayed, memory_order_relaxed);
    atomic_store_explicit(&engine->activeVoiceCount, activeVoices, memory_order_relaxed);
}

float clonck_dsp_get_peak_level(ClonckDSPEngine *engine) {
    if (!engine) return 0.0f;
    return atomic_load_explicit(&engine->peakLevel, memory_order_relaxed);
}

uint32_t clonck_dsp_get_active_voices(ClonckDSPEngine *engine) {
    if (!engine) return 0;
    return atomic_load_explicit(&engine->activeVoiceCount, memory_order_relaxed);
}
