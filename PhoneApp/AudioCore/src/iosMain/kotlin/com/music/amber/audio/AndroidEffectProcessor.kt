package com.music.amber.audio

import kotlin.math.*
import kotlin.concurrent.Volatile
import kotlinx.cinterop.*

@OptIn(ExperimentalForeignApi::class)
class AndroidEffectProcessor {

    @Volatile var radioEnabled = false
    @Volatile var bitcrusherEnabled = false
    @Volatile var wobbleEnabled = false
    @Volatile var underwaterEnabled = false
    @Volatile var telephoneEnabled = false
    @Volatile var robotEnabled = false
    @Volatile var phaserEnabled = false
    @Volatile var stutterEnabled = false
    @Volatile var vibratoEnabled = false
    @Volatile var wahwahEnabled = false
    @Volatile var trebleEnabled = false
    @Volatile var bassEnabled = false
    @Volatile var surroundEnabled = false
    @Volatile var echoEnabled = false
    @Volatile var reverbEnabled = false
    @Volatile var chorusEnabled = false
    @Volatile var monsterEnabled = false
    @Volatile var nightcoreEnabled = false
    @Volatile var eightDEnabled = false
    @Volatile var vinylEnabled = false
    @Volatile var karaokeEnabled = false
    @Volatile var punchEnabled = false
    @Volatile var screamEnabled = false
    @Volatile var crystalEnabled = false
    @Volatile var lofiEnabled = false
    @Volatile var teleportEnabled = false

    fun toggleEffect(key: String, enabled: Boolean) {
        when (key) {
            "radio" -> radioEnabled = enabled
            "bitcrusher" -> bitcrusherEnabled = enabled
            "wobble" -> wobbleEnabled = enabled
            "underwater" -> underwaterEnabled = enabled
            "telephone" -> telephoneEnabled = enabled
            "robot" -> robotEnabled = enabled
            "phaser" -> phaserEnabled = enabled
            "stutter" -> stutterEnabled = enabled
            "vibrato" -> vibratoEnabled = enabled
            "wahwah" -> wahwahEnabled = enabled
            "treble" -> trebleEnabled = enabled
            "bass" -> bassEnabled = enabled
            "surround" -> surroundEnabled = enabled
            "echo" -> echoEnabled = enabled
            "reverb" -> reverbEnabled = enabled
            "chorus" -> chorusEnabled = enabled
            "monster" -> monsterEnabled = enabled
            "nightcore" -> nightcoreEnabled = enabled
            "eightd" -> eightDEnabled = enabled
            "vinyl" -> vinylEnabled = enabled
            "karaoke" -> karaokeEnabled = enabled
            "punch" -> punchEnabled = enabled
            "scream" -> screamEnabled = enabled
            "crystal" -> crystalEnabled = enabled
            "lofi" -> lofiEnabled = enabled
            "teleport" -> teleportEnabled = enabled
        }
    }

    fun configureFromMap(effects: Map<String, Boolean>) {
        effects.forEach { (key, enabled) -> toggleEffect(key, enabled) }
    }

    private var sampleRate = 44100
    private var channelCount = 2

    private var needsFilterReset = false

    private var phase = 0.0
    private var robotPhase = 0.0
    private var stutterPhase = 0.0
    private var wahPhase = 0.0
    private var vibratoPhase = 0.0
    private var chorusPhase = 0.0
    private var phaserLfoPhase = 0.0
    private var crystalPhase = 0.0
    private var teleportPhase = 0.0
    private var eightDAngle = 0.0
    private var sampleCounter = 0L

    private val bassState = Array(2) { DoubleArray(4) }
    private val trebleState = Array(2) { DoubleArray(4) }
    private val underwaterState = Array(2) { DoubleArray(4) }
    private val telephoneState = Array(2) { DoubleArray(4) }
    private val radioFilterState = Array(2) { DoubleArray(4) }
    private val wahState = Array(2) { DoubleArray(4) }
    private val lofiFilterState = Array(2) { DoubleArray(4) }
    private val crystalFilterState = Array(2) { DoubleArray(4) }
    private val headShadowState = Array(2) { DoubleArray(4) }
    private val vinylFilterState = Array(2) { DoubleArray(4) }
    private val karaokeHpState = Array(2) { DoubleArray(4) }
    private val karaokeLpState = Array(2) { DoubleArray(4) }

