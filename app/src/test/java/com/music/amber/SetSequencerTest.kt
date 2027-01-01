package com.music.amber

import com.music.amber.playback.smart.TransitionPlan
import com.music.amber.playback.smart.TransitionStyle
import com.music.amber.playback.smart.sequencingCost
import org.junit.Assert.assertTrue
import org.junit.Test

class SetSequencerTest {
    @Test
    fun aCleanBlendBeatsAPlainFadeWhichBeatsAForcedStretch() {
        val blend = TransitionPlan(transitionStyle = TransitionStyle.DJ_BLEND, bassSwap = true, fadeSeconds = 12.0)
        val plain = TransitionPlan(transitionStyle = TransitionStyle.EQUAL_POWER)
        val forced = TransitionPlan(transitionStyle = TransitionStyle.DJ_BLEND, incomingPlaybackRate = 1.12)
        assertTrue(sequencingCost(blend) < sequencingCost(plain))
        assertTrue(sequencingCost(plain) < sequencingCost(forced))
    }
}
