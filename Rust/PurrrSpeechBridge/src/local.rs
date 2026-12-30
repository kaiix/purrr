//! On-device recognition with tinyasr. One blocking call per recording, without the session
//! machinery that the remote provider in `lib.rs` needs.

use std::ffi::{c_char, CStr, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::ptr;
use tinyasr::{Files, Models, Transcription, Word, DEFAULT_BEAM};

/// The Chinese model, which also recognizes English words and sentences.
const LANGUAGE: &str = "zh-Hans";

pub struct PurrrLocalModel(Models);

#[no_mangle]
/// Loads the recognizer and voice-activity models. Returns null if either is missing or invalid.
///
/// # Safety
///
/// Both paths must point to valid, NUL-terminated strings for the duration of this call.
pub unsafe extern "C" fn purrr_local_load(
    recognizer_path: *const c_char,
    vad_path: *const c_char,
) -> *mut PurrrLocalModel {
    if recognizer_path.is_null() || vad_path.is_null() {
        return ptr::null_mut();
    }
    let (Ok(recognizer), Ok(vad)) = (
        CStr::from_ptr(recognizer_path).to_str(),
        CStr::from_ptr(vad_path).to_str(),
    ) else {
        return ptr::null_mut();
    };
    let loaded = catch_unwind(|| {
        let (asr, vad) = (std::fs::read(recognizer).ok()?, std::fs::read(vad).ok()?);
        let mut models = Models::load(Files {
            asr: &asr,
            vad: &vad,
        })
        .ok()?;
        // Every step waits for its slowest thread, so more threads than fast cores is slower.
        let cores = std::thread::available_parallelism().map_or(1, usize::from);
        models.set_threads(cores.min(4));
        Some(models)
    });
    match loaded {
        Ok(Some(models)) => Box::into_raw(Box::new(PurrrLocalModel(models))),
        _ => ptr::null_mut(),
    }
}

#[no_mangle]
/// Transcribes 16 kHz mono, signed 16-bit little-endian PCM. Returns null on failure, or a string
/// to release with [`purrr_local_free_text`]. The string is empty when there is no speech.
///
/// # Safety
///
/// `model` must be a live pointer from [`purrr_local_load`] that no other thread is using.
/// `bytes` must reference at least `length` readable bytes, or be null when `length` is 0.
pub unsafe extern "C" fn purrr_local_transcribe(
    model: *const PurrrLocalModel,
    bytes: *const u8,
    length: usize,
) -> *mut c_char {
    let Some(model) = model.as_ref() else {
        return ptr::null_mut();
    };
    let pcm = if bytes.is_null() {
        &[]
    } else {
        std::slice::from_raw_parts(bytes, length)
    };
    // The model is read-only, so a panic cannot leave it half-changed.
    let text = catch_unwind(AssertUnwindSafe(|| {
        let audio = samples(pcm);
        join(Transcription::new(&model.0, &audio, &[LANGUAGE], DEFAULT_BEAM).flatten())
    }));
    match text {
        Ok(text) => CString::new(text.replace('\0', "")).map_or(ptr::null_mut(), CString::into_raw),
        Err(_) => ptr::null_mut(),
    }
}

#[no_mangle]
/// Releases a string returned by [`purrr_local_transcribe`].
///
/// # Safety
///
/// `text` must be null or a pointer from `purrr_local_transcribe` that was not released yet.
pub unsafe extern "C" fn purrr_local_free_text(text: *mut c_char) {
    if !text.is_null() {
        drop(CString::from_raw(text));
    }
}

#[no_mangle]
/// Releases a model returned by [`purrr_local_load`].
///
/// # Safety
///
/// `model` must be null or a pointer from `purrr_local_load` that was not released yet.
pub unsafe extern "C" fn purrr_local_free(model: *mut PurrrLocalModel) {
    if !model.is_null() {
        drop(Box::from_raw(model));
    }
}

fn samples(pcm: &[u8]) -> Vec<f32> {
    pcm.chunks_exact(2)
        .map(|sample| f32::from(i16::from_le_bytes([sample[0], sample[1]])) / 32_768.0)
        .collect()
}

fn join(words: impl Iterator<Item = Word>) -> String {
    let mut text = String::new();
    for word in words {
        if !text.is_empty() && !word.join {
            text.push(' ');
        }
        text.push_str(&word.text);
    }
    text
}
