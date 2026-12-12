pub mod audio_analysis;
pub mod audio_driver;
pub mod chord_detector;
pub mod dsp;
pub mod mic_capture;
pub mod pitch_shifter;
pub mod synth;
pub mod voice;

use std::ffi::CString;
use std::os::raw::c_char;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::{Mutex, OnceLock};

use audio_driver::AudioDriver;
use synth::{DspRenderer, MidiReceiver};

static DRIVER: OnceLock<Mutex<AudioDriver>> = OnceLock::new();

fn json_c_string_or_error(res: Result<String, String>) -> *mut c_char {
    match res {
        Ok(json_str) => CString::new(json_str)
            .unwrap_or_else(|_| CString::new("{\"error\":\"NUL interno en JSON\"}").unwrap())
            .into_raw(),
        Err(err) => {
            let safe_msg = err.replace('\\', "\\\\").replace('"', "\\\"");
            let err_json = format!("{{\"error\":\"{}\"}}", safe_msg);
            CString::new(err_json)
                .unwrap_or_else(|_| CString::new("{\"error\":\"Fallo en análisis\"}").unwrap())
                .into_raw()
        }
    }
}

/// Inicializa el motor DSP nativo.
///
/// # Tripla de Hoare:
/// - {P}: `sample_rate > 0.0` (o usa fallback 44100.0).
/// - {Q}: `DRIVER` está inicializado de forma atómica y segura contra carreras (`OnceLock`).
/// - {I}: No lanza pánicos cruzando el C ABI (`catch_unwind`).
#[no_mangle]
pub extern "C" fn acordeon_engine_init(sample_rate: f32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        let rate = if !sample_rate.is_finite() || sample_rate <= 0.0 {
            44100.0
        } else {
            sample_rate
        };
        DRIVER.get_or_init(|| Mutex::new(AudioDriver::new(rate)));
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_engine_note_on(midi_note: u8) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.note_on(midi_note);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_engine_note_on_channel(accordion_number: u8, midi_note: u8) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.note_on_for_panel(accordion_number, midi_note);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_engine_play_click(is_downbeat: bool, volume: f32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.play_click(is_downbeat, volume);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_engine_set_metronome(active: bool, bpm: f32, volume: f32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.set_metronome(active, bpm, volume);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_engine_set_metronome_offset(offset_sec: f64) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.set_metronome_offset(offset_sec);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_load_pcm(
    samples_ptr: *const f32,
    len: usize,
    sample_rate: f32,
) -> f64 {
    if samples_ptr.is_null() || len == 0 {
        return 0.0;
    }
    catch_unwind(AssertUnwindSafe(|| {
        let slice = unsafe { std::slice::from_raw_parts(samples_ptr, len) };
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    return synth.track_load_pcm(slice.to_vec(), sample_rate);
                }
            }
        }
        0.0
    }))
    .unwrap_or(0.0)
}

/// Decodifica bytes codificados (MP3, WAV, FLAC, OGG, M4A/AAC) con `symphonia`
/// y carga el PCM resultante directamente en el mezclador WASAPI del motor Rust.
/// Retorna la duración exacta en segundos (`0.0` ante error).
#[no_mangle]
pub extern "C" fn acordeon_track_load_encoded(bytes_ptr: *const u8, len: usize) -> f64 {
    if bytes_ptr.is_null() || len < 16 {
        return 0.0;
    }
    catch_unwind(AssertUnwindSafe(|| {
        let slice = unsafe { std::slice::from_raw_parts(bytes_ptr, len) };
        let decoded = match audio_analysis::decoder::decode_audio_bytes(slice) {
            Ok(d) => d,
            Err(_) => return 0.0,
        };
        let driver_lock = DRIVER.get_or_init(|| Mutex::new(AudioDriver::new(44100.0)));
        if let Ok(driver) = driver_lock.lock() {
            if let Ok(mut synth) = driver.synth().lock() {
                return synth.track_load_pcm(decoded.mono, decoded.sample_rate);
            }
        }
        0.0
    }))
    .unwrap_or(0.0)
}

