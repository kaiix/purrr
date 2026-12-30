#ifndef PURRR_SPEECH_BRIDGE_H
#define PURRR_SPEECH_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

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
