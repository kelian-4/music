package com.music.amber.playback.smart

import kotlin.math.abs
import kotlin.math.max

internal fun sequencingCost(plan: TransitionPlan): Double {
    val incoming = abs(plan.incomingPlaybackRate - 1.0)
    val stretch = max(incoming, abs(plan.outgoingPlaybackRate - 1.0))
    val forced = stretch > 0.04 + 1e-9
    val styleBonus = when (plan.transitionStyle) {
        TransitionStyle.DJ_BLEND -> if (forced) 0.05 else 0.25
        TransitionStyle.DJ_FILTER -> 0.10
        TransitionStyle.GAPLESS -> 0.15
        TransitionStyle.EQUAL_POWER -> 0.0
    }
    val raw = (1.0 - (stretch / 0.08).coerceIn(0.0, 1.0)) * 0.7 +
        styleBonus - (plan.vocalOverlap * 0.2).coerceIn(0.0, 0.2)
    val smoothness = (if (forced) raw * 0.5 else raw).coerceIn(0.0, 1.0)

    var cost = 1.0 - smoothness + stretch * 2.0 + plan.vocalOverlap * 0.5
    if (forced) cost += 2.0
    if (plan.blocked) cost += 2.0
    cost += when (plan.transitionStyle) {
        TransitionStyle.DJ_BLEND -> 0.0
        TransitionStyle.DJ_FILTER -> 0.15
        TransitionStyle.EQUAL_POWER -> 0.4
        TransitionStyle.GAPLESS -> 0.05
    }
    if (plan.transitionStyle == TransitionStyle.DJ_BLEND && stretch <= 0.04) cost -= 0.1
    if (plan.bassSwap && plan.fadeSeconds >= 8.0) cost -= 0.05
    if (plan.incomingCueTime > 0.5 && plan.incomingCueTime < 48.0) cost -= 0.03
    return cost
}
