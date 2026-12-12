package com.music.amber.desktop

import com.music.amber.data.YouTubeReachability

internal suspend fun Throwable.networkAwareMessage(fallback: String): String {
    val networkish = this is java.io.IOException ||
        listOf("timeout", "timed out", "unreachable", "connection reset").any { message?.contains(it, true) == true }
    return if (networkish && YouTubeReachability.isBlocked()) {
        DesktopStrings["turn_on_vpn", "Turn on a VPN, then try again."]
    } else {
        message ?: fallback
    }
}
