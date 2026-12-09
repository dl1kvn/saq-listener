package de.dl1kvn.saqlistener

import android.content.Context
import java.io.File

/**
 * KI-CW-Decoder DeepCW (libcwdeep.so, aus qlogger_ui übernommen; Modell von
 * github.com/e04/deepcw-engine, MIT). Liest das demodulierte NF-Signal und liefert Text.
 *
 * Ein Kanal mit dem breiten Modell ("focus"), der auf die Tonhöhe des Signals
 * gestellt wird. Thread-sicher: process() kommt aus dem Audio-Thread, der Rest
 * aus dem UI-Thread.
 */
class CwDecoder private constructor(private var handle: Long, private val channel: Int) {
    companion object {
        init {
            System.loadLibrary("cwdeep")
        }

        private const val MODEL_DIR = "deepcw"
        private val MODELS = listOf("model.onnx", "model_narrow.onnx")

        @JvmStatic private external fun nativeCreate(rate: Int, dir: String): Long
        @JvmStatic private external fun nativeDestroy(h: Long)
        @JvmStatic private external fun nativeOpenFocus(h: Long, hz: Float): Int
        @JvmStatic private external fun nativeRetune(h: Long, id: Int, hz: Float)
        @JvmStatic private external fun nativeProcess(h: Long, buf: FloatArray, n: Int)
        @JvmStatic private external fun nativeTakeText(h: Long, id: Int): String
        @JvmStatic private external fun nativeLastError(): String

        /** Lädt ONNX Runtime und die Modelle (dauert etwa eine Sekunde). Wirft bei Fehler. */
        fun create(context: Context, sampleRate: Int, pitchHz: Float): CwDecoder {
            val dir = unpackModels(context)
            val h = nativeCreate(sampleRate, dir)
            if (h == 0L) throw IllegalStateException(nativeLastError().ifBlank { "unbekannter Fehler" })
            val id = nativeOpenFocus(h, pitchHz)
            if (id == 0) {
                nativeDestroy(h)
                throw IllegalStateException(Lang.t("Kanal lässt sich nicht öffnen", "Cannot open channel"))
            }
            return CwDecoder(h, id)
        }

        /** Packt die Modelle beim ersten Mal (oder nach einem Update) aus. */
        private fun unpackModels(context: Context): String {
            val dir = File(context.filesDir, MODEL_DIR).apply { mkdirs() }
            for (name in MODELS) {
                val out = File(dir, name)
                val size = context.assets.openFd("$MODEL_DIR/$name").use { it.length }
                if (out.exists() && out.length() == size) continue
                context.assets.open("$MODEL_DIR/$name").use { input ->
                    out.outputStream().use { input.copyTo(it) }
                }
            }
            return dir.absolutePath
        }
    }

    private val lock = Any()

    @Volatile var pitchHz = 0f
        private set

    fun process(buf: FloatArray, n: Int) = synchronized(lock) {
        if (handle != 0L) nativeProcess(handle, buf, n)
    }

    fun retune(hz: Float) = synchronized(lock) {
        if (handle != 0L) {
            nativeRetune(handle, channel, hz)
            pitchHz = hz
        }
    }

    fun takeText(): String = synchronized(lock) {
        if (handle == 0L) "" else nativeTakeText(handle, channel)
    }

    fun close() = synchronized(lock) {
        if (handle != 0L) nativeDestroy(handle)
        handle = 0L
    }
}

/**
 * Folgt der stärksten Linie im Durchlassbereich und stellt den Decoder auf
 * ihre Tonhöhe (Abstand zum LO). Ohne deutliches Signal bleibt die Filtermitte.
 */
class PitchTracker {
    private var smoothed = Double.NaN