    private val phaserAp1State = Array(2) { DoubleArray(4) }
    private val phaserAp2State = Array(2) { DoubleArray(4) }
    private val phaserFeedback = DoubleArray(2)

    private val bassCoeffs = DoubleArray(5)
    private val trebleCoeffs = DoubleArray(5)
    private val underwaterCoeffs = DoubleArray(5)
    private val telephoneCoeffs = DoubleArray(5)
    private val radioCoeffs = DoubleArray(5)
    private val lofiCoeffs = DoubleArray(5)
    private val crystalCoeffs = DoubleArray(5)
    private val vinylCoeffs = DoubleArray(5)
    private val karaokeHpCoeffs = DoubleArray(5)
    private val karaokeLpCoeffs = DoubleArray(5)

    private val wahCoeffs = DoubleArray(5)
    private val phaserAp1Coeffs = DoubleArray(5)
    private val phaserAp2Coeffs = DoubleArray(5)
    private val headShadowCoeffs = DoubleArray(5)

    private lateinit var echoBuffer: Array<DoubleArray>
    private var echoWritePos = 0
    private val echoDelaySamples get() = (0.4 * sampleRate).toInt()
    private val echoFeedback = 0.4

    private lateinit var reverbBuffer: Array<Array<DoubleArray>>
    private var reverbWritePos = IntArray(4)
    private val reverbCombDelays = intArrayOf(1116, 1188, 1277, 1356)
    private val reverbCombFeedback = 0.7

    private lateinit var chorusBuffer: Array<DoubleArray>
    private var chorusWritePos = 0

    private lateinit var vibratoBuffer: Array<DoubleArray>
    private var vibratoWritePos = 0
    private var vibratoBaseSamples = 0
    private var vibratoDepthSamples = 0

    private lateinit var teleportBuffer: Array<DoubleArray>
    private var teleportWritePos = 0
    private val teleportFeedbackGain = 0.7

    private lateinit var surroundDelayBuf: DoubleArray
    private var surroundWritePos = 0
    private val surroundDelaySamples get() = (0.02 * sampleRate).toInt()

    private lateinit var itdBuffer: Array<DoubleArray>
    private var itdWritePos = 0
    private val itdBufferSize = 1000

    private var compEnvelope = 0.0
    private var compAttackCoeff = 0.0
    private var compReleaseCoeff = 0.0
    private val compThreshold = 0.005
    private val compRatio = 12.0

    private val random = PCMNoiseRandom()

    fun configure(rate: Int, channels: Int) {
        require(rate > 0 && channels in 1..2)
        sampleRate = rate
        channelCount = channels

        val maxDelay = sampleRate * 3
        echoBuffer = Array(channelCount) { DoubleArray(maxDelay) }
        chorusBuffer = Array(channelCount) { DoubleArray(sampleRate) }
        vibratoBuffer = Array(channelCount) { DoubleArray(sampleRate) }
        teleportBuffer = Array(channelCount) { DoubleArray(sampleRate) }
        surroundDelayBuf = DoubleArray((0.05 * sampleRate).toInt())
        itdBuffer = Array(2) { DoubleArray(itdBufferSize) }

        reverbBuffer = Array(channelCount) {
            Array(reverbCombDelays.size) { i -> DoubleArray(reverbCombDelays[i] + 100) }
        }
        reverbWritePos = IntArray(reverbCombDelays.size)

        vibratoBaseSamples = (0.003 * sampleRate).toInt().coerceAtLeast(2)
        vibratoDepthSamples = (0.002 * sampleRate).toInt().coerceAtLeast(1)

        computeLowShelfTo(bassCoeffs, 200.0, 15.0)
        computeHighShelfTo(trebleCoeffs, 3000.0, 15.0)
        computeLowpassTo(underwaterCoeffs, 400.0, 0.707)
        computeBandpassTo(telephoneCoeffs, 2000.0, 1.5)
        computeBandpassTo(radioCoeffs, 1000.0, 1.0)
        computeLowpassTo(lofiCoeffs, 1500.0, 0.707)
        computeHighpassTo(crystalCoeffs, 2000.0, 0.707)
        computeBandpassTo(vinylCoeffs, 1000.0, 1.0)
        computeHighpassTo(karaokeHpCoeffs, 160.0, 0.707)
        computeLowpassTo(karaokeLpCoeffs, 6500.0, 0.707)

        val attackTime = 0.0
        val releaseTime = 0.25
        compAttackCoeff = if (attackTime > 0) exp(-1.0 / (attackTime * sampleRate)) else 0.0
        compReleaseCoeff = exp(-1.0 / (releaseTime * sampleRate))

    }