#[no_mangle]
pub extern "C" fn acordeon_track_play() {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_play();
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_pause() {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_pause();
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_stop() {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_stop();
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_seek(seconds: f64) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_seek(seconds);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_set_volume(volume: f32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_set_volume(volume);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_set_rate(rate: f32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_set_rate(rate);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_set_pitch(semitones: i32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        let synth_arc = DRIVER
            .get()
            .and_then(|d| d.lock().ok())
            .map(|drv| drv.synth().clone());

        if let Some(synth_arc) = synth_arc {
            let job = {
                synth_arc
                    .lock()
                    .ok()
                    .and_then(|mut s| s.prepare_pitch_render(semitones))
            };
            if let Some((clamped, original)) = job {
                let rendered = pitch_shifter::pitch_shift_wsola(&original, clamped);
                if let Ok(mut s) = synth_arc.lock() {
                    s.apply_rendered_pitch(clamped, rendered);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_position() -> f64 {
    catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(s) = drv.synth().lock() {
                    return s.track_position();
                }
            }
        }
        0.0
    }))
    .unwrap_or(0.0)
}

#[no_mangle]
pub extern "C" fn acordeon_track_duration() -> f64 {
    catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(s) = drv.synth().lock() {
                    return s.track_duration();
                }
            }
        }
        0.0
    }))
    .unwrap_or(0.0)
}

#[no_mangle]
pub extern "C" fn acordeon_track_slot_load_encoded(
    slot: i32,
    bytes_ptr: *const u8,
    len: usize,
) -> f64 {
    if bytes_ptr.is_null() || len < 16 {
        return 0.0;
    }
    catch_unwind(AssertUnwindSafe(|| {
        let slice = unsafe { std::slice::from_raw_parts(bytes_ptr, len) };
        let decoded = match audio_analysis::decoder::decode_audio_bytes(slice) {
            Ok(d) => d,
            Err(_) => return 0.0,
        };
        let driver_lock = DRIVER.get_or_init(|| Mutex::new(AudioDriver::new(44100.0)));
        if let Ok(driver) = driver_lock.lock() {
            if let Ok(mut synth) = driver.synth().lock() {
                return synth.track_slot_load_pcm(slot, decoded.mono, decoded.sample_rate);
            }
        }
        0.0
    }))
    .unwrap_or(0.0)
}

#[no_mangle]
pub extern "C" fn acordeon_track_slot_play(slot: i32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_slot_play(slot);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_slot_pause(slot: i32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_slot_pause(slot);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_slot_stop(slot: i32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_slot_stop(slot);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_slot_seek(slot: i32, seconds: f64) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_slot_seek(slot, seconds);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_slot_set_volume(slot: i32, volume: f32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_slot_set_volume(slot, volume);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_slot_set_rate(slot: i32, rate: f32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(mut s) = drv.synth().lock() {
                    s.track_slot_set_rate(slot, rate);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_slot_set_pitch(slot: i32, semitones: i32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        let synth_arc = DRIVER
            .get()
            .and_then(|d| d.lock().ok())
            .map(|drv| drv.synth().clone());

        if let Some(synth_arc) = synth_arc {
            let job = {
                synth_arc
                    .lock()
                    .ok()
                    .and_then(|mut s| s.prepare_pitch_render_slot(slot, semitones))
            };
            if let Some((clamped, original)) = job {
                let rendered = pitch_shifter::pitch_shift_wsola(&original, clamped);
                if let Ok(mut s) = synth_arc.lock() {
                    s.apply_rendered_pitch_slot(slot, clamped, rendered);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_track_slot_position(slot: i32) -> f64 {
    catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(s) = drv.synth().lock() {
                    return s.track_slot_position(slot);
                }
            }
        }
        0.0
    }))
    .unwrap_or(0.0)
}

#[no_mangle]
pub extern "C" fn acordeon_track_slot_duration(slot: i32) -> f64 {
    catch_unwind(AssertUnwindSafe(|| {
        if let Some(d) = DRIVER.get() {
            if let Ok(drv) = d.lock() {
                if let Ok(s) = drv.synth().lock() {
                    return s.track_slot_duration(slot);
                }
            }
        }
        0.0
    }))
    .unwrap_or(0.0)
}

#[no_mangle]
pub extern "C" fn acordeon_engine_note_off(midi_note: u8) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.note_off(midi_note);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_engine_note_off_channel(accordion_number: u8, midi_note: u8) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.note_off_for_panel(accordion_number, midi_note);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_engine_all_notes_off() {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.all_notes_off();
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_engine_all_notes_off_channel(accordion_number: u8) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.all_notes_off_for_panel(accordion_number);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_engine_set_volume(vol: f32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.set_volume(vol);
                }
            }
        }
    }));
}

