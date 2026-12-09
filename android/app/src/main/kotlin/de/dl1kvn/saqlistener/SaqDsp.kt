/*
 * DSP core of the VLF receiver.
 *
 * Signal chain (all filters are designed at start-up, see [FilterDesign]):
 *   48 kHz real input
 *   -> complex mixer (oscillator at the LO frequency, the LO goes to 0 Hz)
 *   -> low-pass + decimation by 4 -> 12 kHz complex baseband
 *   -> complex band-pass that only passes positive frequencies (upper sideband):
 *      the real part of its output is the audio signal
 *   -> interpolation by 4 -> 48 kHz audio
 * Plus a 1024-point Hann-windowed FFT of the raw input for the spectrum view.
 */
package de.dl1kvn.saqlistener

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.sin
import kotlin.math.sqrt

class SaqDsp {
    companion object {
        const val FS = 48000.0
        const val FFT_SIZE = 1024
        const val NBINS = FFT_SIZE / 2 + 1

        const val DECIM = 4
        const val FS_BB = FS / DECIM

        /** Passband per filter index 0-1-2 (narrow, medium, wide): width and audio centre in Hz. */
        val BANDWIDTH = doubleArrayOf(300.0, 1000.0, 2400.0)
        val CENTRE = doubleArrayOf(700.0, 700.0, 1500.0)

        const val START_LO_FREQ = 16500.0   // SAQ 17.2 kHz at a 700 Hz tone
        const val MIN_LO_FREQ = 5000.0

        /** Highest LO so that the upper passband edge stays 150 Hz below Nyquist. */
        val MAX_LO_FREQ = DoubleArray(3) { FS / 2 - (CENTRE[it] + BANDWIDTH[it] / 2) - 150.0 }

        /** Output gain in 10 dB steps. */
        val GAIN_FACTORS = FloatArray(6) { Math.pow(10.0, it / 2.0).toFloat() }
        const val MAX_GAIN_STEP = 5

        private const val SPECTRUM_AVG = 0.3f
        private const val OVERLOAD_LEVEL = 0.89f // about 1 dB below full scale
        private const val TWO_PI = 2.0 * PI

        /** Level of the demodulated signal relative to the input tone. */
        private const val OUT_SCALE = 1.0f
    }

    // ---- control parameters (written from UI thread) ----
    @Volatile var loFrequency = START_LO_FREQ
        private set
    @Volatile var filterBw = 1          // 0-1-2 => narrow, medium, wide
        private set
    @Volatile var gainStep = 2
        private set
    @Volatile private var gainFactor = GAIN_FACTORS[2]
    /** Output muted: DSP and spectrum keep running, only the audio output is silent. */
    @Volatile var muted = false

    // ---- results (read from UI thread) ----
    @Volatile var overload = false
    private val plotMag = FloatArray(NBINS)
    private val plotLock = Any()

    // ---- oscillator: rotating phasor (cos, sin), renormalised now and then ----
    private var oscC = 1.0
    private var oscS = 0.0
    private var stepC = 1.0
    private var stepS = 0.0
    private var stepFreq = Double.NaN
    private var renorm = 0

    // ---- decimation: complex history at 48 kHz, stored twice to avoid wrapping ----
    private val lp = FilterDesign.antiAlias
    private val nLp = lp.size
    private val decRe = FloatArray(2 * nLp)
    private val decIm = FloatArray(2 * nLp)
    private var decPos = 0
    private var phase = 0

    // ---- band-pass at 12 kHz (history stored twice as well) ----
    private val maxBp = FilterDesign.bandpass.maxOf { it.re.size }
    private val bbRe = FloatArray(2 * maxBp)
    private val bbIm = FloatArray(2 * maxBp)
    private var bbPos = 0

    // ---- interpolation: real audio history at 12 kHz ----
    private val nTaps = nLp / DECIM
    private val audio = FloatArray(2 * nTaps)
    private var audioPos = 0

    // ---- spectrum ----
    private var fftPos = 0
    private val fftRe = FloatArray(FFT_SIZE)
    private val fftIm = FloatArray(FFT_SIZE)
    private val fft = Fft(FFT_SIZE)
    private val window = FloatArray(FFT_SIZE) { (0.5 - 0.5 * cos(TWO_PI * it / FFT_SIZE)).toFloat() }

    // ---------------------------------------------------------------- controls

    fun setLoFreq(freq: Double) {
        loFrequency = freq.coerceIn(MIN_LO_FREQ, MAX_LO_FREQ[filterBw])
    }

