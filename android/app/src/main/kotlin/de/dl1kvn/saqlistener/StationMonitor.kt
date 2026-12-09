package de.dl1kvn.saqlistener

import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.roundToInt

/** A VLF transmitter inside the receivable range (5–24 kHz). */
class Station(val call: String, val hz: Double, val siteDe: String, val siteEn: String)

/**
 * Watches the known VLF transmitters in the raw input spectrum: SNR per station, once per
 * second, and a 24-hour history with one point per 10 s. The content of the military MSK
 * stations is encrypted; only presence and level can be measured.
 */
class StationMonitor {
    companion object {
        /** Stations at least ~200 Hz apart, so each can be measured on its own. */
        val STATIONS = listOf(
            Station("JXN", 16400.0, "Noviken, Norwegen", "Noviken, Norway"),
            Station("VTX", 17000.0, "Vijayanarayanam, Indien", "Vijayanarayanam, India"),
            Station("SAQ", 17200.0, "Grimeton, Schweden (CW, nur an Sendetagen)", "Grimeton, Sweden (CW, special days only)"),
            Station("RDL", 18100.0, "Krasnodar, Russland", "Krasnodar, Russia"),
            Station("HWU", 18300.0, "Rosnay, Frankreich", "Rosnay, France"),
            Station("GQD", 19580.0, "Anthorn, England", "Anthorn, UK"),
            Station("NWC", 19800.0, "Exmouth, Australien", "Exmouth, Australia"),
            Station("ICV", 20270.0, "Tavolara, Italien", "Tavolara, Italy"),
            Station("FTA", 20900.0, "Sainte-Assise, Frankreich", "Sainte-Assise, France"),
            Station("NPM", 21400.0, "Lualualei, Hawaii", "Lualualei, Hawaii"),
            Station("HWU", 21750.0, "Rosnay, Frankreich", "Rosnay, France"),
            Station("GVT", 22100.0, "Skelton, England", "Skelton, UK"),
            Station("DHO38", 23400.0, "Rhauderfehn, Deutschland", "Rhauderfehn, Germany"),
        )

        const val ON_AIR_DB = 6f
        const val POINT_SECONDS = 10
        const val HISTORY = 24 * 3600 / POINT_SECONDS // 8640 points = 24 h

        private const val BIN_HZ = SaqDsp.FS / SaqDsp.FFT_SIZE
        private const val SIGNAL_HZ = 100.0 // MSK 200 Bd: tones at ±50 Hz
        private const val NOISE_FROM_HZ = 300.0
        private const val NOISE_TO_HZ = 800.0
        private const val KEEP_OUT_HZ = 160.0 // around other stations, for the noise estimate
    }

    private val n = STATIONS.size
    private val signalBins = Array(n) { IntArray(0) }
    private val noiseBins = Array(n) { IntArray(0) }

    init {
        for ((i, st) in STATIONS.withIndex()) {
            signalBins[i] = binsWhere { abs(it - st.hz) <= SIGNAL_HZ }
            noiseBins[i] = binsWhere { f ->
                val d = abs(f - st.hz)
                d in NOISE_FROM_HZ..NOISE_TO_HZ && f < 23900 &&
                    STATIONS.none { o -> o !== st && abs(f - o.hz) < KEEP_OUT_HZ }
            }
        }
    }

    private fun binsWhere(p: (Double) -> Boolean) =
        (0 until SaqDsp.NBINS).filter { p(it * BIN_HZ) }.toIntArray()

    /** Smoothed SNR in dB (about 5 s time constant). */
    private val snr = FloatArray(n) { -20f }
    private val ratio = DoubleArray(n) { 0.0 }
    private var primed = false

    private val history = Array(n) { FloatArray(HISTORY) { Float.NaN } }
    private var head = 0 // next point to write
    private val acc = DoubleArray(n)
    private var accCount = 0
    private var pointStart = 0L

    /** Feed one spectrum (dBFS per bin, as from [SaqDsp.spectrumDb]); call about once a second. */
    @Synchronized
    fun update(specDb: FloatArray, nowMs: Long = System.currentTimeMillis()) {
        val tmp = DoubleArray(64)
        for (i in 0 until n) {
            var sig = 0.0
            for (b in signalBins[i]) sig += 10.0.pow(specDb[b] / 10.0)
            val nb = noiseBins[i]
            for (k in nb.indices) tmp[k] = specDb[nb[k]].toDouble()
            java.util.Arrays.sort(tmp, 0, nb.size)
            val noisePerBin = 10.0.pow(tmp[nb.size / 2] / 10.0)
            val r = max(sig / (noisePerBin * signalBins[i].size) - 1.0, 1e-3)
            ratio[i] = if (primed) ratio[i] + 0.2 * (r - ratio[i]) else r
            snr[i] = (10 * log10(ratio[i])).toFloat().coerceIn(-20f, 80f)
        }
        primed = true

        // history: gaps (receiver off) stay NaN
        if (pointStart == 0L) pointStart = nowMs
        val elapsed = (nowMs - pointStart) / 1000 / POINT_SECONDS
        if (elapsed >= 1) {
            if (accCount > 0) {
                for (i in 0 until n) history[i][head] = (acc[i] / accCount).toFloat()
                head = (head + 1) % HISTORY
            }
            val gaps = minOf(elapsed - 1, HISTORY.toLong()).toInt()
            repeat(gaps) {
                for (i in 0 until n) history[i][head] = Float.NaN
                head = (head + 1) % HISTORY
            }
            acc.fill(0.0)
            accCount = 0
            pointStart += elapsed * POINT_SECONDS * 1000
        }
        for (i in 0 until n) acc[i] += snr[i]
        accCount++
    }

    /** Receiver stopped: forget the smoothing state, keep the history. */
    @Synchronized
    fun pause() {
        primed = false
    }

    fun snr(i: Int): Float = snr[i]

    /**
     * State for the UI: one map per station. [points] newest history points (10 s each)
     * for every station, or only for station [only] when given (others get none).
     */
    @Synchronized
    fun snapshot(points: Int, only: Int? = null, running: Boolean): List<Map<String, Any>> {
        val p = points.coerceIn(0, HISTORY)
        return STATIONS.mapIndexed { i, st ->
            val h = FloatArray(if (only == null || only == i) p else 0)
            for (k in h.indices) h[k] = history[i][((head - h.size + k) % HISTORY + HISTORY) % HISTORY]
            mapOf(
                "call" to st.call,
                "hz" to st.hz,
                "site" to Lang.t(st.siteDe, st.siteEn),
                "snr" to if (running && primed) (snr[i] * 10).roundToInt() / 10.0 else Double.NaN,
                "onAir" to (running && primed && snr[i] >= ON_AIR_DB),
                "history" to h,
            )
        }
    }
}
