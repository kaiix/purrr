#ifndef PURRR_SPEECH_BRIDGE_H
#define PURRR_SPEECH_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct PurrrAsrHandle PurrrAsrHandle;

typedef enum PurrrAsrEventKind {
    PURRR_ASR_EVENT_CONNECTING = 0,
    PURRR_ASR_EVENT_READY = 1,
    PURRR_ASR_EVENT_INTERIM = 2,
    PURRR_ASR_EVENT_FINAL = 3,
    PURRR_ASR_EVENT_ERROR = 4,
    PURRR_ASR_EVENT_CANCELLED = 5
} PurrrAsrEventKind;

typedef void (*PurrrAsrEventCallback)(
    void *context,
    uint64_t session_id,
    int32_t event_kind,
    const char *message
);

typedef struct PurrrAsrCallbacks {
    void *context;
    PurrrAsrEventCallback on_event;
} PurrrAsrCallbacks;

PurrrAsrHandle *purrr_asr_create(
    PurrrAsrCallbacks callbacks,
    const char *credential_path
);

void purrr_asr_destroy(PurrrAsrHandle *handle);

int32_t purrr_asr_start(PurrrAsrHandle *handle, uint64_t session_id);

int32_t purrr_asr_push_audio(
    PurrrAsrHandle *handle,
    const uint8_t *bytes,
    uint32_t length
);

int32_t purrr_asr_finish(PurrrAsrHandle *handle);

int32_t purrr_asr_cancel(PurrrAsrHandle *handle);

/* On-device recognition. Calls block, and one model must not be used from two threads at once. */
typedef struct PurrrLocalModel PurrrLocalModel;

/* Returns NULL if a model file is missing or invalid. */
PurrrLocalModel *purrr_local_load(const char *recognizer_path, const char *vad_path);

/* 16 kHz mono, signed 16-bit PCM. Returns NULL on failure; release the text when done. */
char *purrr_local_transcribe(
    const PurrrLocalModel *model,
    const uint8_t *bytes,
    size_t length
);

void purrr_local_free_text(char *text);

void purrr_local_free(PurrrLocalModel *model);

#ifdef __cplusplus
}
#endif

#endif
