package de.dl1kvn.saqlistener

import android.Manifest
import android.os.Build
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "saqrx/control"
        private const val EVENT_CHANNEL = "saqrx/spectrum"
        private const val REQ_AUDIO = 4711
        private const val FRAME_MS = 50L // 20 fps, like the 50 ms timer of the original
    }

    private val dsp get() = Receiver.dsp
    private lateinit var engine: AudioEngine
    private var alive = true
    private val handler = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var pendingStart: Pair<MethodCall, MethodChannel.Result>? = null
    private val spectrum = FloatArray(SaqDsp.NBINS)

    private val ticker = object : Runnable {
        override fun run() {
            val s = sink ?: return
            if (!alive) return
            dsp.spectrumDb(spectrum)
            val overload = dsp.overload
            dsp.overload = false
            Receiver.trackPitch(applicationContext, spectrum)
            val decoder = engine.decoder
            s.success(
                mapOf(
                    "spectrum" to spectrum.copyOf(),
                    "overload" to overload,
                    "cpu" to engine.cpuLoad.toDouble(),
                    "running" to engine.running,
                    "error" to engine.lastError,
                    "cw" to (decoder?.takeText() ?: ""),
                    "decoder" to Receiver.decoderState,
                    "pitch" to (decoder?.pitchHz ?: 0f).toDouble(),
                )
            )
            handler.postDelayed(this, FRAME_MS)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        Lang.init(this)
        super.configureFlutterEngine(flutterEngine)
        volumeControlStream = Receiver.engine(applicationContext).volumeStream
        engine = Receiver.engine(applicationContext)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val missing = missingPermissions()
                    if (missing.isEmpty()) doStart(call, result)
                    else {
                        pendingStart = call to result
                        requestPermissions(missing, REQ_AUDIO)
                    }
                }
                "stop" -> {
                    Receiver.stop(applicationContext)
                    result.success(null)
                }
                "setLo" -> {
                    dsp.setLoFreq(call.argument<Double>("hz")!!)
                    Receiver.stateChanged()
                    result.success(state())
                }
                "setFilter" -> {
                    dsp.setFilter(call.argument<Int>("bw")!!)
                    Receiver.stateChanged()
                    result.success(state())
                }
                "setGain" -> {
                    dsp.setGainStep(call.argument<Int>("step")!!)
                    result.success(state())
                }
                "setMuted" -> {
                    dsp.muted = call.argument<Boolean>("muted")!!
                    Receiver.stateChanged()
                    result.success(state())
                }
                "saqDefaults" -> {
                    dsp.setSaqDefaults()
                    Receiver.stateChanged()
                    result.success(state())
                }
                "setDecoder" -> {
                    Receiver.setDecoder(applicationContext, call.argument<Boolean>("on")!!)
                    result.success(state())
                }
                "setTestSignal" -> {
                    Receiver.setTestSignal(applicationContext, call.argument<Boolean>("on")!!)
                    result.success(state())
                }
                "setOutput" -> {
                    val mode = call.argument<String>("mode")!!
                    val restart = engine.running && engine.outputNeedsRestart(mode)
                    engine.outputMode = mode
                    volumeControlStream = engine.volumeStream
                    if (restart) {
                        engine.stop()
                        Receiver.start(applicationContext, engine.lastSource, engine.lastDevice)
                    }
                    result.success(state())
                }
                "routedOutput" -> result.success(engine.routedOutput())
                "saveInput" -> {
                    engine.saveInput(call.argument<String>("source")!!, call.argument<Int>("device"))
                    result.success(null)
                }
                "savedInput" -> result.success(engine.savedInput())
                "openInfo" -> {
                    startActivity(android.content.Intent(this, InfoActivity::class.java)
                        .putExtra(InfoActivity.EXTRA_PAGE, call.argument<String>("page"))
                        .putExtra(InfoActivity.EXTRA_DARK, call.argument<Boolean>("dark") ?: true))
                    result.success(null)
                }
                "getPref" -> result.success(
                    getSharedPreferences("saqrx", MODE_PRIVATE)
                        .getString("ui." + call.argument<String>("key")!!, null))
                "setPref" -> {
                    if (call.argument<String>("key") == "lang") {
                        Lang.german = call.argument<String>("value") == "de"
                        Receiver.stateChanged() // refresh the notification text
                    }
                    getSharedPreferences("saqrx", MODE_PRIVATE).edit()
                        .putString("ui." + call.argument<String>("key")!!, call.argument<String>("value"))
                        .apply()
                    result.success(null)
                }
                "getState" -> result.success(state())
                "monitor" -> result.success(
                    Receiver.monitor.snapshot(
                        call.argument<Int>("points") ?: 0, call.argument<Int>("only"), engine.running
                    )
                )
                "inputDevices" -> result.success(engine.inputDevices())
                "unprocessedSupported" -> result.success(engine.unprocessedSupported())
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                sink = events
                handler.removeCallbacks(ticker)
                handler.post(ticker)
            }

            override fun onCancel(arguments: Any?) {
                sink = null
                handler.removeCallbacks(ticker)
            }
        })
    }

    private fun state(): Map<String, Any> = mapOf(
        "lo" to dsp.loFrequency,
        "bw" to dsp.filterBw,
        "gain" to dsp.gainStep,
        "muted" to dsp.muted,
        "running" to engine.running,
        "test" to (engine.testSignal != null),
        "output" to engine.outputMode,
    )

    private fun granted(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    /** Microphone is required; notifications (Android 13+) only make the service visible. */
    private fun missingPermissions(): Array<String> = buildList {
        if (!granted(Manifest.permission.RECORD_AUDIO)) add(Manifest.permission.RECORD_AUDIO)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            !granted(Manifest.permission.POST_NOTIFICATIONS) && !notificationsAsked
        ) add(Manifest.permission.POST_NOTIFICATIONS)
    }.toTypedArray()

    private var notificationsAsked = false

    private fun doStart(call: MethodCall, result: MethodChannel.Result) {
        val source = call.argument<String>("source") ?: AudioEngine.SOURCE_UNPROCESSED
        val device = call.argument<Int>("device")
        val err = Receiver.start(applicationContext, source, device)
        if (err == null) {
            result.success(state())
        } else {
            result.error("AUDIO", err, null)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_AUDIO) return
        notificationsAsked = true
        val (call, result) = pendingStart ?: return
        pendingStart = null
        if (granted(Manifest.permission.RECORD_AUDIO)) doStart(call, result)
        else result.error("PERMISSION", "Mikrofon-Berechtigung wurde verweigert", null)
    }

    // No spectrum frames while invisible: saves battery during background reception.
    override fun onStart() {
        super.onStart()
        if (sink != null) {
            handler.removeCallbacks(ticker)
            handler.post(ticker)
        }
    }

    override fun onStop() {
        handler.removeCallbacks(ticker)
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        alive = false
        sink = null
        handler.removeCallbacks(ticker)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        alive = false
        sink = null
        handler.removeCallbacks(ticker)
        // Reception keeps running in ReceiverService; it is stopped via the UI or the notification.
        super.onDestroy()
    }
}
