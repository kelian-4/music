use native_core::phone::{plan_pair, PhonePlan, PhoneSound};
use std::ffi::{c_char, CStr};

unsafe fn text<'a>(value: *const c_char) -> &'a str {
    if value.is_null() {
        return "";
    }
    CStr::from_ptr(value).to_str().unwrap_or("")
}

#[no_mangle]
pub unsafe extern "C" fn amber_mix_configure(beat: *const c_char, vocals: *const c_char) -> bool {
    native_core::configure_analyzer(text(beat).to_string(), text(vocals).to_string())
}

#[no_mangle]
pub unsafe extern "C" fn amber_mix_plan(
    outgoing: *const c_char,
    incoming: *const c_char,
    outgoing_text: *const c_char,
    incoming_text: *const c_char,
    album_sequential: bool,
    outgoing_seconds: f64,
    incoming_seconds: f64,
    allow_effects: bool,
    performance: u32,
    phrase_bars: u32,
) -> *mut PhonePlan {
    let plan = plan_pair(
        text(outgoing),
        text(incoming),
        text(outgoing_text),
        text(incoming_text),
        album_sequential,
        outgoing_seconds,
        incoming_seconds,
        allow_effects,
        performance,
        phrase_bars,
    );
    Box::into_raw(Box::new(plan))
}

#[no_mangle]
pub unsafe extern "C" fn amber_mix_info(plan: *const PhonePlan, out: *mut f64) {
    if plan.is_null() || out.is_null() {
        return;
    }
    let plan = &*plan;
    let values = [
        plan.fade_seconds,
        plan.cue_seconds,
        plan.end_seconds,
        plan.playback_rate,
        plan.glide_seconds,
        plan.bridge_seconds,
        if plan.has_effect { 1.0 } else { 0.0 },
    ];
    std::ptr::copy_nonoverlapping(values.as_ptr(), out, values.len());
}

#[no_mangle]
pub unsafe extern "C" fn amber_mix_frame(
    plan: *const PhonePlan,
    progress: f64,
    fade_seconds: f64,
    out: *mut f32,
) {
    if plan.is_null() || out.is_null() {
        return;
    }
    let values = (*plan).frame(progress, fade_seconds);
    std::ptr::copy_nonoverlapping(values.as_ptr(), out, values.len());
}

#[no_mangle]
pub unsafe extern "C" fn amber_mix_render_tail(
    plan: *const PhonePlan,
    outgoing: *const c_char,
    blend_start_seconds: f64,
    output: *const c_char,
) -> bool {
    !plan.is_null() && (*plan).render_tail(text(outgoing), blend_start_seconds, text(output))
}

#[no_mangle]
pub unsafe extern "C" fn amber_mix_free(plan: *mut PhonePlan) {
    if !plan.is_null() {
        drop(Box::from_raw(plan));
    }
}

#[no_mangle]
pub unsafe extern "C" fn amber_mix_rank(
    current: *const c_char,
    candidates: *const c_char,
    current_text: *const c_char,
    candidate_texts: *const c_char,
    crossfade_seconds: f64,
    out: *mut u32,
    capacity: usize,
) -> usize {
    let lines = |value: *const c_char| -> Vec<String> {
        unsafe { text(value) }.split('\n').map(str::to_string).collect()
    };
    let order = native_core::phone::rank(
        text(current),
        lines(candidates),
        text(current_text),
        lines(candidate_texts),
        crossfade_seconds,
    );
    let count = order.len().min(capacity);
    if !out.is_null() {
        std::ptr::copy_nonoverlapping(order.as_ptr(), out, count);
    }
    count
}

#[no_mangle]
pub extern "C" fn amber_sound_new(rate: u32) -> *mut PhoneSound {
    Box::into_raw(Box::new(PhoneSound::new(rate)))
}

#[no_mangle]
pub unsafe extern "C" fn amber_sound_set(
    sound: *mut PhoneSound,
    enhanced: bool,
    preset: u32,
    wet: f32,
    trims: *const f32,
    spatial: bool,
) {
    if sound.is_null() || trims.is_null() {
        return;
    }
    (*sound).set(enhanced, preset, wet, std::slice::from_raw_parts(trims, 8), spatial);
}

