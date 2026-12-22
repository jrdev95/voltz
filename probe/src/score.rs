//! Nota de cada fonte, para ordenar a lista.
//!
//! O que pesa, em ordem:
//! 1. Seeders medidos agora nos trackers (escala logarítmica: de 0 para 10
//!    seeders muda muito; de 500 para 510, nada). Leechers ajudam um pouco,
//!    porque também repassam pedaços.
//! 2. O que a fonte entregou quando foi tocada neste PC (velocidade média);
//!    fonte que já falhou e nunca tocou perde pontos.
//! 3. Sem medição, o número anunciado pelo addon vale pela metade.
//! 4. Tracker lento para responder tira um pouco (sinal de enxame distante).
//! 5. Como tocou de verdade: fonte que travou muito ou demorou para começar
//!    perde pontos — velocidade alta não adianta se o vídeo para.

use crate::{Availability, Record};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Verdict {
    Excellent,
    Good,
    Weak,
    Dead,
    Unknown,
}

impl Verdict {
    pub fn as_str(self) -> &'static str {
        match self {
            Verdict::Excellent => "excelente",
            Verdict::Good => "boa",
            Verdict::Weak => "fraca",
            Verdict::Dead => "sem seeders",
            Verdict::Unknown => "não verificada",
        }
    }
}

/// Nota (maior = melhor) e classificação.
pub fn score(
    measured: Option<&Availability>,
    announced: Option<u32>,
    history: Option<&Record>,
) -> (f64, Verdict) {
    let ln = |x: f64| (1.0 + x).ln();
    let measured = measured.filter(|a| a.trackers_ok > 0);
    let (seeders, leechers, verified) = match measured {
        Some(a) => (a.seeders as f64, a.leechers as f64, true),
        None => match announced {
            Some(n) => (n as f64 * 0.5, 0.0, false),
            None => (0.0, 0.0, false),
        },
    };
    let mut points = ln(seeders) * 10.0 + ln(leechers) * 2.0;

    let speed = history.and_then(|h| h.avg_speed_mibs);
    if let Some(speed) = speed {
        points += ln(speed * 4.0) * 8.0;
    }
    if let Some(h) = history {
        if h.sessions == 0 {
            points -= 8.0 * h.failures.min(3) as f64;
        }
    }
    let stall_ratio = history.and_then(Record::stall_ratio);
    if let Some(ratio) = stall_ratio {
        // 1% do tempo travado custa 2 pontos, até 20.
        points -= (ratio * 200.0).min(20.0);
    }
    if let Some(ttff) = history.and_then(|h| h.ttff_ms) {
        // Cada 5 s de espera para começar custa 1 ponto, até 4.
        points -= (ttff as f64 / 5000.0).min(4.0);
    }
    if let Some(lat) = measured.and_then(|a| a.best_latency) {
        points -= (lat.as_secs_f64()).min(2.0);
    }

    let verdict = if !verified && measured.is_none() && speed.is_none() {
        Verdict::Unknown
    } else if verified && seeders == 0.0 && leechers == 0.0 && speed.is_none() {
        Verdict::Dead
    } else if seeders >= 30.0 || speed.is_some_and(|s| s >= 3.0) {
        Verdict::Excellent
    } else if seeders >= 5.0 || speed.is_some_and(|s| s >= 1.0) {
        Verdict::Good
    } else {
        Verdict::Weak
    };
    // Travou mais de 5% do tempo: cai um nível, por melhor que pareça no papel.
    let verdict = match (verdict, stall_ratio) {
        (Verdict::Excellent, Some(r)) if r > 0.05 => Verdict::Good,
        (Verdict::Good, Some(r)) if r > 0.05 => Verdict::Weak,
        (v, _) => v,
    };
    (points, verdict)
}

/// Seeders que o addon escreveu no texto do stream ("👤 43", "Seeders: 43").
pub fn announced_seeders(text: &str) -> Option<u32> {
    let after = text
        .find('👤')
        .map(|i| &text[i + '👤'.len_utf8()..])
        .or_else(|| {
            // to_ascii_lowercase mantém as posições em bytes iguais às do original.
            let lower = text.to_ascii_lowercase();
            ["seeders:", "seeds:"]
                .iter()
                .find_map(|k| lower.find(k).map(|i| i + k.len()))
                .and_then(|i| text.get(i..))
        })?;
    let digits: String = after
        .trim_start()
        .chars()
        .take_while(|c| c.is_ascii_digit() || *c == '.' || *c == ',')
        .filter(char::is_ascii_digit)
        .collect();
    digits.parse().ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    fn avail(seeders: u32, leechers: u32) -> Availability {
        Availability {
            seeders,
            leechers,
            trackers_known: 1,
            trackers_ok: 3,
            best_latency: Some(Duration::from_millis(200)),
        }
    }

    #[test]
    fn medido_vence_anunciado() {
        // Addon diz 500, mas os trackers só acham 3: perde para um de 40 medidos.
        let inflado = score(Some(&avail(3, 1)), Some(500), None);
        let real = score(Some(&avail(40, 10)), Some(20), None);
        assert!(real.0 > inflado.0);
        assert_eq!(real.1, Verdict::Excellent);
        assert_eq!(inflado.1, Verdict::Weak);
    }

    #[test]
    fn historico_de_velocidade_pesa() {
        let rapido = Record {
            sessions: 2,
            avg_speed_mibs: Some(6.0),
            ..Record::default()
        };
        let com_hist = score(Some(&avail(8, 2)), None, Some(&rapido));
        let sem_hist = score(Some(&avail(15, 2)), None, None);
        assert!(com_hist.0 > sem_hist.0);
        assert_eq!(com_hist.1, Verdict::Excellent);
    }

    #[test]
    fn travamento_derruba_nota_e_nivel() {
        let liso = Record {
            sessions: 1,
            avg_speed_mibs: Some(5.0),
            watched_ms: 600_000,
            ..Record::default()
        };
        let travado = Record {
            stall_ms: 60_000,
            stalls: 12,
            ..liso
        };
        let a = score(Some(&avail(50, 5)), None, Some(&liso));
        let b = score(Some(&avail(50, 5)), None, Some(&travado));
        assert!(a.0 > b.0 + 10.0);
        assert_eq!(a.1, Verdict::Excellent);
        assert_eq!(b.1, Verdict::Good);
    }

    #[test]
    fn falhou_e_nunca_tocou_cai() {
        let falha = Record {
            failures: 2,
            ..Record::default()
        };
        assert!(
            score(Some(&avail(10, 0)), None, Some(&falha)).0
                < score(Some(&avail(10, 0)), None, None).0
        );
    }

    #[test]
    fn classificacoes() {
        assert_eq!(score(None, None, None).1, Verdict::Unknown);
        assert_eq!(score(None, Some(100), None).1, Verdict::Unknown);
        assert_eq!(score(Some(&avail(0, 0)), Some(100), None).1, Verdict::Dead);
        assert_eq!(score(Some(&avail(6, 0)), None, None).1, Verdict::Good);
        // Sem resposta de tracker nenhum: trata como não medido.
        let none = Availability::default();
        assert_eq!(score(Some(&none), None, None).1, Verdict::Unknown);
    }

    #[test]
    fn le_seeders_do_texto() {
        assert_eq!(
            announced_seeders("Torrentio 1080p\n👤 43 💾 1.77 GB ⚙️ BluDV"),
            Some(43)
        );
        assert_eq!(announced_seeders("👤 1,234 💾"), Some(1234));
        assert_eq!(announced_seeders("Seeders: 12 | 2 GB"), Some(12));
        assert_eq!(announced_seeders("sem números"), None);
    }
}