    fun processPCM16(address: Long, sampleCount: Int) {
        val samples = address.toCPointer<ShortVar>() ?: return
        val frameCount = sampleCount / channelCount
        if (frameCount == 0) return
        var readPosition = 0
        var writePosition = 0
        val isStereo = channelCount > 1

        for (i in 0 until frameCount) {
            val left = samples[readPosition++].toDouble() / 32768.0
            val right = if (isStereo) samples[readPosition++].toDouble() / 32768.0 else left

            var outL = left
            var outR = right

            val dt = 1.0 / sampleRate
            phase += dt

            if (phase > 1e6) phase -= 1e6

            if (bitcrusherEnabled) {
                val step = 1.0 / 16.0
                outL = step * floor(outL / step + 0.5)
                outR = step * floor(outR / step + 0.5)
            }

            if (robotEnabled) {
                robotPhase += 50.0 * dt
                if (robotPhase > 1e6) robotPhase -= 1e6
                val sq = if ((robotPhase % 1.0) < 0.5) 1.0 else -1.0
                outL *= sq
                outR *= sq
            }

            if (stutterEnabled) {
                stutterPhase += 8.0 * dt
                if (stutterPhase > 1e6) stutterPhase -= 1e6
                val gate = if ((stutterPhase % 1.0) < 0.5) 1.0 else 0.0
                outL *= gate
                outR *= gate
            }

            if (radioEnabled) {
                outL = applyDistortion(outL, 400.0)
                outR = applyDistortion(outR, 400.0)
                outL = biquadProcess(outL, radioFilterState[0], radioCoeffs)
                outR = biquadProcess(outR, radioFilterState[1], radioCoeffs)
            }

            if (monsterEnabled) {
                outL = applyDistortion(outL, 200.0)
                outR = applyDistortion(outR, 200.0)
            }

            if (punchEnabled) {
                val input = maxOf(abs(outL), abs(outR))

                compEnvelope = if (input > compEnvelope) {
                    compAttackCoeff * compEnvelope + (1 - compAttackCoeff) * input
                } else {
                    compReleaseCoeff * compEnvelope + (1 - compReleaseCoeff) * input
                }

                if (compEnvelope > compThreshold) {
                    val dbOver = 20 * log10(compEnvelope / compThreshold)
                    val dbGain = dbOver * (1.0 - 1.0 / compRatio)
                    val gain = 10.0.pow(-dbGain / 20.0)
                    outL *= gain
                    outR *= gain
                }
            }

            if (screamEnabled) {
                outL *= 20.0
                outR *= 20.0
                outL = outL.coerceIn(-0.5, 0.5)
                outR = outR.coerceIn(-0.5, 0.5)
            }

            if (telephoneEnabled) {
                outL = biquadProcess(outL, telephoneState[0], telephoneCoeffs)
                outR = biquadProcess(outR, telephoneState[1], telephoneCoeffs)
            }

            if (underwaterEnabled) {
                outL = biquadProcess(outL, underwaterState[0], underwaterCoeffs)
                outR = biquadProcess(outR, underwaterState[1], underwaterCoeffs)
            }

            if (lofiEnabled) {
                outL = biquadProcess(outL, lofiFilterState[0], lofiCoeffs)
                outR = biquadProcess(outR, lofiFilterState[1], lofiCoeffs)
                outL = applyDistortion(outL, 10.0)
                outR = applyDistortion(outR, 10.0)
            }

            if (wahwahEnabled) {
                wahPhase += 2.0 * dt
                if (wahPhase > 1e6) wahPhase -= 1e6
                val freq = 1500.0 + 1000.0 * sin(2.0 * PI * wahPhase)
                computeBandpassTo(wahCoeffs, freq, 2.0)
                outL = biquadProcess(outL, wahState[0], wahCoeffs)
                outR = biquadProcess(outR, wahState[1], wahCoeffs)
            }

            if (crystalEnabled) {
                outL = biquadProcess(outL, crystalFilterState[0], crystalCoeffs)
                outR = biquadProcess(outR, crystalFilterState[1], crystalCoeffs)
                crystalPhase += 800.0 * dt
                if (crystalPhase > 1e6) crystalPhase -= 1e6
                val ringMod = sin(2.0 * PI * crystalPhase)
                outL *= ringMod
                outR *= ringMod
            }

            if (phaserEnabled) {
                phaserLfoPhase += 0.5 * dt
                if (phaserLfoPhase > 1e6) phaserLfoPhase -= 1e6
                val lfoVal = sin(2.0 * PI * phaserLfoPhase) * 800.0

                computeAllpassTo(phaserAp1Coeffs, 1000.0 + lfoVal)
                computeAllpassTo(phaserAp2Coeffs, 1500.0 + lfoVal)

                val apInL = outL + phaserFeedback[0] * 0.6
                val apInR = outR + phaserFeedback[1] * 0.6

                val ap1L = biquadProcess(apInL, phaserAp1State[0], phaserAp1Coeffs)
                val ap1R = biquadProcess(apInR, phaserAp1State[1], phaserAp1Coeffs)
                val ap2L = biquadProcess(ap1L, phaserAp2State[0], phaserAp2Coeffs)
                val ap2R = biquadProcess(ap1R, phaserAp2State[1], phaserAp2Coeffs)

                phaserFeedback[0] = ap2L
                phaserFeedback[1] = ap2R

                outL = ap2L
                outR = ap2R
            }

            if (teleportEnabled) {
                teleportPhase += 0.3 * dt
                if (teleportPhase > 1e6) teleportPhase -= 1e6
                val modDelay = 0.01 + 0.005 * sin(2.0 * PI * teleportPhase)
                val tpLen = teleportBuffer[0].size
                val delaySamps = (modDelay * sampleRate).toInt().coerceIn(1, tpLen - 1)

                val readPos = (teleportWritePos - delaySamps + tpLen) % tpLen
                val delL = teleportBuffer[0][readPos]
                val delR = if (isStereo) teleportBuffer[1][readPos] else delL

                teleportBuffer[0][teleportWritePos] = outL + delL * teleportFeedbackGain
                if (isStereo) teleportBuffer[1][teleportWritePos] = outR + delR * teleportFeedbackGain

                outL = delL
                outR = delR
                teleportWritePos = (teleportWritePos + 1) % tpLen
            }

            if (trebleEnabled) {
                outL = biquadProcess(outL, trebleState[0], trebleCoeffs)
                outR = biquadProcess(outR, trebleState[1], trebleCoeffs)
            }

            if (bassEnabled) {
                outL = biquadProcess(outL, bassState[0], bassCoeffs)
                outR = biquadProcess(outR, bassState[1], bassCoeffs)
            }

            if (wobbleEnabled) {
                val trem = 0.5 + 0.5 * sin(2.0 * PI * 6.0 * phase)
                outL *= trem
                outR *= trem
            }

            if (surroundEnabled && isStereo) {
                val sLen = surroundDelayBuf.size
                val delayIdx = surroundDelaySamples.coerceAtMost(sLen - 1)
                val readIdx = (surroundWritePos - delayIdx + sLen) % sLen
                surroundDelayBuf[surroundWritePos] = outR
                outR = surroundDelayBuf[readIdx]
                surroundWritePos = (surroundWritePos + 1) % sLen
            }

            if (eightDEnabled) {
                eightDAngle += 0.628 * dt
                if (eightDAngle > 2.0 * PI) eightDAngle -= 2.0 * PI

                val sinA = sin(eightDAngle)
                val cosA = cos(eightDAngle)

                val angle = atan2(sinA, cosA)
                val absAngle = abs(angle)

                val speedOfSound = 343.0
                val headRadius = 0.0875
                val cappedAngle = absAngle.coerceAtMost(PI / 2.0)
                val itdTime = (headRadius / speedOfSound) * (cappedAngle + sin(cappedAngle))
                val itdSamples = itdTime * sampleRate

                val delayL = if (angle > 0) itdSamples else 0.0
                val delayR = if (angle < 0) itdSamples else 0.0

                val rearFactor = if (cosA < 0) -cosA else 0.0
                val sideFactor = abs(sinA)
                val shadowAmount = (sideFactor + 0.5 * rearFactor).coerceIn(0.0, 1.0)
                val shadowFreq = (20000.0 - 14000.0 * shadowAmount)
                    .coerceIn(800.0, sampleRate / 2.0 - 100.0)
                computeLowpassTo(headShadowCoeffs, shadowFreq, 0.707)

                val shadowedL = if (angle > 0) {
                    biquadProcess(outL, headShadowState[0], headShadowCoeffs)
                } else outL
                val shadowedR = if (angle < 0) {
                    biquadProcess(outR, headShadowState[1], headShadowCoeffs)
                } else outR

                itdBuffer[0][itdWritePos] = shadowedL
                itdBuffer[1][itdWritePos] = shadowedR
                val pannedL = getFractionalDelay(itdBuffer[0], itdWritePos, delayL)
                val pannedR = getFractionalDelay(itdBuffer[1], itdWritePos, delayR)
                itdWritePos = (itdWritePos + 1) % itdBufferSize

                val ildR = 0.75 + 0.25 * sinA
                val ildL = 0.75 - 0.25 * sinA

                outL = pannedL * ildL
                outR = pannedR * ildR
            }

            if (vinylEnabled) {
                outL = biquadProcess(outL, vinylFilterState[0], vinylCoeffs)
                outR = biquadProcess(outR, vinylFilterState[1], vinylCoeffs)
                val crackle = if (random.nextDouble() > 0.99) {
                    (random.nextDouble() * 2 - 1) * 0.5
                } else {
                    (random.nextDouble() * 2 - 1) * 0.005
                }
                outL += crackle * 0.15
                outR += crackle * 0.15
            }

            if (karaokeEnabled && isStereo) {
                val center = (outL + outR) * 0.5
                val band = biquadProcess(
                    biquadProcess(center, karaokeHpState[0], karaokeHpCoeffs),
                    karaokeLpState[0], karaokeLpCoeffs
                )
                outL -= band
                outR -= band
            }

            var parallelL = 0.0
            var parallelR = 0.0

            val echoLen = echoBuffer[0].size
            if (echoEnabled) {
                val readPos = (echoWritePos - echoDelaySamples + echoLen) % echoLen
                val delL = echoBuffer[0][readPos]
                val delR = if (isStereo) echoBuffer[1][readPos] else delL

                echoBuffer[0][echoWritePos] = outL + delL * echoFeedback
                if (isStereo) echoBuffer[1][echoWritePos] = outR + delR * echoFeedback

                parallelL += delL * 0.8
                parallelR += delR * 0.8
            } else {

                echoBuffer[0][echoWritePos] = 0.0
                if (isStereo) echoBuffer[1][echoWritePos] = 0.0
            }
            echoWritePos = (echoWritePos + 1) % echoLen

            if (reverbEnabled) {
                var revL = 0.0
                var revR = 0.0
                for (ci in reverbCombDelays.indices) {
                    val combLen = reverbBuffer[0][ci].size
                    val rPos = (reverbWritePos[ci] - reverbCombDelays[ci] + combLen) % combLen

                    val cL = reverbBuffer[0][ci][rPos]
                    reverbBuffer[0][ci][reverbWritePos[ci]] = outL + cL * reverbCombFeedback
                    revL += cL

                    if (isStereo) {
                        val cR = reverbBuffer[1][ci][rPos]
                        reverbBuffer[1][ci][reverbWritePos[ci]] = outR + cR * reverbCombFeedback
                        revR += cR
                    }

                    reverbWritePos[ci] = (reverbWritePos[ci] + 1) % combLen
                }
                parallelL += revL * 0.375
                parallelR += revR * 0.375
            }

            if (chorusEnabled) {
                chorusPhase += 1.5 * dt
                if (chorusPhase > 1e6) chorusPhase -= 1e6
                val cLen = chorusBuffer[0].size
                val modDelay = (0.02 + 0.005 * sin(2.0 * PI * chorusPhase)) * sampleRate
                val delaySamps = modDelay.toInt().coerceIn(1, cLen - 1)

                val readPos = (chorusWritePos - delaySamps + cLen) % cLen
                chorusBuffer[0][chorusWritePos] = outL
                if (isStereo) chorusBuffer[1][chorusWritePos] = outR

                parallelL += chorusBuffer[0][readPos]
                parallelR += if (isStereo) chorusBuffer[1][readPos] else chorusBuffer[0][readPos]

                chorusWritePos = (chorusWritePos + 1) % cLen
            }

            if (vibratoEnabled) {
                vibratoPhase += 5.0 * dt
                if (vibratoPhase > 1e6) vibratoPhase -= 1e6
                val vLen = vibratoBuffer[0].size
                val delaySamps = (vibratoBaseSamples + vibratoDepthSamples * sin(2.0 * PI * vibratoPhase))
                    .toInt()
                    .coerceIn(1, vLen - 1)

                val readPos = (vibratoWritePos - delaySamps + vLen) % vLen
                vibratoBuffer[0][vibratoWritePos] = outL
                if (isStereo) vibratoBuffer[1][vibratoWritePos] = outR

                outL = vibratoBuffer[0][readPos]
                outR = if (isStereo) vibratoBuffer[1][readPos] else vibratoBuffer[0][readPos]

                vibratoWritePos = (vibratoWritePos + 1) % vLen
            }

            outL += parallelL
            outR += parallelR

            if (!outL.isFinite()) { outL = 0.0; needsFilterReset = true }
            if (!outR.isFinite()) { outR = 0.0; needsFilterReset = true }
            outL = outL.coerceIn(-1.0, 1.0)
            outR = outR.coerceIn(-1.0, 1.0)

            if (sampleCounter % 4096L == 0L) {
                flushDenormals()
            }

            samples[writePosition++] = (outL * 32767.0).toInt().toShort()
            if (isStereo) {
                samples[writePosition++] = (outR * 32767.0).toInt().toShort()
            }

            sampleCounter++
        }

        if (needsFilterReset) {
            resetFilterStates()
            needsFilterReset = false
        }

    }