#[no_mangle]
pub unsafe extern "C" fn amber_sound_head(sound: *mut PhoneSound, yaw: f32) {
    if !sound.is_null() {
        (*sound).set_head_yaw(yaw);
    }
}

#[no_mangle]
pub unsafe extern "C" fn amber_sound_flush(sound: *mut PhoneSound) {
    if !sound.is_null() {
        (*sound).flush();
    }
}

#[no_mangle]
pub unsafe extern "C" fn amber_sound_process(
    sound: *mut PhoneSound,
    left: *mut f32,
    right: *mut f32,
    frames: usize,
) {
    if sound.is_null() || left.is_null() || right.is_null() || left == right {
        return;
    }
    (*sound).process(
        std::slice::from_raw_parts_mut(left, frames),
        std::slice::from_raw_parts_mut(right, frames),
    );
}

#[no_mangle]
pub unsafe extern "C" fn amber_sound_free(sound: *mut PhoneSound) {
    if !sound.is_null() {
        drop(Box::from_raw(sound));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    fn wav(path: &std::path::Path, seconds: u32, bpm: f64) {
        let rate = 44_100u32;
        let frames = rate * seconds;
        let beat = (rate as f64 * 60.0 / bpm) as u32;
        let mut data = Vec::with_capacity(frames as usize * 4);
        for i in 0..frames {
            let inside = i % beat;
            let kick = (-(inside as f64) / 2000.0).exp() * (inside as f64 * 0.012).sin();
            let pad = 0.1 * (i as f64 * 0.0627).sin();
            let sample = (((kick * 0.6 + pad) * 20_000.0) as i16).to_le_bytes();
            data.extend_from_slice(&sample);
            data.extend_from_slice(&sample);
        }
        let mut file = Vec::new();
        file.extend_from_slice(b"RIFF");
        file.extend_from_slice(&(36 + data.len() as u32).to_le_bytes());
        file.extend_from_slice(b"WAVEfmt ");
        file.extend_from_slice(&16u32.to_le_bytes());
        file.extend_from_slice(&1u16.to_le_bytes());
        file.extend_from_slice(&2u16.to_le_bytes());
        file.extend_from_slice(&rate.to_le_bytes());
        file.extend_from_slice(&(rate * 4).to_le_bytes());
        file.extend_from_slice(&4u16.to_le_bytes());
        file.extend_from_slice(&16u16.to_le_bytes());
        file.extend_from_slice(b"data");
        file.extend_from_slice(&(data.len() as u32).to_le_bytes());
        file.extend_from_slice(&data);
        std::fs::write(path, file).unwrap();
    }

    #[test]
    fn plans_two_local_files() {
        let folder = std::env::temp_dir();
        let first = folder.join("amber_mix_a.wav");
        let second = folder.join("amber_mix_b.wav");
        wav(&first, 120, 120.0);
        wav(&second, 120, 122.0);
        let a = CString::new(first.to_str().unwrap()).unwrap();
        let b = CString::new(second.to_str().unwrap()).unwrap();
        let empty = CString::new("").unwrap();
        unsafe {
            if let Ok(model) = std::env::var("AMBER_BEAT_MODEL") {
                let model = CString::new(model).unwrap();
                assert!(amber_mix_configure(model.as_ptr(), empty.as_ptr()));
            }
            let plan = amber_mix_plan(
                a.as_ptr(), b.as_ptr(), empty.as_ptr(), empty.as_ptr(), false, 120.0, 120.0, true,
            );
            let mut info = [0.0f64; 7];
            amber_mix_info(plan, info.as_mut_ptr());
            println!("plan {info:?}");
            assert!(info[0] > 1.0 && info[0] <= 33.0, "{info:?}");
            assert!((0.9..=1.1).contains(&info[3]), "{info:?}");
            let tail = folder.join("amber_mix_tail.wav");
            let out = CString::new(tail.to_str().unwrap()).unwrap();
            assert!(amber_mix_render_tail(plan, a.as_ptr(), info[2] - info[0], out.as_ptr()));
            assert!(std::fs::metadata(&tail).unwrap().len() > 44 + 44_100 * 8);
            amber_mix_free(plan);
        }
    }
}
