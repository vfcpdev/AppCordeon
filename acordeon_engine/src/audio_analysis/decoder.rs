use std::io::Cursor;
use symphonia::core::audio::SampleBuffer;
use symphonia::core::codecs::{DecoderOptions, CODEC_TYPE_NULL};
use symphonia::core::errors::Error as SymphoniaError;
use symphonia::core::formats::FormatOptions;
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;
use symphonia::core::probe::Hint;

/// Audio PCM monoaural decodificado junto con su frecuencia de muestreo real.
#[derive(Debug, Clone)]
pub struct DecodedMonoAudio {
    pub samples: Vec<f32>,
    pub sample_rate: f32,
    pub channels: usize,
}

/// Decodifica bytes de un contenedor de audio (MP3, WAV 8/16/24/32-bit, FLAC, OGG/Vorbis, M4A/AAC)
/// a PCM Float32 monoaural limpio y con su `sample_rate` exacto.
///
/// # Tripla de Hoare:
/// - {P}: `encoded_bytes` no vacío y corresponde a un flujo de audio válido.
/// - {Q}: Retorna `Ok(DecodedMonoAudio)` con `samples` finitos en mono y `sample_rate > 0.0`,
///        o `Err(mensaje)` descriptivo sin pánicos.
pub fn decode_audio_bytes(encoded_bytes: &[u8]) -> Result<DecodedMonoAudio, String> {
    if encoded_bytes.len() < 16 {
        return Err("El archivo de audio está vacío o truncado (< 16 bytes).".to_string());
    }

    let cursor = Cursor::new(encoded_bytes.to_vec());
    let mss = MediaSourceStream::new(Box::new(cursor), Default::default());

    let hint = Hint::new();
    let format_opts = FormatOptions {
        enable_gapless: true,
        ..Default::default()
    };
    let metadata_opts = MetadataOptions::default();

    let probed = symphonia::default::get_probe()
        .format(&hint, mss, &format_opts, &metadata_opts)
        .map_err(|e| format!("Formato de audio no reconocido o corrupto: {}", e))?;

    let mut format = probed.format;

    let track = format
        .tracks()
        .iter()
        .find(|t| t.codec_params.codec != CODEC_TYPE_NULL)
        .ok_or_else(|| "No se encontró ninguna pista de audio decodificable.".to_string())?;

    let track_id = track.id;
    let mut sample_rate = track.codec_params.sample_rate.unwrap_or(0) as f32;
    let mut detected_channels = track
        .codec_params
        .channels
        .map(|c| c.count())
        .unwrap_or(1)
        .max(1);

    let decoder_opts = DecoderOptions::default();
    let mut decoder = symphonia::default::get_codecs()
        .make(&track.codec_params, &decoder_opts)
        .map_err(|e| format!("Códec de audio no soportado: {}", e))?;

    let mut mono_samples: Vec<f32> = Vec::new();
    let mut sample_buf: Option<SampleBuffer<f32>> = None;

    loop {
        let packet = match format.next_packet() {
            Ok(p) => p,
            Err(SymphoniaError::IoError(ref err))
                if err.kind() == std::io::ErrorKind::UnexpectedEof =>
            {
                break;
            }
            Err(SymphoniaError::ResetRequired) => {
                decoder.reset();
                continue;
            }
            Err(_) => break,
        };

        if packet.track_id() != track_id {
            continue;
        }

        match decoder.decode(&packet) {
            Ok(audio_buf) => {
                let spec = *audio_buf.spec();
                if sample_rate <= 0.0 && spec.rate > 0 {
                    sample_rate = spec.rate as f32;
                }
                let ch_count = spec.channels.count().max(1);
                detected_channels = ch_count;

                let capacity = audio_buf.capacity() as u64;
                let need_realloc = match &sample_buf {
                    Some(buf) => buf.capacity() < (capacity as usize) * ch_count,
                    None => true,
                };
                if need_realloc {
                    sample_buf = Some(SampleBuffer::<f32>::new(capacity, spec));
                }

                if let Some(ref mut buf) = sample_buf {
                    buf.copy_interleaved_ref(audio_buf);
                    let interleaved = buf.samples();

                    if ch_count == 1 {
                        mono_samples.reserve(interleaved.len());
                        for &s in interleaved {
                            mono_samples.push(if s.is_finite() { s } else { 0.0 });
                        }
                    } else {
                        let frames = interleaved.len() / ch_count;
                        let inv_ch = 1.0 / (ch_count as f32);
                        mono_samples.reserve(frames);
                        for frame in interleaved.chunks_exact(ch_count) {
                            let mut sum = 0.0f32;
                            for &s in frame {
                                if s.is_finite() {
                                    sum += s;
                                }
                            }
                            mono_samples.push(sum * inv_ch);
                        }
                    }
                }
            }
            Err(SymphoniaError::DecodeError(_)) => {
                // Ignorar tramas corruptas aisladas (p. ej. tags basura en MP3)
                continue;
            }
            Err(SymphoniaError::ResetRequired) => {
                decoder.reset();
                continue;
            }
            Err(_) => break,
        }
    }

    if sample_rate <= 0.0 || !sample_rate.is_finite() {
        return Err("Frecuencia de muestreo inválida en el archivo de audio.".to_string());
    }

    if mono_samples.len() < 4096 {
        return Err(format!(
            "Audio decodificado insuficiente ({} muestras, mínimo 4096).",
            mono_samples.len()
        ));
    }

    Ok(DecodedMonoAudio {
        samples: mono_samples,
        sample_rate,
        channels: detected_channels,
    })
}
