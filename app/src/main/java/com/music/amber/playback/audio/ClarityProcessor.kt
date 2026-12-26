package com.music.amber.playback.audio

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

enum class ClarityPreset { REFERENCE, SPEAKER, HEADPHONE, DAC }

data class SoundSettings(
    val enhanced: Boolean = false,
    val preset: ClarityPreset = ClarityPreset.REFERENCE,
    val wet: Float = 1f,
    val trims: List<Float> = List(TRIM_COUNT) { 0f },
) {
    companion object {
        const val TRIM_COUNT = 8
    }
}

object SoundState {
    @Volatile
    var settings = SoundSettings()
}

class ClarityProcessor(
    private val settings: () -> SoundSettings = { SoundState.settings },
) : FloatAudioProcessor {
    private var sampleRate = 0
    private var stereo = false
    private var clarity: Clarity? = null
    private var protector: Protector? = null
    private var running = false

    override fun configure(sampleRate: Int, channelCount: Int) {
        stereo = sampleRate > 0 && channelCount == 2
        if (!stereo) return
        if (sampleRate != this.sampleRate || clarity == null) {
            this.sampleRate = sampleRate
            flush()
        }
    }

    override fun process(block: AudioBlock) {
        if (!stereo || block.channelCount != 2) return
        val current = settings()
        val clarity = clarity ?: return
        val protector = protector ?: return
        if (!current.enhanced && !clarity.audible) {
            if (running) flush()
            return
        }
        running = true
        clarity.process(block.samples, block.frameCount, current)
        protector.process(block.samples, block.frameCount, current.enhanced)
    }

    override fun flush() {
        running = false
        if (sampleRate <= 0) return
        clarity = Clarity(sampleRate)
        protector = Protector(sampleRate)
    }

    override fun reset() {
        running = false
        sampleRate = 0
        stereo = false
        clarity = null
        protector = null
    }
}

private class Biquad(
    var b0: Double = 1.0,
    var b1: Double = 0.0,
    var b2: Double = 0.0,
    var a1: Double = 0.0,
    var a2: Double = 0.0,
) {
    private val z1 = DoubleArray(2)
    private val z2 = DoubleArray(2)

    fun tick(x: Double, channel: Int): Double {
        val y = b0 * x + z1[channel]
        z1[channel] = b1 * x - a1 * y + z2[channel]
        z2[channel] = b2 * x - a2 * y
        return y
    }

    fun take(other: Biquad) {
        b0 = other.b0
        b1 = other.b1
        b2 = other.b2
        a1 = other.a1
        a2 = other.a2
    }

    companion object {
        private fun normalized(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) =
            Biquad(b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)

        private fun omega(rate: Double, hz: Double) = 2.0 * PI * min(hz, rate * 0.45) / rate

        fun highPass(rate: Double, hz: Double, q: Double): Biquad {
            val w = omega(rate, hz)
            val c = cos(w)
            val alpha = sin(w) / (2.0 * q)
            return normalized((1.0 + c) * 0.5, -(1.0 + c), (1.0 + c) * 0.5, 1.0 + alpha, -2.0 * c, 1.0 - alpha)
        }

        fun bell(rate: Double, hz: Double, q: Double, db: Double): Biquad {
            val w = omega(rate, hz)
            val c = cos(w)
            val alpha = sin(w) / (2.0 * q)
            val amp = 10.0.pow(db / 40.0)
            return normalized(
                1.0 + alpha * amp, -2.0 * c, 1.0 - alpha * amp,
                1.0 + alpha / amp, -2.0 * c, 1.0 - alpha / amp,
            )
        }

        fun shelf(rate: Double, hz: Double, slope: Double, db: Double): Biquad {
            val w = omega(rate, hz)
            val c = cos(w)
            val amp = 10.0.pow(db / 40.0)
            val alpha = sin(w) * 0.5 * sqrt((amp + 1.0 / amp) * (1.0 / slope - 1.0) + 2.0)
            val beta = 2.0 * sqrt(amp) * alpha
            return normalized(
                amp * ((amp + 1.0) + (amp - 1.0) * c + beta),
                -2.0 * amp * ((amp - 1.0) + (amp + 1.0) * c),
                amp * ((amp + 1.0) + (amp - 1.0) * c - beta),
                (amp + 1.0) - (amp - 1.0) * c + beta,
                2.0 * ((amp - 1.0) - (amp + 1.0) * c),
                (amp + 1.0) - (amp - 1.0) * c - beta,
            )
        }
    }
}

private const val TAPS = 129
private const val PHASE_SLOTS = 33

private fun bessel(x: Double): Double {
    var sum = 1.0
    var term = 1.0
    for (k in 1 until 40) {
        term *= x * x / (4.0 * (k * k))
        sum += term
    }
    return sum
}

private val FIR_TAPS: DoubleArray by lazy {
    val denominator = bessel(10.0)
    val taps = DoubleArray(TAPS) { i ->
        val n = i - 64.0
        val sinc = if (n == 0.0) 0.25 else sin(PI * 0.25 * n) / (PI * n)
        val window = bessel(10.0 * sqrt(max(0.0, 1.0 - (n / 64.0).pow(2)))) / denominator
        sinc * window
    }
    val sum = taps.sum()
    DoubleArray(TAPS) { taps[it] / sum }
}