#[no_mangle]
pub extern "C" fn acordeon_engine_set_panel_volume(accordion_number: u8, volume: f32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.set_panel_volume(accordion_number, volume);
                }
            }
        }
    }));
}

/// Presión del fuelle `0.0..=1.0` (amplitud + brillo + micro-desafinación).
///
/// # Tripla de Hoare:
/// - {P}: `pressure` es finito (si no, se usa 0.0).
/// - {Q}: La presión objetivo del motor queda recortada a `[0, 1]`.
#[no_mangle]
pub extern "C" fn acordeon_engine_set_bellows(pressure: f32) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        let p = if pressure.is_finite() { pressure } else { 0.0 };
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.set_bellows_pressure(p);
                }
            }
        }
    }));
}

/// Presión de fuelle ya suavizada (útil para UI/tests).
#[no_mangle]
pub extern "C" fn acordeon_engine_bellows() -> f32 {
    catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(synth) = driver.synth().lock() {
                    return synth.bellows_pressure();
                }
            }
        }
        0.0
    }))
    .unwrap_or(0.0)
}

/// Selecciona el registro de lengüetas: `0` = clarinete (8'), `1` = fagot+clarinete
/// (16'+8'), `2` = musette (3×8'), `3` = registro completo (16'+8'+8−'+8+4').
#[no_mangle]
pub extern "C" fn acordeon_engine_set_register(register: u8) {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        let bank = match register {
            0 => voice::ReedBank::Clarinet,
            1 => voice::ReedBank::BassoonClarinet,
            2 => voice::ReedBank::Musette,
            _ => voice::ReedBank::Master,
        };
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    synth.set_bank(bank);
                }
            }
        }
    }));
}

/// Rellena un buffer PCM monoaural en memoria compartida.
#[no_mangle]
pub extern "C" fn acordeon_engine_process(buffer: *mut f32, length: usize) {
    if buffer.is_null() || length == 0 || (buffer as usize % std::mem::align_of::<f32>() != 0) {
        return;
    }

    let _ = catch_unwind(AssertUnwindSafe(|| {
        if let Some(driver_lock) = DRIVER.get() {
            if let Ok(driver) = driver_lock.lock() {
                if let Ok(mut synth) = driver.synth().lock() {
                    let slice = unsafe { std::slice::from_raw_parts_mut(buffer, length) };
                    synth.process_buffer(slice);
                }
            }
        }
    }));
}

/// Detecta el acorde a partir de notas MIDI y devuelve un puntero CString con JSON serializado.
#[no_mangle]
pub extern "C" fn acordeon_detect_chord_ffi(notes_ptr: *const u8, count: usize) -> *mut c_char {
    let fallback = || CString::new("{}").unwrap().into_raw();

    if notes_ptr.is_null() || count == 0 {
        return fallback();
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let notes = unsafe { std::slice::from_raw_parts(notes_ptr, count) };
        if let Some(detected) = chord_detector::detect_chord_from_notes(notes) {
            match serde_json::to_string(&detected) {
                Ok(json_str) => CString::new(json_str)
                    .unwrap_or_else(|_| CString::new("{}").unwrap())
                    .into_raw(),
                Err(_) => fallback(),
            }
        } else {
            fallback()
        }
    }));

    result.unwrap_or_else(|_| fallback())
}