    fun processSamples(samples: ShortArray) {
        if (samples.isEmpty()) return
        samples.usePinned { processPCM16(it.addressOf(0).rawValue.toLong(), samples.size) }
    }

    fun seedNoise(seed: Long) { random.setSeed(seed) }

    private fun resetFilterStates() {
        listOf(
            bassState, trebleState, underwaterState, telephoneState,
            radioFilterState, wahState, lofiFilterState, crystalFilterState,
            headShadowState, vinylFilterState, karaokeHpState, karaokeLpState, phaserAp1State, phaserAp2State
        ).forEach { states -> states.forEach { it.fill(0.0) } }
        phaserFeedback.fill(0.0)
        if (::echoBuffer.isInitialized) echoBuffer.forEach { it.fill(0.0) }
        if (::reverbBuffer.isInitialized) {
            reverbBuffer.forEach { combs -> combs.forEach { it.fill(0.0) } }
        }
        if (::chorusBuffer.isInitialized) chorusBuffer.forEach { it.fill(0.0) }
        if (::vibratoBuffer.isInitialized) vibratoBuffer.forEach { it.fill(0.0) }
        if (::teleportBuffer.isInitialized) teleportBuffer.forEach { it.fill(0.0) }
        if (::surroundDelayBuf.isInitialized) surroundDelayBuf.fill(0.0)
        if (::itdBuffer.isInitialized) itdBuffer.forEach { it.fill(0.0) }
        compEnvelope = 0.0
    }

