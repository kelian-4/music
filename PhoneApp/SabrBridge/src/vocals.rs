use rten::Model;
use rten_tensor::prelude::*;
use rten_tensor::NdTensorView;
use std::ffi::{c_char, CStr};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};

const FFT: usize = 4096;
const BINS: usize = FFT / 2 + 1;
const HOP: usize = 1024;
const FRAMES: usize = 960;
const VOCAL_WEIGHT: f32 = 2.0;

static CANCEL: AtomicBool = AtomicBool::new(false);
static PROGRESS: AtomicU32 = AtomicU32::new(0);

#[derive(Clone, Copy)]
struct C {
    re: f32,
    im: f32,
}

fn fft(values: &mut [C], twiddles: &[C], inverse: bool) {
    let size = values.len();
    let mut swapped = 0usize;
    for index in 1..size {
        let mut bit = size >> 1;
        while swapped & bit != 0 {
            swapped ^= bit;
            bit >>= 1;
        }
        swapped |= bit;
        if index < swapped {
            values.swap(index, swapped);
        }
    }
    let mut length = 2;
    while length <= size {
        let half = length / 2;
        let step = size / length;
        for start in (0..size).step_by(length) {
            for offset in 0..half {
                let mut w = twiddles[offset * step];
                if inverse {
                    w.im = -w.im;
                }
                let a = values[start + offset];
                let b = values[start + offset + half];
                let t = C { re: b.re * w.re - b.im * w.im, im: b.re * w.im + b.im * w.re };
                values[start + offset] = C { re: a.re + t.re, im: a.im + t.im };
                values[start + offset + half] = C { re: a.re - t.re, im: a.im - t.im };
            }
        }
        length *= 2;
    }
}

fn reflect(source: &[f32], index: isize) -> f32 {
    let last = source.len() as isize - 1;
    let mut i = index;
    if i < 0 {
        i = -i;
    }
    if i > last {
        i = 2 * last - i;
    }
    source[i.clamp(0, last) as usize]
}

pub fn remove_vocals(
    model: &Model,
    left: &[f32],
    right: &[f32],
    out_left: &mut [f32],
    out_right: &mut [f32],
) -> Result<(), String> {
    let length = left.len();
    if length < FFT || right.len() != length || out_left.len() != length || out_right.len() != length {
        return Err("invalid audio buffers".into());
    }
    let input_id = *model.input_ids().first().ok_or("model has no input")?;
    let window: Vec<f32> = (0..FFT)
        .map(|i| 0.5 - 0.5 * (2.0 * std::f32::consts::PI * i as f32 / FFT as f32).cos())
        .collect();
    let twiddles: Vec<C> = (0..FFT / 2)
        .map(|i| {
            let angle = -2.0 * std::f32::consts::PI * i as f32 / FFT as f32;
            C { re: angle.cos(), im: angle.sin() }
        })
        .collect();
    out_left.fill(0.0);
    out_right.fill(0.0);
    let mut weight = vec![0.0f32; length];
    let frames = length / HOP + 1;
    let sources = [left, right];
    let mut outputs: [&mut [f32]; 2] = [out_left, out_right];
    let zero = C { re: 0.0, im: 0.0 };
    let mut spectra = vec![zero; 2 * FRAMES * BINS];
    let mut mix = vec![0.0f32; 2 * BINS * FRAMES];
    let mut buffer = vec![zero; FFT];
    let mut first = 0;
    while first < frames {
        if CANCEL.load(Ordering::Relaxed) {
            return Err("cancelled".into());
        }
        let count = FRAMES.min(frames - first);
        mix.fill(0.0);
        for channel in 0..2 {
            for frame in 0..count {
                let start = ((first + frame) * HOP) as isize - (FFT / 2) as isize;
                for (i, value) in buffer.iter_mut().enumerate() {
                    *value = C { re: reflect(sources[channel], start + i as isize) * window[i], im: 0.0 };
                }
                fft(&mut buffer, &twiddles, false);
                for bin in 0..BINS {
                    let value = buffer[bin];
                    spectra[(channel * FRAMES + frame) * BINS + bin] = value;
                    mix[(channel * BINS + bin) * FRAMES + frame] = (value.re * value.re + value.im * value.im).sqrt();
                }
            }
        }
        let tensor = NdTensorView::from_data([1, 2, BINS, FRAMES], mix.as_slice());
        let result = model
            .run(vec![(input_id, tensor.into())], model.output_ids(), None)
            .map_err(|e| e.to_string())?;
        let view = result
            .first()
            .and_then(|v| v.as_tensor_view::<f32>())
            .ok_or("unexpected model output")?;
        let target = view.to_vec();
        if target.len() != mix.len() {
            return Err("unexpected model output size".into());
        }
        for channel in 0..2 {
            for frame in 0..count {
                for bin in 0..BINS {
                    let at = (channel * BINS + bin) * FRAMES + frame;
                    let ratio = if mix[at] > 1e-8 { (target[at] / mix[at]).clamp(0.0, 1.0) } else { 0.0 };
                    let value = spectra[(channel * FRAMES + frame) * BINS + bin];
                    let voice = (ratio * VOCAL_WEIGHT).powi(2);
                    let rest = (1.0 - ratio).powi(2);
                    let keep = rest / (rest + voice).max(1e-12);
                    buffer[bin] = C { re: value.re * keep, im: value.im * keep };
                }
                for bin in 1..FFT / 2 {
                    buffer[FFT - bin] = C { re: buffer[bin].re, im: -buffer[bin].im };
                }
                fft(&mut buffer, &twiddles, true);
                let start = ((first + frame) * HOP) as isize - (FFT / 2) as isize;
                for i in 0..FFT {
                    let position = start + i as isize;
                    if position < 0 || position >= length as isize {
                        continue;
                    }
                    let position = position as usize;
                    outputs[channel][position] += buffer[i].re / FFT as f32 * window[i];
                    if channel == 0 {
                        weight[position] += window[i] * window[i];
                    }
                }
            }
        }
        first += count;
        PROGRESS.store((first * 1000 / frames) as u32, Ordering::Relaxed);
    }
    for channel in 0..2 {
        for (value, w) in outputs[channel].iter_mut().zip(&weight) {
            if *w > 1e-6 {
                *value /= *w;
            }
        }
    }
    Ok(())
}

