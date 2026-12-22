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
}

impl PhonePlan {
    pub fn new(mut plan: TransitionPlan) -> Self {
        if plan.bridge_repeats > 0 {
            let extra = plan.bridge_seconds;
            plan.fade_seconds -= extra;
            plan.transition_end_seconds -= extra;
            if plan.outgoing_hold_seconds > 0.0 {
                plan.outgoing_hold_seconds -= extra;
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
            plan,
        }
    }

    pub fn frame(&self, progress: f64, fade_seconds: f64) -> [f32; 6] {
        transition_frame(&self.plan, progress, fade_seconds)
    }
}

pub fn plan_pair(
    outgoing: &str,
    incoming: &str,
    outgoing_text: &str,
    incoming_text: &str,
    album_sequential: bool,
    outgoing_seconds: f64,
    incoming_seconds: f64,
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
}