    private fun flushDenormals() {
        listOf(
            bassState, trebleState, underwaterState, telephoneState,
            radioFilterState, wahState, lofiFilterState, crystalFilterState,
            headShadowState, vinylFilterState, karaokeHpState, karaokeLpState, phaserAp1State, phaserAp2State
        ).forEach { states ->
            states.forEach { arr ->
                for (i in arr.indices) {
                    if (abs(arr[i]) < 1e-15) arr[i] = 0.0
                }
            }
        }

        for (i in phaserFeedback.indices) {
            if (abs(phaserFeedback[i]) < 1e-15) phaserFeedback[i] = 0.0
        }
    }

    fun flush() {

        resetFilterStates()

        echoWritePos = 0
        chorusWritePos = 0
        vibratoWritePos = 0
        teleportWritePos = 0
        surroundWritePos = 0
        itdWritePos = 0
        reverbWritePos.fill(0)
    }

    fun reset() {
        flush()

        phase = 0.0
        robotPhase = 0.0
        stutterPhase = 0.0
        wahPhase = 0.0
        vibratoPhase = 0.0
        chorusPhase = 0.0
        phaserLfoPhase = 0.0
        crystalPhase = 0.0
        teleportPhase = 0.0
        eightDAngle = 0.0
        sampleCounter = 0L
    }

