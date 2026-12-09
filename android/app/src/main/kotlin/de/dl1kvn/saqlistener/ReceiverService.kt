package de.dl1kvn.saqlistener

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager

/** Process-wide receiver state, shared by Activity and Service; survives Activity re-creation. */
object Receiver {
    val dsp = SaqDsp()
    val monitor = StationMonitor()
    private var engine: AudioEngine? = null

    @Synchronized
    fun engine(context: Context): AudioEngine =
        engine ?: AudioEngine(context.applicationContext, dsp).also { engine = it }

    /** Starts audio and the foreground service. Returns null on success, else an error text. */
    fun start(context: Context, source: String, device: Int?): String? {
        val err = engine(context).start(source, device)
        if (err == null) ReceiverService.start(context)
        return err
    }

    fun stop(context: Context) {
        engine(context).stop()
        ReceiverService.stop(context)
    }

    // ---- CW decoder ----
    private val tracker = PitchTracker()
    @Volatile private var decoderWanted = false

    /** off, loading, on or "error: …" */
    @Volatile var decoderState = "off"
        private set

    fun setDecoder(context: Context, on: Boolean) {
        decoderWanted = on
        val eng = engine(context)
        if (!on) {
            val d = eng.decoder
            eng.decoder = null
            d?.close()
            if (decoderState != "loading") decoderState = "off"
            return
        }
        if (eng.decoder != null || decoderState == "loading") return
        decoderState = "loading"
        tracker.reset()
        Thread({
            decoderState = try {
                val d = CwDecoder.create(context.applicationContext, SaqDsp.FS.toInt(),
                    if (dsp.filterBw == 2) 1500f else 700f)
                if (decoderWanted) {
                    eng.decoder = d
                    "on"
                } else {
                    d.close()
                    "off"
                }
            } catch (e: Throwable) {
                android.util.Log.e("SAQListener", "decoder", e)
                "error: ${e.message}"
            }
        }, "SAQListener-decoder-init").start()
    }

    /** Called with each spectrum frame: keep the decoder on the signal's pitch. */
    fun trackPitch(context: Context, spectrumDb: FloatArray) {
        val d = engine(context).decoder ?: return
        val tone = tracker.update(spectrumDb, dsp.loFrequency, dsp.filterBw)
        if (kotlin.math.abs(tone - d.pitchHz) > 15) d.retune(tone.toFloat())
    }

    fun setTestSignal(context: Context, on: Boolean) {
        engine(context).testSignal = if (on) TestSignal() else null
    }

    /** Call after LO/filter changes so the notification text follows. */
    fun stateChanged() = ReceiverService.instance?.scheduleUpdate()
}

/**
 * Foreground service (type "microphone") that keeps reception alive while the app is in
 * the background or the screen is off. The audio itself runs in [AudioEngine].
 */
class ReceiverService : Service() {
    companion object {
        private const val CHANNEL_ID = "reception"
        private const val NOTIFICATION_ID = 1
        private const val ACTION_STOP = "de.dl1kvn.saqlistener.STOP"

        @Volatile var instance: ReceiverService? = null
            private set

        fun start(context: Context) {
            val i = Intent(context, ReceiverService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(i)
            else context.startService(i)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, ReceiverService::class.java))
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var wakeLock: PowerManager.WakeLock? = null
    private val updater = Runnable { notifyManager().notify(NOTIFICATION_ID, buildNotification()) }

    // VLF station monitor: one measurement per second while the receiver runs.
    private val monitorSpec = FloatArray(SaqDsp.NBINS)
    private val monitorTick = object : Runnable {
        override fun run() {
            if (Receiver.engine(this@ReceiverService).running) {
                Receiver.dsp.spectrumDb(monitorSpec)
                Receiver.monitor.update(monitorSpec)
            } else {
                Receiver.monitor.pause()
            }
            handler.postDelayed(this, 1000)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        Lang.init(this)
        super.onCreate()
        instance = this
        handler.postDelayed(monitorTick, 2000)
        createChannel()
        // If the audio loop dies (error, device unplugged), take the service down with it.
        Receiver.engine(this).onStopped = {
            handler.post { if (!Receiver.engine(this).running) stopSelf() }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            Receiver.engine(this).stop()
            stopSelf()
            return START_NOT_STICKY
        }
        val notification = buildNotification()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            // e.g. ForegroundServiceStartNotAllowedException: audio keeps running while visible
            android.util.Log.e("SAQListener", "startForeground failed", e)
            stopSelf()
            return START_NOT_STICKY
        }
        if (wakeLock == null) {
            wakeLock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "SAQListener:reception")
                .apply { setReferenceCounted(false); acquire() }
        }
        // Not sticky: after a process kill the audio state is gone, don't come back empty.
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(updater)
        handler.removeCallbacks(monitorTick)
        Receiver.monitor.pause()
        Receiver.engine(this).onStopped = null
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        instance = null
        super.onDestroy()
    }

    fun scheduleUpdate() {
        handler.removeCallbacks(updater)
        handler.postDelayed(updater, 300) // debounce while dragging
    }

    private fun notifyManager() = getSystemService(NotificationManager::class.java)

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val ch = NotificationChannel(CHANNEL_ID, Lang.t("Empfang", "Reception"), NotificationManager.IMPORTANCE_LOW).apply {
            description = Lang.t("Zeigt an, dass der VLF-Empfang im Hintergrund läuft", "Shows that VLF reception is running in the background")
            setShowBadge(false)
        }
        notifyManager().createNotificationChannel(ch)
    }

    private fun buildNotification(): Notification {
        val dsp = Receiver.dsp
        val bw = intArrayOf(300, 1000, 2400)[dsp.filterBw]
        val centre = if (dsp.filterBw == 2) 1500 else 700
        val rx = (dsp.loFrequency + centre).toInt()
        val text = Lang.t("Empfang %,d Hz · BW %d Hz · LO %,d Hz", "RX %,d Hz · BW %d Hz · LO %,d Hz")
            .format(if (Lang.german) java.util.Locale.GERMANY else java.util.Locale.US, rx, bw, dsp.loFrequency.toInt()) +
            if (dsp.muted) Lang.t(" · stumm", " · muted") else ""

        val piFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            piFlags
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, ReceiverService::class.java).setAction(ACTION_STOP), piFlags
        )

        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CHANNEL_ID)
        else Notification.Builder(this)
        b.setSmallIcon(R.drawable.ic_stat_receiver)
            .setContentTitle(Lang.t("SAQ Listener empfängt", "SAQ Listener receiving"))
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_SERVICE)
            .addAction(
                Notification.Action.Builder(null, Lang.t("Stopp", "Stop"), stop).build()
            )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return b.build()
    }
}
