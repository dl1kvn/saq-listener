package de.dl1kvn.saqlistener

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.log10
import kotlin.math.sin
import kotlin.math.sqrt

class SaqDspTest {
    /** Feeds a sine of [hz] (amplitude [amp]) and returns the output RMS after settling. */
    private fun outRms(dsp: SaqDsp, hz: Double, amp: Double = 0.1): Double {
        val n = SaqDsp.FS.toInt()
        val inp = FloatArray(n) { (amp * sin(2 * PI * hz * it / SaqDsp.FS)).toFloat() }
        val out = FloatArray(n)
        var k = 0
        while (k < n) {
            val len = minOf(256, n - k)
            val a = inp.copyOfRange(k, k + len)
            val b = FloatArray(len)
            dsp.process(a, b, len)
            b.copyInto(out, k)
            k += len
        }
        var s = 0.0
        for (i in n / 2 until n) s += out[i] * out[i]
        return sqrt(s / (n / 2))
    }

    private fun db(x: Double) = 20 * log10(x)

    @Test
    fun saqUpperSidebandPassesImageRejected() {
        for (bw in 0..2) {
            val usb = SaqDsp().apply { setSaqDefaults(); setFilter(bw) }
            val lsb = SaqDsp().apply { setSaqDefaults(); setFilter(bw) }
            val centre = if (bw == 2) 1500.0 else 700.0
            val wanted = outRms(usb, 16500.0 + centre)
            val image = outRms(lsb, 16500.0 - centre)
            println("bw=$bw wanted=${"%.1f".format(db(wanted))} dB image=${"%.1f".format(db(image))} dB " +
                "rejection=${"%.1f".format(db(wanted / image))} dB")
            assertTrue("wanted signal too weak", wanted > 0.05)
            assertTrue("image rejection too low", db(wanted / image) > 40)
        }
    }

    @Test
    fun outOfBandAttenuated() {
        val pass = outRms(SaqDsp().apply { setSaqDefaults() }, 17200.0)
        val off = outRms(SaqDsp().apply { setSaqDefaults() }, 19000.0)
        println("pass=${db(pass)} off=${db(off)}")
        assertTrue(db(pass / off) > 50)
    }

    @Test
    fun spectrumPeakAtInputFrequency() {
        val dsp = SaqDsp()
        outRms(dsp, 17200.0, amp = 0.5)
        val spec = FloatArray(SaqDsp.NBINS)
        dsp.spectrumDb(spec)
        val peak = spec.indices.maxByOrNull { spec[it] }!!
        val expectedBin = (17200.0 / (SaqDsp.FS / SaqDsp.FFT_SIZE)).toInt()
        println("peak bin $peak (${spec[peak]} dB), expected ~$expectedBin")
        assertTrue(peak in expectedBin - 1..expectedBin + 1)
        // amplitude 0.5 => about -6 dB with Hann scaling (scalloping up to -1.4 dB)
        assertEquals(-6.0, spec[peak].toDouble(), 2.0)
    }

    @Test
    fun receivesNear24kHz() {
        val dsp = SaqDsp().apply { setFilter(0); setLoFreq(23000.0) }
        val wanted = outRms(dsp, 23700.0)
        println("23.7 kHz: ${db(wanted)} dB")
        assertTrue(wanted > 0.05)
    }

    @Test
    fun loClampedPerFilter() {
        val dsp = SaqDsp()
        dsp.setFilter(2); dsp.setLoFreq(30000.0)
        assertEquals(21150.0, dsp.loFrequency, 0.0)
        dsp.setFilter(0); dsp.setLoFreq(-5.0)
        assertEquals(5000.0, dsp.loFrequency, 0.0)
    }
}