    private fun applyDistortion(sample: Double, amount: Double): Double {
        val deg = PI / 180.0
        return (3 + amount) * sample * 20 * deg / (PI + amount * abs(sample))
    }

    private fun biquadProcess(input: Double, state: DoubleArray, coeffs: DoubleArray): Double {
        val b0 = coeffs[0]; val b1 = coeffs[1]; val b2 = coeffs[2]
        val a1 = coeffs[3]; val a2 = coeffs[4]

        val output = b0 * input + b1 * state[0] + b2 * state[1] - a1 * state[2] - a2 * state[3]

        state[1] = state[0]
        state[0] = input
        state[3] = state[2]
        state[2] = output

        return output
    }

    private fun getFractionalDelay(buffer: DoubleArray, writePos: Int, delay: Double): Double {
        val maxLen = buffer.size
        val safeDelay = delay.coerceIn(0.0, maxLen - 2.0)

        var readPosExact = writePos - safeDelay
        if (readPosExact < 0) readPosExact += maxLen

        val readPos1 = readPosExact.toInt() % maxLen
        val readPos2 = (readPos1 + 1) % maxLen
        val fraction = readPosExact - readPosExact.toInt()

        return buffer[readPos1] * (1.0 - fraction) + buffer[readPos2] * fraction
    }