/// Decodifica y analiza directamente los bytes de un archivo de audio (MP3, WAV, FLAC, OGG, M4A/AAC)
/// usando `symphonia` en Rust nativo, evitando cualquier decodificación simulada en el cliente.
///
/// # Tripla de Hoare:
/// - {P}: `!bytes_ptr.is_null() && length >= 16`.
/// - {Q}: Retorna un JSON válido con `AudioAnalysisReport` o `{"error":"..."}` liberable con `acordeon_free_string`.
#[no_mangle]
pub extern "C" fn acordeon_analyze_encoded_bytes_ffi(
    bytes_ptr: *const u8,
    length: usize,
) -> *mut c_char {
    if bytes_ptr.is_null() || length < 16 {
        return json_c_string_or_error(Err(
            "Puntero nulo o archivo de audio demasiado pequeño (< 16 bytes)".to_string(),
        ));
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let slice = unsafe { std::slice::from_raw_parts(bytes_ptr, length) };
        let res = audio_analysis::analyze_encoded_audio(slice);
        if res.is_ok() {
            let beats = audio_analysis::last_detected_beat_times();
            if !beats.is_empty() {
                if let Some(driver_lock) = DRIVER.get() {
                    if let Ok(driver) = driver_lock.lock() {
                        if let Ok(mut synth) = driver.synth().lock() {
                            synth.set_track_beat_times(beats);
                        }
                    }
                }
            }
        }
        json_c_string_or_error(res)
    }));

    result.unwrap_or_else(|_| {
        json_c_string_or_error(Err(
            "Excepción interna capturada decodificando/analizando archivo de audio".to_string(),
        ))
    })
}

/// Analiza un buffer de audio Float32 ya decodificado y devuelve el reporte completo en JSON.
#[no_mangle]
pub extern "C" fn acordeon_analyze_audio_ffi(
    channel_data_ptr: *const f32,
    length: usize,
    sample_rate: f32,
) -> *mut c_char {
    if channel_data_ptr.is_null()
        || length < 4096
        || (channel_data_ptr as usize % std::mem::align_of::<f32>() != 0)
        || !sample_rate.is_finite()
        || sample_rate <= 0.0
    {
        return json_c_string_or_error(Err(
            "Puntero nulo/desalineado, sample_rate inválido o datos insuficientes (<4096 muestras)"
                .to_string(),
        ));
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let slice = unsafe { std::slice::from_raw_parts(channel_data_ptr, length) };
        let res = audio_analysis::analyze_audio(slice, sample_rate);
        if res.is_ok() {
            let beats = audio_analysis::last_detected_beat_times();
            if !beats.is_empty() {
                if let Some(driver_lock) = DRIVER.get() {
                    if let Ok(driver) = driver_lock.lock() {
                        if let Ok(mut synth) = driver.synth().lock() {
                            synth.set_track_beat_times(beats);
                        }
                    }
                }
            }
        }
        json_c_string_or_error(res)
    }));

    result.unwrap_or_else(|_| {
        json_c_string_or_error(Err(
            "Excepción interna capturada durante el análisis de audio".to_string(),
        ))
    })
}

/// Analiza los acordes sincronizados con compases y pulsos a partir del cromagrama en caché del último archivo cargado.
#[no_mangle]
pub extern "C" fn acordeon_detect_beat_chords_cached_ffi(
    bpm: f32,
    start_offset: f32,
    beats_per_bar: usize,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| {
        json_c_string_or_error(audio_analysis::analyze_beat_chords_cached(
            bpm,
            start_offset,
            beats_per_bar,
        ))
    }));

    result.unwrap_or_else(|_| {
        json_c_string_or_error(Err(
            "Excepción interna capturada durante el recálculo en caché por compás".to_string(),
        ))
    })
}