    fun setFilter(bw: Int) {
        filterBw = bw.coerceIn(0, 2)
        setLoFreq(loFrequency) // keep the passband below Nyquist
    }

    fun setGainStep(step: Int) {
        gainStep = step.coerceIn(0, MAX_GAIN_STEP)
        gainFactor = GAIN_FACTORS[gainStep]
    }

    fun setSaqDefaults() {
        setFilter(1)
        setLoFreq(START_LO_FREQ)
    }

    /** Spectrum in dBFS (a full-scale sine reads 0 dB). */
    fun spectrumDb(out: FloatArray) {
        synchronized(plotLock) {
            for (i in 0 until NBINS) {
                val v = maxOf(plotMag[i], 1.0e-9f)
                out[i] = (20.0 * log10(v * (4.0 / FFT_SIZE))).toFloat() // Hann: coherent gain 1/2
            }
        }
    }

    // ---------------------------------------------------------------- processing

    /**
     * Processes [n] mono input samples into [n] mono output samples.
     * [demod] (optional) receives the demodulated signal before gain and mute,
     * for the CW decoder.
     */
    fun process(input: FloatArray, output: FloatArray, n: Int, demod: FloatArray? = null) {
        val f = loFrequency
        if (f != stepFreq) {
            stepFreq = f
            stepC = cos(TWO_PI * f / FS)
            stepS = sin(TWO_PI * f / FS)
        }
        val bp = FilterDesign.bandpass[filterBw]
        val hRe = bp.re
        val hIm = bp.im
        val nBp = hRe.size
        val gain = if (muted) 0f else gainFactor

        for (k in 0 until n) {
            val x = input[k]
            if (abs(x) > OVERLOAD_LEVEL) overload = true

            // mix down: x * e^(-j w t)
            val c = oscC
            val s = oscS
            oscC = c * stepC - s * stepS
            oscS = s * stepC + c * stepS
            if (++renorm >= 4096) {
                renorm = 0
                val g = 1.0 / sqrt(oscC * oscC + oscS * oscS)
                oscC *= g
                oscS *= g
            }
            val re = (x * c).toFloat()
            val im = (-x * s).toFloat()

            decPos = if (decPos == 0) nLp - 1 else decPos - 1
            decRe[decPos] = re; decRe[decPos + nLp] = re
            decIm[decPos] = im; decIm[decPos + nLp] = im

            if (++phase == DECIM) {
                phase = 0

                // low-pass, keep every 4th sample -> 12 kHz
                var bRe = 0f
                var bIm = 0f
                for (j in 0 until nLp) {
                    bRe += lp[j] * decRe[decPos + j]
                    bIm += lp[j] * decIm[decPos + j]
                }

                // complex band-pass, real part only: Re{(a + jb)(h + jg)} = a*h - b*g
                bbPos = if (bbPos == 0) maxBp - 1 else bbPos - 1
                bbRe[bbPos] = bRe; bbRe[bbPos + maxBp] = bRe
                bbIm[bbPos] = bIm; bbIm[bbPos + maxBp] = bIm
                var y = 0f
                for (j in 0 until nBp) {
                    y += hRe[j] * bbRe[bbPos + j] - hIm[j] * bbIm[bbPos + j]
                }

                audioPos = if (audioPos == 0) nTaps - 1 else audioPos - 1
                audio[audioPos] = y; audio[audioPos + nTaps] = y
            }

            // interpolate back to 48 kHz: polyphase branch [phase] of the same low-pass
            var o = 0f
            var j = phase
            var q = audioPos
            while (j < nLp) {
                o += lp[j] * audio[q]
                j += DECIM
                q++
            }
            o *= DECIM * OUT_SCALE

            output[k] = o * gain
            if (demod != null) demod[k] = o

            // spectrum of the raw input
            fftRe[fftPos++] = x
            if (fftPos == FFT_SIZE) {
                fftPos = 0
                for (m in 0 until FFT_SIZE) {
                    fftRe[m] *= window[m]
                    fftIm[m] = 0f
                }
                fft.transform(fftRe, fftIm)
                synchronized(plotLock) {
                    for (m in 0 until NBINS) {
                        val mag = sqrt(fftRe[m] * fftRe[m] + fftIm[m] * fftIm[m])
                        plotMag[m] += SPECTRUM_AVG * (mag - plotMag[m])
                    }
                }
            }
        }
    }
}