    private fun computeLowpassTo(out: DoubleArray, freq: Double, q: Double) {
        val w0 = 2.0 * PI * freq / sampleRate
        val alpha = sin(w0) / (2.0 * q)
        val cosw0 = cos(w0)

        val b0 = (1 - cosw0) / 2
        val b1 = 1 - cosw0
        val b2 = (1 - cosw0) / 2
        val a0 = 1 + alpha
        val a1 = -2 * cosw0
        val a2 = 1 - alpha

        out[0] = b0 / a0; out[1] = b1 / a0; out[2] = b2 / a0
        out[3] = a1 / a0; out[4] = a2 / a0
    }

    private fun computeHighpassTo(out: DoubleArray, freq: Double, q: Double) {
        val w0 = 2.0 * PI * freq / sampleRate
        val alpha = sin(w0) / (2.0 * q)
        val cosw0 = cos(w0)

        val b0 = (1 + cosw0) / 2
        val b1 = -(1 + cosw0)
        val b2 = (1 + cosw0) / 2
        val a0 = 1 + alpha
        val a1 = -2 * cosw0
        val a2 = 1 - alpha

        out[0] = b0 / a0; out[1] = b1 / a0; out[2] = b2 / a0
        out[3] = a1 / a0; out[4] = a2 / a0
    }

