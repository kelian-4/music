use ebur128::{EbuR128, Mode};
use std::ffi::{c_char, CString};

const EDGE_BELOW_REFERENCE_DB: f64 = 35.0;
const EDGE_PEAK_CEILING: f32 = 0.031_622_8;
const MIN_EDGE_SECONDS: f64 = 1.0;
const MIN_GAP_SECONDS: f64 = 2.0;

pub struct Analyzer {
    meter: EbuR128,
    rate: u32,
    size: usize,
    levels: Vec<(f64, f32)>,
    squares: [f64; 2],
    peak: f32,
    filled: usize,
    frames: usize,
}

impl Analyzer {
    pub fn new(rate: u32) -> Option<Self> {
        let meter = EbuR128::new(2, rate, Mode::I | Mode::TRUE_PEAK | Mode::HISTOGRAM).ok()?;
        Some(Self {
            meter,
            rate,
            size: (rate as usize / 100).max(1),
            levels: Vec::new(),
            squares: [0.0; 2],
            peak: 0.0,
            filled: 0,
            frames: 0,
        })
    }

    fn close_window(&mut self) {
        if self.filled == 0 {
            return;
        }
        let rms = self
            .squares
            .iter()
            .map(|sum| (sum / self.filled as f64).sqrt())
            .fold(0.0, f64::max);
        self.levels.push((rms, self.peak));
        self.squares = [0.0; 2];
        self.peak = 0.0;
        self.filled = 0;
    }

    pub fn push(&mut self, interleaved: &[f32]) {
        let _ = self.meter.add_frames_f32(interleaved);
        for frame in interleaved.chunks_exact(2) {
            for (channel, &s) in frame.iter().enumerate() {
                self.squares[channel] += (s as f64) * (s as f64);
                self.peak = self.peak.max(s.abs());
            }
            self.filled += 1;
            self.frames += 1;
            if self.filled == self.size {
                self.close_window();
            }
        }
    }

    pub fn finish(mut self) -> String {
        self.close_window();
        let duration = self.frames as f64 / self.rate as f64;
        let window = self.size as f64 / self.rate as f64;
        let lufs = self.meter.loudness_global().ok().filter(|v| v.is_finite());
        let peak = self
            .meter
            .true_peak(0)
            .ok()
            .zip(self.meter.true_peak(1).ok())
            .map(|(a, b)| a.max(b))
            .filter(|v| *v > 0.0)
            .map(|v| 20.0 * v.log10());

        let mut sorted: Vec<f64> = self.levels.iter().map(|l| l.0).collect();
        sorted.sort_by(|a, b| a.total_cmp(b));
        let reference = sorted
            .get(((sorted.len().saturating_sub(1)) as f64 * 0.9).round() as usize)
            .copied()
            .unwrap_or(0.0);
        let threshold = reference * 10.0f64.powf(-EDGE_BELOW_REFERENCE_DB / 20.0);
        let quiet: Vec<bool> = self
            .levels
            .iter()
            .map(|l| l.0 < threshold && l.1 < EDGE_PEAK_CEILING)
            .collect();

        let head = quiet.iter().take_while(|q| **q).count();
        let all_quiet = head == quiet.len();
        let tail = quiet.iter().rev().take_while(|q| **q).count();
        let min_edge = (MIN_EDGE_SECONDS / window).round() as usize;
        let mut start = 0.0;
        let mut end = duration;
        let mut silences: Vec<(f64, f64)> = Vec::new();
        if !all_quiet {
            if head >= min_edge {
                start = (head as f64 * window - 0.1).max(0.0);
            }
            let last = quiet.len() - tail;
            if tail >= min_edge && duration - last as f64 * window >= 0.35 {
                end = (last as f64 * window + 0.1).min(duration);
            }
            let min_gap = (MIN_GAP_SECONDS / window).round() as usize;
            let mut run = 0usize;
            for (index, value) in quiet.iter().enumerate().take(last).skip(head) {
                if *value {
                    run += 1;
                    continue;
                }
                if run >= min_gap {
                    let from = (index - run) as f64 * window + 0.25;
                    let to = index as f64 * window - 0.25;
                    silences.push((from, to));
                }
                run = 0;
            }
        }
        serde_json::json!({
            "duration": duration,
            "lufs": lufs,
            "peak": peak,
            "start": start,
            "end": end,
            "silences": silences.iter().map(|s| vec![s.0, s.1]).collect::<Vec<_>>(),
        })
        .to_string()
    }
}

#[no_mangle]
pub extern "C" fn amber_analysis_new(rate: u32) -> *mut Analyzer {
    Analyzer::new(rate).map_or(std::ptr::null_mut(), |a| Box::into_raw(Box::new(a)))
}

#[no_mangle]
pub unsafe extern "C" fn amber_analysis_push(handle: *mut Analyzer, interleaved: *const f32, frames: usize) {
    if handle.is_null() || interleaved.is_null() {
        return;
    }
    (*handle).push(std::slice::from_raw_parts(interleaved, frames * 2));
}

#[no_mangle]
pub unsafe extern "C" fn amber_analysis_finish(handle: *mut Analyzer) -> *mut c_char {
    if handle.is_null() {
        return std::ptr::null_mut();
    }
    let result = Box::from_raw(handle).finish();
    CString::new(result).map_or(std::ptr::null_mut(), CString::into_raw)
}

#[no_mangle]
pub unsafe extern "C" fn amber_analysis_free(text: *mut c_char) {
    if !text.is_null() {
        drop(CString::from_raw(text));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_edges_gap_and_loudness() {
        let rate = 48_000u32;
        let tone = |seconds: f64| -> Vec<f32> {
            (0..(rate as f64 * seconds) as usize)
                .flat_map(|i| {
                    let s = 10f32.powf(-23.0 / 20.0)
                        * (2.0 * std::f32::consts::PI * 1000.0 * i as f32 / rate as f32).sin();
                    [s, s]
                })
                .collect()
        };
        let silence = |seconds: f64| vec![0.0f32; (rate as f64 * seconds) as usize * 2];
        let mut analyzer = Analyzer::new(rate).unwrap();
        for part in [silence(2.0), tone(5.0), silence(4.0), tone(5.0), silence(3.0)] {
            analyzer.push(&part);
        }
        let value: serde_json::Value = serde_json::from_str(&analyzer.finish()).unwrap();
        assert!((value["start"].as_f64().unwrap() - 1.9).abs() < 0.05, "{value}");
        assert!((value["end"].as_f64().unwrap() - 16.1).abs() < 0.05, "{value}");
        assert_eq!(value["silences"].as_array().unwrap().len(), 1, "{value}");
        assert!((value["lufs"].as_f64().unwrap() + 23.0).abs() < 0.3, "{value}");
    }
}
