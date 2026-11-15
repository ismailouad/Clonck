#ifndef CLONCK_DSP_H
#define CLONCK_DSP_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define CLONCK_MAX_SLOTS 128
#define CLONCK_MAX_VOICES 32
#define CLONCK_RING_CAPACITY 256
#define CLONCK_DELAY_SIZE 4096

typedef struct {
    const float *samples;
    uint32_t length;
} ClonckAudioBuffer;

typedef struct {
    ClonckAudioBuffer buffers[CLONCK_MAX_SLOTS];
    uint32_t count;
    double sampleRate;
} ClonckSampleBank;

typedef struct {
    uint32_t bufferIndex;
    float gain;
    float pitchRate;
    float pan; /* -1.0 (left) to +1.0 (right) */
} ClonckVoiceTrigger;

typedef struct ClonckDSPEngine ClonckDSPEngine;

ClonckDSPEngine *clonck_dsp_create(double sampleRate);
void clonck_dsp_destroy(ClonckDSPEngine *engine);

/* Updates parameters atomically without locking the audio thread. */
void clonck_dsp_set_params(
    ClonckDSPEngine *engine,
    float masterVolume,
    float spatialWidth,
    float roomAmbience,
    bool muted
);

/* Updates sample rate if the hardware output format changes. */
void clonck_dsp_set_sample_rate(ClonckDSPEngine *engine, double sampleRate);

/* Allocates and builds an immutable sample bank from raw float arrays (copied internally). */
ClonckSampleBank *clonck_sample_bank_create(
    const float *const *buffers,
    const uint32_t *lengths,
    uint32_t count,
    double sampleRate
);
void clonck_sample_bank_destroy(ClonckSampleBank *bank);

/* Atomically swaps the active sample bank. Returns the previous bank for delayed destruction. */
ClonckSampleBank *clonck_dsp_swap_bank(ClonckDSPEngine *engine, ClonckSampleBank *newBank);

/* Thread-safe trigger submission from keystroke or UI threads (never blocks audio thread). */
bool clonck_dsp_trigger(
    ClonckDSPEngine *engine,
    uint32_t bufferIndex,
    float gain,
    float pitchRate,
    float pan
);

/* Stops all active voices immediately. */
void clonck_dsp_silence_all(ClonckDSPEngine *engine);

/* Real-time safe stereo audio render callback. Zero locks, zero allocations. */
void clonck_dsp_render(
    ClonckDSPEngine *engine,
    float *outL,
    float *outR,
    uint32_t frameCount
);

/* Lightweight atomic telemetry for UI metering. */
float clonck_dsp_get_peak_level(ClonckDSPEngine *engine);
uint32_t clonck_dsp_get_active_voices(ClonckDSPEngine *engine);

#ifdef __cplusplus
}
#endif

#endif /* CLONCK_DSP_H */