/// Analiza los acordes sincronizados con compases y pulsos a partir de Float32 PCM.
#[no_mangle]
pub extern "C" fn acordeon_detect_beat_chords_ffi(
    channel_data_ptr: *const f32,
    length: usize,
    sample_rate: f32,
    bpm: f32,
    start_offset: f32,
) -> *mut c_char {
    if channel_data_ptr.is_null()
        || length < 4096
        || (channel_data_ptr as usize % std::mem::align_of::<f32>() != 0)
        || !sample_rate.is_finite()
        || sample_rate <= 0.0
    {
        return json_c_string_or_error(Err(
            "Puntero nulo/desalineado, sample_rate inválido o datos insuficientes (<4096 muestras)"
                .to_string(),
        ));
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let slice = unsafe { std::slice::from_raw_parts(channel_data_ptr, length) };
        json_c_string_or_error(audio_analysis::analyze_beat_chords(
            slice,
            sample_rate,
            bpm,
            start_offset,
        ))
    }));

    result.unwrap_or_else(|_| {
        json_c_string_or_error(Err(
            "Excepción interna capturada durante la detección de acordes por compás".to_string(),
        ))
    })
}

/// Libera la memoria de una cadena asignada por Rust para C ABI.
#[no_mangle]
pub extern "C" fn acordeon_free_string(ptr: *mut c_char) {
    if ptr.is_null() {
        return;
    }
    let _ = catch_unwind(AssertUnwindSafe(|| unsafe {
        drop(CString::from_raw(ptr));
    }));
}

/// Reserva un buffer de floats gestionado por el allocator de Rust.
#[no_mangle]
pub extern "C" fn acordeon_alloc_buffer(len: usize) -> *mut f32 {
    if len == 0 {
        return std::ptr::null_mut();
    }
    let layout = match std::alloc::Layout::array::<f32>(len) {
        Ok(l) => l,
        Err(_) => return std::ptr::null_mut(),
    };
    unsafe { std::alloc::alloc(layout) as *mut f32 }
}

/// Libera un buffer de floats reservado por [`acordeon_alloc_buffer`].
#[no_mangle]
pub extern "C" fn acordeon_free_buffer(ptr: *mut f32, len: usize) {
    if ptr.is_null() || len == 0 {
        return;
    }
    let layout = match std::alloc::Layout::array::<f32>(len) {
        Ok(l) => l,
        Err(_) => return,
    };
    let _ = catch_unwind(AssertUnwindSafe(|| unsafe {
        std::alloc::dealloc(ptr as *mut u8, layout);
    }));
}

/// Reserva un buffer de bytes (`u8`) gestionado por el allocator de Rust (seguro frente al bug de heap de Dart SDK 3.12).
#[no_mangle]
pub extern "C" fn acordeon_alloc_byte_buffer(len: usize) -> *mut u8 {
    if len == 0 {
        return std::ptr::null_mut();
    }
    let layout = match std::alloc::Layout::array::<u8>(len) {
        Ok(l) => l,
        Err(_) => return std::ptr::null_mut(),
    };
    unsafe { std::alloc::alloc(layout) }
}

/// Libera un buffer de bytes reservado por [`acordeon_alloc_byte_buffer`].
#[no_mangle]
pub extern "C" fn acordeon_free_byte_buffer(ptr: *mut u8, len: usize) {
    if ptr.is_null() || len == 0 {
        return;
    }
    let layout = match std::alloc::Layout::array::<u8>(len) {
        Ok(l) => l,
        Err(_) => return,
    };
    let _ = catch_unwind(AssertUnwindSafe(|| unsafe {
        std::alloc::dealloc(ptr, layout);
    }));
}

fn read_optional_c_str(ptr: *const c_char) -> String {
    if ptr.is_null() {
        return String::new();
    }
    unsafe { std::ffi::CStr::from_ptr(ptr).to_string_lossy().into_owned() }
}