private class Decimator {
    private val taps = FIR_TAPS
    private val left = DoubleArray(TAPS * 2)
    private val right = DoubleArray(TAPS * 2)
    private var cursor = 0

    fun push(l: Double, r: Double) {
        left[cursor] = l
        left[cursor + TAPS] = l
        right[cursor] = r
        right[cursor + TAPS] = r
        cursor++
        if (cursor == TAPS) cursor = 0
    }

    fun read(out: DoubleArray) {
        var l = 0.0
        var r = 0.0
        var index = cursor + TAPS - 1
        for (tap in taps) {
            l += left[index] * tap
            r += right[index] * tap
            index--
        }
        out[0] = l
        out[1] = r
    }
}

private class Interpolator {
    private val taps = FIR_TAPS
    private val left = DoubleArray(PHASE_SLOTS * 2)
    private val right = DoubleArray(PHASE_SLOTS * 2)
    private var cursor = 0
    val outLeft = DoubleArray(4)
    val outRight = DoubleArray(4)

    fun frame(l: Double, r: Double) {
        left[cursor] = l * 4.0
        left[cursor + PHASE_SLOTS] = l * 4.0
        right[cursor] = r * 4.0
        right[cursor + PHASE_SLOTS] = r * 4.0
        cursor++
        if (cursor == PHASE_SLOTS) cursor = 0
        for (phase in 0 until 4) {
            var sumLeft = 0.0
            var sumRight = 0.0
            var index = cursor + PHASE_SLOTS - 1
            var tap = phase
            while (tap < TAPS && index >= cursor) {
                sumLeft += left[index] * taps[tap]
                sumRight += right[index] * taps[tap]
                index--
                tap += 4
            }
            outLeft[phase] = sumLeft
            outRight[phase] = sumRight
        }
    }
}

private const val LATENCY = 32

private class FrameDelay {
    private val left = DoubleArray(LATENCY)
    private val right = DoubleArray(LATENCY)
    private var cursor = 0

    fun swap(frame: DoubleArray) {
        val l = left[cursor]
        val r = right[cursor]
        left[cursor] = frame[0]
        right[cursor] = frame[1]
        frame[0] = l
        frame[1] = r
        cursor = (cursor + 1) % LATENCY
    }
}

private const val HALF_POWER_Q = 0.7071067811865476

private class Clarity(sampleRate: Int) {
    private val rate = sampleRate.toDouble()
    private val filters = arrayOf(
        Biquad.highPass(rate, 24.0, HALF_POWER_Q),
        Biquad.bell(rate, 72.0, 0.8, 3.2),
        Biquad.bell(rate, 280.0, 0.9, -3.0),
        Biquad.bell(rate, 750.0, 0.85, -1.4),
        Biquad.bell(rate, 3400.0, 0.85, 3.8),
        Biquad.shelf(rate, 10500.0, 0.85, 4.8),
    )
    private val side = Biquad.highPass(rate, 130.0, HALF_POWER_Q)
    private val air = Biquad.highPass(rate * 4.0, 6000.0, HALF_POWER_Q)
    private val up = Interpolator()
    private val down = Decimator()
    private val wetDelay = FrameDelay()
    private val dryDelay = FrameDelay()
    private val trims = DoubleArray(SoundSettings.TRIM_COUNT)
    private var ticks = 0L
    private var wet = 0.0
    private val dcIn = DoubleArray(2)
    private val dcOut = DoubleArray(2)
    private val dry = DoubleArray(2)
    private val shaped = DoubleArray(2)
    private val excited = DoubleArray(2)
    private val smoothing = 1.0 - exp(-128.0 / (rate * 0.010))
    private val wetStep = 1.0 / (rate * 0.05)
    private val dcPole = exp(-2.0 * PI * 10.0 / rate)
    private var outputGain = 1.0
    private var sideGain = 1.0
    private var airGain = 1.0

    val audible: Boolean get() = wet > 0.0