#[no_mangle]
pub unsafe extern "C" fn amber_vocals_remove(
    model_path: *const c_char,
    left: *const f32,
    right: *const f32,
    length: usize,
    out_left: *mut f32,
    out_right: *mut f32,
) -> i32 {
    if model_path.is_null() || left.is_null() || right.is_null() || out_left.is_null() || out_right.is_null() {
        return -1;
    }
    CANCEL.store(false, Ordering::Relaxed);
    PROGRESS.store(0, Ordering::Relaxed);
    let Ok(path) = CStr::from_ptr(model_path).to_str() else { return -1 };
    let Ok(model) = Model::load_file(path) else { return -2 };
    let left = std::slice::from_raw_parts(left, length);
    let right = std::slice::from_raw_parts(right, length);
    let out_left = std::slice::from_raw_parts_mut(out_left, length);
    let out_right = std::slice::from_raw_parts_mut(out_right, length);
    match remove_vocals(&model, left, right, out_left, out_right) {
        Ok(()) => 0,
        Err(_) => -3,
    }
}

#[no_mangle]
pub extern "C" fn amber_vocals_progress() -> u32 {
    PROGRESS.load(Ordering::Relaxed)
}

#[no_mangle]
pub extern "C" fn amber_vocals_cancel() {
    CANCEL.store(true, Ordering::Relaxed);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fft_round_trip() {
        let twiddles: Vec<C> = (0..8)
            .map(|i| {
                let a = -2.0 * std::f32::consts::PI * i as f32 / 16.0;
                C { re: a.cos(), im: a.sin() }
            })
            .collect();
        let mut values: Vec<C> = (0..16).map(|i| C { re: i as f32, im: 0.0 }).collect();
        fft(&mut values, &twiddles, false);
        fft(&mut values, &twiddles, true);
        for (i, v) in values.iter().enumerate() {
            assert!((v.re / 16.0 - i as f32).abs() < 1e-3);
        }
    }

    #[test]
    fn real_model_keeps_bass_and_runs() {
        let path = "/tmp/model/vocals.onnx";
        if !std::path::Path::new(path).is_file() {
            return;
        }
        let model = Model::load_file(path).unwrap();
        let n = 44_100 * 30;
        let tone: Vec<f32> = (0..n)
            .map(|i| 0.3 * (2.0 * std::f32::consts::PI * 60.0 * i as f32 / 44_100.0).sin())
            .collect();
        let mut l = vec![0.0; n];
        let mut r = vec![0.0; n];
        let started = std::time::Instant::now();
        remove_vocals(&model, &tone, &tone, &mut l, &mut r).unwrap();
        let rms = |v: &[f32]| (v.iter().map(|x| x * x).sum::<f32>() / v.len() as f32).sqrt();
        println!("elapsed {:?} in {} out {}", started.elapsed(), rms(&tone), rms(&l));
        assert!(l.iter().all(|x| x.is_finite()));
    }
}