/** Window-method FIR design (Kaiser window), computed once at start-up. */
object FilterDesign {
    class Complex(val re: FloatArray, val im: FloatArray)

    /** Stopband attenuation of all filters. */
    private const val ATTEN_DB = 90.0
    private val beta = 0.1102 * (ATTEN_DB - 8.7)

    /**
     * Anti-alias / anti-image low-pass for decimation and interpolation by 4 at 48 kHz:
     * flat to 3 kHz, 90 dB down from 8.5 kHz, so nothing folds into the +-3 kHz baseband.
     * Length is a multiple of 4 for the polyphase interpolator.
     */
    val antiAlias: FloatArray = run {
        val n = roundUp(kaiserLength(5500.0, SaqDsp.FS), SaqDsp.DECIM)
        lowpass(n, 5750.0, SaqDsp.FS)
    }

    /** Complex band-passes at 12 kHz for filter index 0-1-2 (positive frequencies only). */
    val bandpass: List<Complex> = (0..2).map { i ->
        val transition = when (i) { 0 -> 120.0; 1 -> 200.0; else -> 250.0 }
        val n = kaiserLength(transition, SaqDsp.FS_BB) or 1 // odd: integer centre tap
        val h = lowpass(n, SaqDsp.BANDWIDTH[i] / 2, SaqDsp.FS_BB)
        val mid = (n - 1) / 2
        val w = 2 * PI * SaqDsp.CENTRE[i] / SaqDsp.FS_BB
        Complex(
            FloatArray(n) { (h[it] * cos(w * (it - mid))).toFloat() },
            FloatArray(n) { (h[it] * sin(w * (it - mid))).toFloat() },
        )
    }

    private fun roundUp(n: Int, m: Int) = (n + m - 1) / m * m

    /** Kaiser's estimate of the length for [ATTEN_DB] and the given transition width. */
    private fun kaiserLength(transitionHz: Double, fs: Double): Int {
        val dw = 2 * PI * transitionHz / fs
        return Math.ceil((ATTEN_DB - 7.95) / (2.285 * dw)).toInt() + 1
    }

    /** Kaiser-windowed sinc low-pass with its -6 dB point at [cutoffHz], DC gain 1. */
    private fun lowpass(n: Int, cutoffHz: Double, fs: Double): FloatArray {
        val fc = cutoffHz / fs
        val mid = (n - 1) / 2.0
        val i0b = besselI0(beta)
        val h = DoubleArray(n) {
            val t = it - mid
            val sinc = if (abs(t) < 1e-9) 2 * fc else sin(2 * PI * fc * t) / (PI * t)
            val r = t / mid
            sinc * besselI0(beta * sqrt(maxOf(0.0, 1 - r * r))) / i0b
        }
        val sum = h.sum()
        return FloatArray(n) { (h[it] / sum).toFloat() }
    }

    private fun besselI0(x: Double): Double {
        var sum = 1.0
        var term = 1.0
        var k = 1
        while (term > 1e-12 * sum) {
            val q = x / (2 * k)
            term *= q * q
            sum += term
            k++
        }
        return sum
    }
}

/** In-place iterative radix-2 complex FFT. */
class Fft(private val n: Int) {
    private val levels = Integer.numberOfTrailingZeros(n)
    private val cosT = FloatArray(n / 2) { cos(2.0 * PI * it / n).toFloat() }
    private val sinT = FloatArray(n / 2) { sin(2.0 * PI * it / n).toFloat() }
    private val rev = IntArray(n) { Integer.reverse(it) ushr (32 - levels) }

    init {
        require(n > 1 && (n and (n - 1)) == 0) { "FFT size must be a power of 2" }
    }

    fun transform(re: FloatArray, im: FloatArray) {
        for (i in 0 until n) {
            val j = rev[i]
            if (j > i) {
                var t = re[i]; re[i] = re[j]; re[j] = t
                t = im[i]; im[i] = im[j]; im[j] = t
            }
        }
        var size = 2
        while (size <= n) {
            val half = size / 2
            val step = n / size
            var i = 0
            while (i < n) {
                var k = 0
                for (j in i until i + half) {
                    val l = j + half
                    val tre = re[l] * cosT[k] + im[l] * sinT[k]
                    val tim = -re[l] * sinT[k] + im[l] * cosT[k]
                    re[l] = re[j] - tre
                    im[l] = im[j] - tim
                    re[j] += tre
                    im[j] += tim
                    k += step
                }
                i += size
            }
            size *= 2
        }
    }
}