    private fun update(current: SoundSettings) {
        val base = when (current.preset) {
            ClarityPreset.REFERENCE -> doubleArrayOf(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
            ClarityPreset.SPEAKER -> doubleArrayOf(0.0, -1.5, 0.0, 0.0, 0.0, -0.5, 0.0, 0.0)
            ClarityPreset.HEADPHONE -> doubleArrayOf(0.0, -0.5, 0.0, 0.0, -1.0, 0.0, 0.0, 0.0)
            ClarityPreset.DAC -> doubleArrayOf(0.0, 0.0, 0.0, 0.0, 0.0, -1.5, 0.0, -1.0)
        }
        for (i in trims.indices) {
            val extra = current.trims.getOrElse(i) { 0f }
            val target = if (extra.isFinite()) (base[i] + extra).coerceIn(-12.0, 12.0) else base[i]
            trims[i] += (target - trims[i]) * smoothing
        }
        filters[1].take(Biquad.bell(rate, 72.0, 0.8, 3.2 + trims[1]))
        filters[2].take(Biquad.bell(rate, 280.0, 0.9, -3.0 + trims[2]))
        filters[3].take(Biquad.bell(rate, 750.0, 0.85, -1.4 + trims[3]))
        filters[4].take(Biquad.bell(rate, 3400.0, 0.85, 3.8 + trims[4]))
        filters[5].take(Biquad.shelf(rate, 10500.0, 0.85, 4.8 + trims[5]))
        outputGain = 10.0.pow(trims[0] / 20.0)
        sideGain = 10.0.pow(trims[6] / 20.0)
        airGain = 10.0.pow(trims[7] / 20.0)
    }

    fun process(samples: FloatArray, frames: Int, current: SoundSettings) {
        val target = if (!current.enhanced) {
            0.0
        } else if (current.wet.isFinite()) {
            current.wet.coerceIn(0f, 1f).toDouble()
        } else {
            1.0
        }
        for (frame in 0 until frames) {
            if (ticks % 128L == 0L) update(current)
            ticks++
            wet += (target - wet).coerceIn(-wetStep, wetStep)
            for (channel in 0 until 2) {
                val x = samples[frame * 2 + channel].toDouble().let { if (it.isFinite()) it else 0.0 }
                val y = x - dcIn[channel] + dcPole * dcOut[channel]
                dcIn[channel] = x
                dcOut[channel] = y
                dry[channel] = y
                var value = filters[0].tick(y, channel) * outputGain
                for (i in 1 until filters.size) value = filters[i].tick(value, channel)
                shaped[channel] = value
            }
            wetDelay.swap(shaped)
            up.frame(dry[0], dry[1])
            for (phase in 0 until 4) {
                val l = air.tick(up.outLeft[phase], 0)
                val r = air.tick(up.outRight[phase], 1)
                down.push(l - 0.25 * l * l * l, r - 0.25 * r * r * r)
                if (phase == 0) down.read(excited)
            }
            shaped[0] += excited[0] * 0.18 * airGain
            shaped[1] += excited[1] * 0.18 * airGain
            val mid = (shaped[0] + shaped[1]) * 0.5
            val width = side.tick((shaped[0] - shaped[1]) * 0.5, 0) * 1.22 * sideGain
            shaped[0] = (mid + width) * 1.04
            shaped[1] = (mid - width) * 1.04
            dryDelay.swap(dry)
            for (channel in 0 until 2) {
                samples[frame * 2 + channel] = (dry[channel] + (shaped[channel] - dry[channel]) * wet).toFloat()
            }
        }
    }
}

private class Protector(sampleRate: Int) {
    private val delayFrames = sampleRate / 200 + LATENCY
    private val capacity = delayFrames + 2
    private val left = FloatArray(capacity)
    private val right = FloatArray(capacity)
    private val bounds = DoubleArray(capacity)
    private var head = 0
    private var size = 0
    private val detector = Interpolator()
    private var gain = 1.0
    private val release = exp(-1.0 / (sampleRate * 0.150))
    private val lookaheadRelease = exp(-(sampleRate / 200 + 33).toDouble() / (sampleRate * 0.150))
    private val attack = max(1, sampleRate / 200)

    fun process(samples: FloatArray, frames: Int, enhanced: Boolean) {
        val ceiling = if (enhanced) 10.0.pow(-0.5 / 20.0) else 1.0
        val limit = ceiling.toFloat()
        for (frame in 0 until frames) {
            val at = frame * 2
            var l = samples[at]
            var r = samples[at + 1]
            if (!l.isFinite()) l = 0f
            if (!r.isFinite()) r = 0f
            val tail = (head + size) % capacity
            left[tail] = l
            right[tail] = r
            bounds[tail] = 1.0
            size++
            var peak = max(abs(l), abs(r)).toDouble()
            detector.frame(l.toDouble(), r.toDouble())
            for (phase in 0 until 4) {
                peak = max(peak, max(abs(detector.outLeft[phase]), abs(detector.outRight[phase])))
            }
            if (peak > ceiling) hold(min(ceiling / peak / 1.06, 1.0))
            if (size > delayFrames) {
                gain = min(1.0 - (1.0 - gain) * release, bounds[head])
                samples[at] = (left[head] * gain).toFloat().coerceIn(-limit, limit)
                samples[at + 1] = (right[head] * gain).toFloat().coerceIn(-limit, limit)
                head = (head + 1) % capacity
                size--
            } else {
                samples[at] = 0f
                samples[at + 1] = 0f
            }
        }
    }

    private fun hold(target: Double) {
        if (1.0 - (1.0 - gain) * lookaheadRelease <= target) return
        for (i in 0 until size) {
            val distance = size - 1 - i
            val bound = if (distance <= LATENCY) {
                target
            } else {
                min(1.0, target + (1.0 - target) * (distance - LATENCY) / attack)
            }
            val index = (head + i) % capacity
            bounds[index] = min(bounds[index], bound)
        }
    }
}