    /** [spectrumDb] = Spektrum des Eingangs (0..fs/2), liefert die Ton-Frequenz in Hz. */
    fun update(spectrumDb: FloatArray, loHz: Double, filterBw: Int): Double {
        val (lowOff, highOff) = when (filterBw) {
            0 -> 560.0 to 860.0
            1 -> 200.0 to 1200.0
            else -> 300.0 to 2700.0
        }
        val centre = (lowOff + highOff) / 2
        val binHz = SaqDsp.FS / SaqDsp.FFT_SIZE
        val first = ((loHz + lowOff) / binHz).toInt().coerceIn(1, spectrumDb.size - 1)
        val last = ((loHz + highOff) / binHz).toInt().coerceIn(first, spectrumDb.size - 2)
        var best = first
        for (i in first..last) if (spectrumDb[i] > spectrumDb[best]) best = i
        val sorted = spectrumDb.copyOf().apply { sort() }
        val floor = sorted[sorted.size / 2]
        if (spectrumDb[best] - floor < 12f) {
            if (smoothed.isNaN()) smoothed = centre
            return smoothed
        }
        // Parabel durch die drei Nachbarn: Peak feiner als ein Bin
        val a = spectrumDb[best - 1].toDouble()
        val b = spectrumDb[best].toDouble()
        val c = spectrumDb[best + 1].toDouble()
        val den = a - 2 * b + c
        val frac = if (den != 0.0) (0.5 * (a - c) / den).coerceIn(-0.5, 0.5) else 0.0
        val tone = (best + frac) * binHz - loHz
        smoothed = if (smoothed.isNaN() || kotlin.math.abs(tone - smoothed) > 150) tone
        else smoothed + 0.2 * (tone - smoothed)
        return smoothed
    }

    fun reset() {
        smoothed = Double.NaN
    }
}

/**
 * Eingebautes Testsignal: "VVV VVV DE SAQ" in Morse auf 17,2 kHz mit etwas
 * Rauschen, wird statt (bzw. zusätzlich zum) Antennensignal eingespeist.
 */
class TestSignal {
    private val fs = SaqDsp.FS
    private val keying: BooleanArray
    private val samplesPerDot = (fs * 1.2 / 14).toInt() // 14 WPM
    private var n = 0L
    private var level = 0f
    private val rnd = java.util.Random(1)
    // weak MSK carriers for the VLF station monitor
    private val dho38 = Msk(23400.0, 0.004, fs, 2)
    private val gqd = Msk(19580.0, 0.0015, fs, 3)

    init {
        val morse = mapOf('V' to "...-", 'D' to "-..", 'E' to ".", 'S' to "...", 'A' to ".-", 'Q' to "--.-")
        val units = ArrayList<Boolean>()
        for (word in "VVV VVV DE SAQ".split(' ')) {
            for (ch in word) {
                for (sym in morse.getValue(ch)) {
                    repeat(if (sym == '.') 1 else 3) { units.add(true) }
                    units.add(false)
                }
                repeat(2) { units.add(false) }
            }
            repeat(4) { units.add(false) }
        }
        repeat(14) { units.add(false) } // Pause vor der Wiederholung
        keying = units.toBooleanArray()
    }

    fun mixInto(buf: FloatArray, count: Int) {
        val ramp = 1f / (0.005f * fs.toFloat())
        for (k in 0 until count) {
            val unit = ((n / samplesPerDot) % keying.size).toInt()
            level = if (keying[unit]) minOf(1f, level + ramp) else maxOf(0f, level - ramp)
            val s = 0.02 * level * kotlin.math.sin(2 * Math.PI * 17200.0 * n / fs)
            buf[k] += (s + dho38.next() + gqd.next() + 0.004 * rnd.nextGaussian()).toFloat()
            n++
        }
    }
}

/** Minimum-shift keying with random data, 200 Bd (like the military VLF stations). */
class Msk(private val hz: Double, private val amp: Double, private val fs: Double, seed: Long) {
    private val rnd = java.util.Random(seed)
    private val samplesPerBit = (fs / 200).toInt()
    private var phase = 0.0
    private var count = 0
    private var shift = 50.0

    fun next(): Double {
        if (count++ % samplesPerBit == 0) shift = if (rnd.nextBoolean()) 50.0 else -50.0
        phase += 2 * Math.PI * (hz + shift) / fs
        if (phase > 2 * Math.PI) phase -= 2 * Math.PI
        return amp * kotlin.math.sin(phase)
    }
}