    private fun computeBandpassTo(out: DoubleArray, freq: Double, q: Double) {
        val w0 = 2.0 * PI * freq / sampleRate
        val alpha = sin(w0) / (2.0 * q)
        val cosw0 = cos(w0)

        val b0 = alpha
        val b1 = 0.0
        val b2 = -alpha
        val a0 = 1 + alpha
        val a1 = -2 * cosw0
        val a2 = 1 - alpha

        out[0] = b0 / a0; out[1] = b1 / a0; out[2] = b2 / a0
        out[3] = a1 / a0; out[4] = a2 / a0
    }

    private fun computeAllpassTo(out: DoubleArray, freq: Double) {
        val w0 = 2.0 * PI * freq / sampleRate
        val alpha = sin(w0) / (2.0 * 0.707)
        val cosw0 = cos(w0)

        val b0 = 1 - alpha
        val b1 = -2 * cosw0
        val b2 = 1 + alpha
        val a0 = 1 + alpha
        val a1 = -2 * cosw0
        val a2 = 1 - alpha

        out[0] = b0 / a0; out[1] = b1 / a0; out[2] = b2 / a0
        out[3] = a1 / a0; out[4] = a2 / a0
    }

    private fun computeLowShelfTo(out: DoubleArray, freq: Double, gainDb: Double) {
        val A = 10.0.pow(gainDb / 40.0)
        val w0 = 2.0 * PI * freq / sampleRate
        val alpha = sin(w0) / 2.0 * sqrt(2.0)
        val cosw0 = cos(w0)
        val sqrtA2alpha = 2.0 * sqrt(A) * alpha

        val b0 = A * ((A + 1) - (A - 1) * cosw0 + sqrtA2alpha)
        val b1 = 2 * A * ((A - 1) - (A + 1) * cosw0)
        val b2 = A * ((A + 1) - (A - 1) * cosw0 - sqrtA2alpha)
        val a0 = (A + 1) + (A - 1) * cosw0 + sqrtA2alpha
        val a1 = -2 * ((A - 1) + (A + 1) * cosw0)
        val a2 = (A + 1) + (A - 1) * cosw0 - sqrtA2alpha

        out[0] = b0 / a0; out[1] = b1 / a0; out[2] = b2 / a0
        out[3] = a1 / a0; out[4] = a2 / a0
    }

    private fun computeHighShelfTo(out: DoubleArray, freq: Double, gainDb: Double) {
        val A = 10.0.pow(gainDb / 40.0)
        val w0 = 2.0 * PI * freq / sampleRate
        val alpha = sin(w0) / 2.0 * sqrt(2.0)
        val cosw0 = cos(w0)
        val sqrtA2alpha = 2.0 * sqrt(A) * alpha

        val b0 = A * ((A + 1) + (A - 1) * cosw0 + sqrtA2alpha)
        val b1 = -2 * A * ((A - 1) + (A + 1) * cosw0)
        val b2 = A * ((A + 1) + (A - 1) * cosw0 - sqrtA2alpha)
        val a0 = (A + 1) - (A - 1) * cosw0 + sqrtA2alpha
        val a1 = 2 * ((A - 1) - (A + 1) * cosw0)
        val a2 = (A + 1) - (A - 1) * cosw0 - sqrtA2alpha

        out[0] = b0 / a0; out[1] = b1 / a0; out[2] = b2 / a0
        out[3] = a1 / a0; out[4] = a2 / a0
    }
}

private class PCMNoiseRandom {
    private var state = 0L
    init { setSeed(kotlin.random.Random.nextLong()) }
    fun setSeed(seed: Long) { state = (seed xor 0x5DEECE66DL) and ((1L shl 48) - 1) }
    private fun next(bits: Int): Long {
        state = (state * 0x5DEECE66DL + 0xBL) and ((1L shl 48) - 1)
        return state ushr (48 - bits)
    }
    fun nextDouble(): Double = ((next(26) shl 27) + next(27)).toDouble() / (1L shl 53).toDouble()
}
