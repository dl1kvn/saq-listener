package de.dl1kvn.saqlistener

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.os.Build
import android.os.Process
import android.util.Log

/**
 * Full-duplex audio: AudioRecord (mono float, 48 kHz) -> SaqDsp -> AudioTrack.
 * Equivalent to the PortAudio stream + callback of the Windows original.
 */
class AudioEngine(private val context: Context, val dsp: SaqDsp) {
    companion object {
        private const val TAG = "SAQListener"
        private const val FPB = 256
        const val SOURCE_UNPROCESSED = "unprocessed"
        const val SOURCE_VOICE_RECOGNITION = "voice_recognition"
        const val SOURCE_MIC = "mic"
        const val SOURCE_CAMCORDER = "camcorder"
    }

    @Volatile var running = false
        private set
    @Volatile var cpuLoad = 0f
        private set
    @Volatile var lastError: String? = null
        private set

    /** CW decoder fed with the demodulated signal, null when off. */
    @Volatile var decoder: CwDecoder? = null

    /** Built-in test signal mixed into the input, null when off. */
    @Volatile var testSignal: TestSignal? = null

    /** Called on the audio thread when the processing loop has ended. */
    @Volatile var onStopped: (() -> Unit)? = null

    private var thread: Thread? = null
    private var record: AudioRecord? = null
    private var track: AudioTrack? = null

    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    private val prefs = context.getSharedPreferences("saqrx", Context.MODE_PRIVATE)

    /** Where the audio output should go: auto, speaker or jack. Applies live, saved permanently. */
    @Volatile var outputMode = prefs.getString("output", "auto") ?: "auto"
        set(v) {
            field = v
            prefs.edit().putString("output", v).apply()
            applyOutput()
        }

    /**
     * Steers the output, e.g. to the built-in speaker although a headset is
     * plugged in (antenna on the mic contact, listening on the tablet).
     * Some manufacturers ignore this wish; [routedOutput] tells what happened.
     */
    private fun applyOutput() {
        val trk = track ?: return
        val outs = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val wanted = when (outputMode) {
            "speaker" -> outs.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
            "jack" -> outs.firstOrNull {
                it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                    it.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES
            }
            else -> null
        }
        runCatching { trk.preferredDevice = wanted }
    }

    /**
     * Many devices (e.g. Samsung) ignore the preferred speaker for media while a
     * headset is plugged in. Alarm audio, however, always also plays on the
     * speaker, so "speaker" mode plays the receiver audio as alarm stream.
     */
    private fun usageFor(mode: String) =
        if (mode == "speaker") AudioAttributes.USAGE_ALARM else AudioAttributes.USAGE_MEDIA

    private var trackUsage = AudioAttributes.USAGE_MEDIA

    /** True if switching to [mode] needs a new AudioTrack (restart while running). */
    fun outputNeedsRestart(mode: String) = track != null && usageFor(mode) != trackUsage

    /** Volume keys should control this stream. */
    val volumeStream: Int
        get() = if (outputMode == "speaker") AudioManager.STREAM_ALARM else AudioManager.STREAM_MUSIC

    /** Last start parameters, for restarts. */
    var lastSource = "unprocessed"
        private set
    var lastDevice: Int? = null
        private set