/// Exporta a **MusicXML 4.0** la melodía del acordeón y los acordes en el beat del archivo actualmente en caché.
/// - `tuning_offset`: desplazamiento en semitonos respecto a Cinco Letras (`i32::MIN` usa el recomendado automáticamente).
/// - `vocal_suppression`: `0` = Instrumental/Solista (HPSS), `1` = Canción con Voz (HPSS + Mid/Side + bloqueo de lengüeta).
/// Retorna el XML crudo (comienza con `<?xml`) o `{"error":"..."}` ante fallo; liberar con `acordeon_free_string`.
#[no_mangle]
pub extern "C" fn acordeon_export_cached_musicxml_ffi(
    bpm: f32,
    start_offset: f32,
    tuning_offset: i32,
    vocal_suppression: u8,
    title_ptr: *const c_char,
) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| {
        let title = read_optional_c_str(title_ptr);
        let opt_tuning = if tuning_offset == i32::MIN || tuning_offset < -24 || tuning_offset > 24 {
            None
        } else {
            Some(tuning_offset)
        };
        json_c_string_or_error(audio_analysis::export_cached_musicxml(
            bpm,
            start_offset,
            opt_tuning,
            vocal_suppression != 0,
            &title,
        ))
    }));

    result.unwrap_or_else(|_| {
        json_c_string_or_error(Err(
            "Excepción interna capturada al generar partitura MusicXML desde caché".to_string(),
        ))
    })
}

/// Decodifica directamente un contenedor de audio y genera su partitura **MusicXML 4.0** completa en un solo llamado FFI.
#[no_mangle]
pub extern "C" fn acordeon_transcribe_encoded_musicxml_ffi(
    bytes_ptr: *const u8,
    length: usize,
    bpm: f32,
    start_offset: f32,
    tuning_offset: i32,
    vocal_suppression: u8,
    title_ptr: *const c_char,
) -> *mut c_char {
    if bytes_ptr.is_null() || length < 16 {
        return json_c_string_or_error(Err(
            "Puntero nulo o archivo de audio demasiado pequeño (< 16 bytes)".to_string(),
        ));
    }

    let result = catch_unwind(AssertUnwindSafe(|| {
        let slice = unsafe { std::slice::from_raw_parts(bytes_ptr, length) };
        let title = read_optional_c_str(title_ptr);
        let opt_tuning = if tuning_offset == i32::MIN || tuning_offset < -24 || tuning_offset > 24 {
            None
        } else {
            Some(tuning_offset)
        };
        json_c_string_or_error(audio_analysis::transcribe_encoded_to_musicxml(
            slice,
            bpm,
            start_offset,
            opt_tuning,
            vocal_suppression != 0,
            &title,
        ))
    }));

    result.unwrap_or_else(|_| {
        json_c_string_or_error(Err(
            "Excepción interna capturada al transcribir archivo a MusicXML".to_string(),
        ))
    })
}

/// Inicia la captura en tiempo real del micrófono en Windows para detectar notas o acordes de un acordeón real.
#[no_mangle]
pub extern "C" fn acordeon_engine_mic_start() -> bool {
    catch_unwind(AssertUnwindSafe(|| {
        mic_capture::start_mic_capture().is_ok()
    }))
    .unwrap_or(false)
}

/// Detiene la captura del micrófono.
#[no_mangle]
pub extern "C" fn acordeon_engine_mic_stop() {
    let _ = catch_unwind(AssertUnwindSafe(|| {
        mic_capture::stop_mic_capture();
    }));
}

/// Devuelve en JSON el estado actual de detección del micrófono (`active`, `level`, `midi`, `noteName`, `chordSymbol`, `chordName`).
#[no_mangle]
pub extern "C" fn acordeon_engine_mic_poll_json() -> *mut c_char {
    let res = catch_unwind(AssertUnwindSafe(|| {
        let st = mic_capture::poll_mic_detection();
        serde_json::to_string(&st).map_err(|e| format!("Error serializando mic: {}", e))
    }));
    match res {
        Ok(inner) => json_c_string_or_error(inner),
        Err(_) => json_c_string_or_error(Err("Excepción al consultar micrófono".to_string())),
    }
}

/// Guarda el audio PCM crudo grabado desde el micrófono en un archivo WAV en `path_ptr`.
#[no_mangle]
pub extern "C" fn acordeon_engine_mic_save_wav(path_ptr: *const c_char) -> bool {
    if path_ptr.is_null() {
        return false;
    }
    catch_unwind(AssertUnwindSafe(|| {
        let c_str = unsafe { std::ffi::CStr::from_ptr(path_ptr) };
        match c_str.to_str() {
            Ok(path) => mic_capture::save_mic_wav(path).is_ok(),
            Err(_) => false,
        }
    }))
    .unwrap_or(false)
}
