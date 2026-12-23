use crate::mixer::transition_frame;
pub use crate::mixer::TransitionPlan;
use crate::AutomixTier;

pub struct PhonePlan {
    plan: TransitionPlan,
    pub fade_seconds: f64,
    pub cue_seconds: f64,
    pub end_seconds: f64,
    pub playback_rate: f64,
    pub glide_seconds: f64,
    pub bridge_seconds: f64,
    pub has_effect: bool,
}

impl PhonePlan {
    pub fn new(mut plan: TransitionPlan) -> Self {
        if plan.bridge_repeats > 0
            && plan.transition_end_seconds - plan.bridge_seconds < plan.fade_seconds - plan.bridge_seconds
        {
            plan.fade_seconds -= plan.bridge_seconds;
            plan.transition_end_seconds -= plan.bridge_seconds;
            if plan.outgoing_hold_seconds > 0.0 {
                plan.outgoing_hold_seconds -= plan.bridge_seconds;
            }
            plan.bridge_repeats = 0;
            plan.bridge_seconds = 0.0;
        }
        Self {
            fade_seconds: plan.fade_seconds.max(0.0),
            cue_seconds: plan.cue_seconds.max(0.0),
            end_seconds: plan.transition_end_seconds.max(0.0),
            playback_rate: if plan.playback_rate > 0.0 { plan.playback_rate } else { 1.0 },
            glide_seconds: plan.post_glide_seconds.max(0.0),
            bridge_seconds: if plan.bridge_repeats > 0 { plan.bridge_seconds.max(0.0) } else { 0.0 },
            has_effect: crate::mixer::has_effect(&plan),
            plan,
        }
    }

    pub fn frame(&self, progress: f64, fade_seconds: f64) -> [f32; 6] {
        transition_frame(&self.plan, progress, fade_seconds)
    }

    pub fn render_tail(&self, outgoing: &str, blend_start_seconds: f64, output: &str) -> bool {
        let start = blend_start_seconds.max(0.0);
        let Some(source) = crate::api::decode_stereo_44100(outgoing, start, self.fade_seconds) else {
            return false;
        };
        if source.is_empty() {
            return false;
        }
        let samples = crate::mixer::render_tail(&self.plan, &source, start, self.fade_seconds);
        write_wav(output, &samples).is_ok()
    }
}

fn write_wav(path: &str, samples: &[f32]) -> std::io::Result<()> {
    let data = samples.len() as u32 * 4;
    let mut file = Vec::with_capacity(data as usize + 44);
    file.extend_from_slice(b"RIFF");
    file.extend_from_slice(&(36 + data).to_le_bytes());
    file.extend_from_slice(b"WAVEfmt ");
    file.extend_from_slice(&16u32.to_le_bytes());
    file.extend_from_slice(&3u16.to_le_bytes());
    file.extend_from_slice(&2u16.to_le_bytes());
    file.extend_from_slice(&44_100u32.to_le_bytes());
    file.extend_from_slice(&(44_100u32 * 8).to_le_bytes());
    file.extend_from_slice(&8u16.to_le_bytes());
    file.extend_from_slice(&32u16.to_le_bytes());
    file.extend_from_slice(b"data");
    file.extend_from_slice(&data.to_le_bytes());
    for sample in samples {
        file.extend_from_slice(&sample.to_le_bytes());
    }
    std::fs::write(path, file)
}

pub fn plan_pair(
    outgoing: &str,
    incoming: &str,
    outgoing_text: &str,
    incoming_text: &str,
    album_sequential: bool,
    outgoing_seconds: f64,
    incoming_seconds: f64,
    allow_effects: bool,
) -> PhonePlan {
    let tier = if crate::analyzer::analyzer_ready() {
        AutomixTier::Balanced
    } else {
        AutomixTier::Efficient
    };
    PhonePlan::new(crate::api::plan_phone(
        outgoing,
        incoming,
        outgoing_text,
        incoming_text,
        album_sequential,
        outgoing_seconds,
        incoming_seconds,
        tier,
        allow_effects,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frames_start_on_the_outgoing_and_end_on_the_incoming() {
        let plan = PhonePlan::new(TransitionPlan { fade_seconds: 8.0, ..TransitionPlan::default() });
        let start = plan.frame(0.0, 8.0);
        let end = plan.frame(1.0, 8.0);
        assert!(start[0] > 0.99 && start[1] < 0.01, "{start:?}");
        assert!(end[0] < 0.01 && end[1] > 0.99, "{end:?}");
    }

    #[test]
    fn every_effect_and_the_bridge_render_the_whole_fade() {
        use crate::mixer::TransitionStyle;
        let source: Vec<f32> = (0..44_100 * 10)
            .flat_map(|i| {
                let s = (i as f32 * 0.05).sin() * 0.5;
                [s, s]
            })
            .collect();
        for style in [
            TransitionStyle::EchoOut,
            TransitionStyle::LoopRoll,
            TransitionStyle::ReverbWash,
            TransitionStyle::DropCut,
            TransitionStyle::Texture,
            TransitionStyle::Brake,
        ] {
            let plan = TransitionPlan {
                style,
                fade_seconds: 8.0,
                beat_seconds: 0.5,
                effect_start_seconds: 4.0,
                ..TransitionPlan::default()
            };
            let tail = crate::mixer::render_tail(&plan, &source, 0.0, 8.0);
            assert_eq!(tail.len(), 44_100 * 8 * 2);
            assert!(tail.iter().all(|s| s.is_finite()));
            assert_ne!(tail[..], source[..tail.len()], "{style:?}");
        }
        let bridged = TransitionPlan {
            fade_seconds: 8.0,
            bridge_start_seconds: 2.0,
            bridge_seconds: 2.0,
            bridge_repeats: 1,
            ..TransitionPlan::default()
        };
        let tail = crate::mixer::render_tail(&bridged, &source, 0.0, 8.0);
        let at = |seconds: f64| (seconds * 44_100.0) as usize * 2;
        assert_eq!(tail[at(5.0)..at(5.5)], source[at(3.0)..at(3.5)]);
        assert_eq!(tail[at(6.5)..at(7.0)], source[at(4.5)..at(5.0)]);
    }
}