    /** Saves the chosen input; the device by type and address, as ids change. */
    fun saveInput(source: String, deviceId: Int?) {
        val d = deviceId?.let { id ->
            audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS).firstOrNull { it.id == id }
        }
        val e = prefs.edit().putString("source", source)
        if (d == null) e.remove("devType").remove("devAddr")
        else e.putInt("devType", d.type).putString("devAddr", d.address)
        e.apply()
    }

    /** Saved input: source and the id of the matching device now present (null = automatic). */
    fun savedInput(): Map<String, Any?> {
        val type = prefs.getInt("devType", -1)
        val addr = prefs.getString("devAddr", "") ?: ""
        val devs = audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS)
            .filter { it.isSource && it.type == type }
        val d = devs.firstOrNull { it.address == addr } ?: devs.firstOrNull()
        return mapOf(
            "source" to (prefs.getString("source", SOURCE_UNPROCESSED) ?: SOURCE_UNPROCESSED),
            "device" to d?.id,
        )
    }

    /** Name of the device the output currently plays on, empty when stopped. */
    fun routedOutput(): String = track?.routedDevice?.let { describe(it) } ?: ""

    fun unprocessedSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
            audioManager.getProperty(AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED) == "true"

    fun inputDevices(): List<Map<String, Any>> =
        audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS)
            .filter { it.isSource }
            .map { mapOf("id" to it.id, "name" to describe(it)) }

    private fun describe(d: AudioDeviceInfo): String {
        val type = when (d.type) {
            AudioDeviceInfo.TYPE_BUILTIN_MIC -> Lang.t("Eingebautes Mikrofon", "Built-in microphone", "Inbyggd mikrofon")
            AudioDeviceInfo.TYPE_WIRED_HEADSET -> Lang.t("Headset (Klinke)", "Headset (jack)", "Headset (uttag)")
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> Lang.t("Kopfhörer (Klinke)", "Headphones (jack)", "Hörlurar (uttag)")
            AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> Lang.t("Lautsprecher", "Speaker", "Högtalare")
            AudioDeviceInfo.TYPE_BUILTIN_EARPIECE -> Lang.t("Hörmuschel", "Earpiece", "Lurhögtalare")
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "Bluetooth"
            AudioDeviceInfo.TYPE_USB_DEVICE -> "USB-Audio"
            AudioDeviceInfo.TYPE_USB_HEADSET -> "USB-Headset"
            AudioDeviceInfo.TYPE_USB_ACCESSORY -> Lang.t("USB-Zubehör", "USB accessory", "USB-tillbehör")
            AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "Bluetooth"
            AudioDeviceInfo.TYPE_LINE_ANALOG -> "Line-In (analog)"
            AudioDeviceInfo.TYPE_LINE_DIGITAL -> "Line-In (digital)"
            AudioDeviceInfo.TYPE_TELEPHONY -> Lang.t("Telefonie", "Telephony", "Telefoni")
            else -> Lang.t("Typ ${d.type}", "Type ${d.type}", "Typ ${d.type}")
        }
        val name = d.productName?.toString().orEmpty()
        val addr = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) d.address.orEmpty() else ""
        return listOf(type, name, addr).filter { it.isNotBlank() }.distinct().joinToString(" · ")
    }

    private fun sourceId(source: String): Int = when (source) {
        SOURCE_UNPROCESSED ->
            if (unprocessedSupported()) MediaRecorder.AudioSource.UNPROCESSED
            else MediaRecorder.AudioSource.VOICE_RECOGNITION
        SOURCE_MIC -> MediaRecorder.AudioSource.MIC
        SOURCE_CAMCORDER -> MediaRecorder.AudioSource.CAMCORDER
        else -> MediaRecorder.AudioSource.VOICE_RECOGNITION
    }

    /** Must only be called with RECORD_AUDIO granted. Returns null on success, else an error text. */
    @SuppressLint("MissingPermission")
    @Synchronized
    fun start(source: String, inputDeviceId: Int?): String? {
        if (running) return null
        stop() // release leftovers of a loop that ended with an error
        lastError = null
        val rate = SaqDsp.FS.toInt()

        val recMin = AudioRecord.getMinBufferSize(
            rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_FLOAT
        )
        if (recMin <= 0) return Lang.t("Eingabeformat $rate Hz/float wird nicht unterstützt ($recMin)", "Input format $rate Hz/float not supported ($recMin)",
            "Ingångsformatet $rate Hz/float stöds inte ($recMin)")
        val rec = try {
            AudioRecord(
                sourceId(source), rate, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_FLOAT, maxOf(recMin, FPB * 4 * 8)
            )
        } catch (e: Exception) {
            return "AudioRecord: ${e.message}"
        }
        if (rec.state != AudioRecord.STATE_INITIALIZED) {
            rec.release()
            return Lang.t("AudioRecord konnte nicht initialisiert werden", "AudioRecord could not be initialised", "AudioRecord kunde inte initieras")
        }
        if (inputDeviceId != null) {
            audioManager.getDevices(AudioManager.GET_DEVICES_INPUTS)
                .firstOrNull { it.id == inputDeviceId }
                ?.let { rec.preferredDevice = it }
        }

        val trkMin = AudioTrack.getMinBufferSize(
            rate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_FLOAT
        )
        val trk = try {
            AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(usageFor(outputMode).also { trackUsage = it })
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setSampleRate(rate)
                        .setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build()
                )
                .setBufferSizeInBytes(maxOf(trkMin, FPB * 4 * 8))
                .setTransferMode(AudioTrack.MODE_STREAM)
                .build()
        } catch (e: Exception) {
            rec.release()
            return "AudioTrack: ${e.message}"
        }

        try {
            rec.startRecording()
            trk.play()
        } catch (e: Exception) {
            rec.release(); trk.release()
            return Lang.t("Start fehlgeschlagen: ${e.message}", "Start failed: ${e.message}", "Start misslyckades: ${e.message}")
        }

        record = rec
        track = trk
        lastSource = source
        lastDevice = inputDeviceId
        applyOutput()
        running = true
        thread = Thread({ loop(rec, trk) }, "SAQListener-audio").apply { start() }
        return null
    }

    private fun loop(rec: AudioRecord, trk: AudioTrack) {
        Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
        val inBuf = FloatArray(FPB)
        val outBuf = FloatArray(FPB)
        val demodBuf = FloatArray(FPB)
        val blockNs = FPB * 1.0e9 / SaqDsp.FS
        try {
            while (running) {
                val n = rec.read(inBuf, 0, FPB, AudioRecord.READ_BLOCKING)
                if (n < 0) {
                    lastError = Lang.t("Lesefehler $n", "Read error $n", "Läsfel $n")
                    Log.e(TAG, "AudioRecord.read: $n")
                    break
                }
                if (n == 0) continue
                val t0 = System.nanoTime()
                testSignal?.mixInto(inBuf, n)
                dsp.process(inBuf, outBuf, n, demodBuf)
                decoder?.process(demodBuf, n)
                val dt = System.nanoTime() - t0
                cpuLoad += 0.05f * ((dt / (blockNs * n / FPB)).toFloat() - cpuLoad)
                trk.write(outBuf, 0, n, AudioTrack.WRITE_BLOCKING)
            }
        } catch (e: Exception) {
            lastError = e.message
            Log.e(TAG, "audio loop", e)
        } finally {
            running = false
            onStopped?.invoke()
        }
    }

    @Synchronized
    fun stop() {
        running = false
        thread?.join(500)
        thread = null
        record?.let { runCatching { it.stop() }; it.release() }
        track?.let { runCatching { it.pause(); it.flush() }; it.release() }
        record = null
        track = null
    }
}
