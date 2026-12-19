package com.music.bitchplay.audio

import com.music.bitchord.data.innertube.potoken.PO_TOKEN_HTML
import com.music.bitchord.data.innertube.potoken.PoTokenMinter
import com.music.bitchord.data.innertube.potoken.PoTokenException
import com.music.bitchord.data.innertube.potoken.parseChallengeData
import com.music.bitchord.data.innertube.potoken.parseIntegrityTokenData
import com.music.bitchord.data.innertube.potoken.stringToU8
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.concurrent.atomics.AtomicBoolean
import kotlin.concurrent.atomics.ExperimentalAtomicApi
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import platform.Foundation.NSDate
import platform.Foundation.timeIntervalSince1970

class NativePoTokenIntegrity(val script: String, val lifetimeSeconds: Long)
class NativePoTokenCreation(private val cancelWork: () -> Unit) {
    fun cancel() { cancelWork() }
}

class NativePoTokenWire {
    fun page(): String = PO_TOKEN_HTML
    fun identifier(value: String): String = stringToU8(value)
    fun challenge(raw: String): String? = runCatching { parseChallengeData(raw) }.getOrNull()
    fun integrity(raw: String): NativePoTokenIntegrity? = runCatching {
        val (script, seconds) = parseIntegrityTokenData(raw)
        NativePoTokenIntegrity(script, seconds)
    }.getOrNull()
}

@OptIn(ExperimentalAtomicApi::class)
class NativePoTokenMinter(
    private val expiresAtMs: Long,
    private val generate: (String, (String?, String?) -> Unit) -> Unit,
    private val dispose: () -> Unit,
) : PoTokenMinter {
    private val dead = AtomicBoolean(false)
    private val closed = AtomicBoolean(false)
    override val isExpired: Boolean get() = NSDate().timeIntervalSince1970 * 1000 >= expiresAtMs
    override val isDead: Boolean get() = dead.load() || closed.load()

    override suspend fun generatePoToken(identifier: String): String {
        if (isDead) throw PoTokenException("Native PoToken page is closed")
        return suspendCancellableCoroutine { continuation ->
            val answered = AtomicBoolean(false)
            continuation.invokeOnCancellation { dead.store(true) }
            generate(identifier) { token, error ->
                if (!answered.compareAndSet(false, true) || !continuation.isActive) return@generate
                if (token.isNullOrEmpty()) {
                    dead.store(true)
                    continuation.resumeWithException(PoTokenException(error ?: "Native PoToken mint failed"))
                } else continuation.resume(token)
            }
        }
    }

    override fun close() {
        if (closed.compareAndSet(false, true)) dispose()
    }
}
