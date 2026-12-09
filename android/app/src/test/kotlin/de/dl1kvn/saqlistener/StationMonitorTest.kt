package de.dl1kvn.saqlistener

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StationMonitorTest {
    private fun idx(call: String) = StationMonitor.STATIONS.indexOfFirst { it.call == call }

    /** Runs [seconds] of input through the DSP and the monitor, one update per second. */
    private fun run(seconds: Int, signal: (() -> Double)?): StationMonitor {
        val dsp = SaqDsp().apply { setSaqDefaults() }
        val mon = StationMonitor()
        val rnd = java.util.Random(7)
        val fs = SaqDsp.FS.toInt()
        val buf = FloatArray(480)
        val out = FloatArray(480)
        val spec = FloatArray(SaqDsp.NBINS)
        var t = 1_000_000L
        repeat(seconds) {
            repeat(fs / buf.size) {
                for (k in buf.indices) buf[k] = ((signal?.invoke() ?: 0.0) + 0.004 * rnd.nextGaussian()).toFloat()
                dsp.process(buf, out, buf.size)
            }
            dsp.spectrumDb(spec)
            mon.update(spec, t)
            t += 1000
        }
        return mon
    }

    @Test
    fun detectsMskStation() {
        val msk = Msk(23400.0, 0.004, SaqDsp.FS, 1)
        val mon = run(25) { msk.next() }
        val snap = mon.snapshot(10, null, running = true)
        for (m in snap) println("${m["call"]} ${m["hz"]} snr=${m["snr"]}")
        assertTrue("DHO38 should be on air", snap[idx("DHO38")]["onAir"] as Boolean)
        assertTrue(mon.snr(idx("DHO38")) > 12)
        assertFalse("GQD must not be on air", snap[idx("GQD")]["onAir"] as Boolean)
        assertTrue("history filled", (snap[0]["history"] as FloatArray).count { !it.isNaN() } >= 1)
    }

    @Test
    fun noiseOnlyNothingOnAir() {
        val mon = run(30, null)
        val snap = mon.snapshot(0, null, running = true)
        for (m in snap) println("noise ${m["call"]} snr=${m["snr"]}")
        assertTrue(snap.none { it["onAir"] as Boolean })
    }
}
