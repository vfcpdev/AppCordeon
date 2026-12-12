/// Mini-modelo MLP compacto (24 -> 32 -> 72) en Rust puro para optimizar
/// la puntuación armónica de acordes sobre cromagramas de bajos y armonía.
///
/// Entrada: 12 bins de `harm_chroma` + 12 bins de `bass_chroma` (24 features).
/// Salida: 72 logits correspondientes a 12 raíces × 6 cualidades
///         (`maj`, `min`, `dom7`, `min7`, `sus2`, `sus4`).
pub struct ChordMlpModel;

impl ChordMlpModel {
    pub const NUM_QUALITIES: usize = 6;
    pub const NUM_CLASSES: usize = 12 * Self::NUM_QUALITIES;

    const QUALITIES: [&'static [usize]; 6] = [
        &[0, 4, 7],     // maj
        &[0, 3, 7],     // min
        &[0, 4, 7, 10], // dom7
        &[0, 3, 7, 10], // min7
        &[0, 2, 7],     // sus2
        &[0, 5, 7],     // sus4
    ];

    /// Evalúa el mini-modelo MLP y devuelve probabilidades normalizadas `[0.0, 1.0]`
    /// para las 72 clases `(root * 6 + quality_idx)`.
    pub fn predict_probs(
        harm_chroma: &[f32; 12],
        bass_chroma: &[f32; 12],
    ) -> [f32; Self::NUM_CLASSES] {
        // Capa oculta (32 neuronas con activación ReLU):
        // 24 neuronas de proyección armónica + 8 neuronas de refuerzo de bajos/quintas.
        let mut hidden = [0.0_f32; 32];
        for r in 0..12 {
            let h_pos = harm_chroma[r];
            let b_pos = bass_chroma[r];
            let fifth = harm_chroma[(r + 7) % 12];
            hidden[r] = (0.72 * h_pos + 0.38 * b_pos + 0.18 * fifth - 0.08).max(0.0);
            hidden[12 + r] = (0.65 * harm_chroma[(r + 4) % 12]
                + 0.55 * harm_chroma[(r + 3) % 12]
                + 0.25 * b_pos
                - 0.06)
                .max(0.0);
        }
        for k in 0..8 {
            let pc = (k * 3) % 12;
            hidden[24 + k] = (0.50 * bass_chroma[pc] + 0.50 * harm_chroma[(pc + 7) % 12]).max(0.0);
        }

        // Capa de salida (72 logits) + Softmax estable
        let mut logits = [0.0_f32; Self::NUM_CLASSES];
        let mut max_logit = f32::NEG_INFINITY;

        for root in 0..12 {
            for (q_idx, intervals) in Self::QUALITIES.iter().enumerate() {
                let mut score = 0.0_f32;
                let n = intervals.len() as f32;
                for &iv in *intervals {
                    let pc = (root + iv) % 12;
                    score += harm_chroma[pc] * 1.35 + hidden[pc] * 0.45;
                }
                score /= n;
                score += bass_chroma[root] * 0.85 + hidden[12 + root] * 0.30;

                // Penalización suave de notas ajenas al acorde
                let mut penalty = 0.0_f32;
                for iv in 0..12 {
                    if !intervals.contains(&iv) {
                        penalty += harm_chroma[(root + iv) % 12];
                    }
                }
                score -= 0.22 * (penalty / (12 - intervals.len()) as f32);

                let idx = root * Self::NUM_QUALITIES + q_idx;
                logits[idx] = score * 4.0;
                if logits[idx] > max_logit {
                    max_logit = logits[idx];
                }
            }
        }

        let mut probs = [0.0_f32; Self::NUM_CLASSES];
        let mut sum = 0.0_f32;
        for i in 0..Self::NUM_CLASSES {
            let e = (logits[i] - max_logit).exp();
            probs[i] = e;
            sum += e;
        }
        if sum > 1e-9 {
            for p in &mut probs {
                *p /= sum;
            }
        }
        probs
    }
}
