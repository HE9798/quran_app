package org.werdoftheday.app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.IntentFilter
import android.graphics.BitmapFactory
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.VolumeProvider
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import org.json.JSONArray
import org.json.JSONObject

/**
 * The adhan, played by the app itself so it can have its own volume
 * (a notification sound always plays at the phone's full alarm volume).
 *
 * The app sends the planned adhans with [AdhanAlarms.replaceAll]. They are
 * saved, so [AdhanBootReceiver] can plan them again after a restart or an
 * update. At prayer time [AdhanAlarmReceiver] starts [AdhanService], which
 * shows the prayer notification (with a Stop button) and plays the adhan.
 * If Android doesn't let the service start, the notification rings with the
 * adhan as its own sound instead, the way it worked before, so it is never
 * lost.
 */
object AdhanAlarms {
    private const val PREFS = "werd_adhan"
    private const val KEY_EVENTS = "events"
    private const val KEY_IDS = "ids"

    fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    // ---- settings sent by the app
    fun volume(context: Context) = prefs(context).getFloat("volume", 1f)
    fun vibrate(context: Context) = prefs(context).getBoolean("vibrate", true)
    fun accent(context: Context) = prefs(context).getInt("accent", 0xFF12685E.toInt())
    fun string(context: Context, key: String, fallback: String) =
        prefs(context).getString("s_$key", null) ?: fallback

    fun setSettings(context: Context, volume: Float?, vibrate: Boolean?, accent: Int?, strings: Map<String, String>) {
        val e = prefs(context).edit()
        if (volume != null) e.putFloat("volume", volume.coerceIn(0f, 1f))
        if (vibrate != null) e.putBoolean("vibrate", vibrate)
        if (accent != null) e.putInt("accent", accent)
        strings.forEach { (k, v) -> e.putString("s_$k", v) }
        e.apply()
    }

    private fun intentFor(context: Context, e: AdhanEvent?, id: Int): PendingIntent {
        val intent = Intent(context, AdhanAlarmReceiver::class.java)
            .setAction("werd.adhan.$id")
        e?.putInto(intent)
        return PendingIntent.getBroadcast(
            context, id, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
    }

    /** Replaces every planned adhan with [events] and saves them. */
    fun replaceAll(context: Context, events: List<AdhanEvent>) {
        val saved = JSONArray()
        events.forEach { saved.put(it.toJson()) }
        prefs(context).edit().putString(KEY_EVENTS, saved.toString()).apply()
        schedule(context, events)
    }

    /** After a restart or an update: plans the saved adhans again. */
    fun restore(context: Context) {
        val raw = prefs(context).getString(KEY_EVENTS, null) ?: return
        val events = runCatching {
            val list = JSONArray(raw)
            (0 until list.length()).map { AdhanEvent.fromJson(list.getJSONObject(it)) }
        }.getOrNull() ?: return
        schedule(context, events)
    }

    private fun schedule(context: Context, events: List<AdhanEvent>) {
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val prefs = prefs(context)
        (prefs.getString(KEY_IDS, "") ?: "").split(",").filter { it.isNotBlank() }.forEach {
            val id = it.toIntOrNull() ?: return@forEach
            manager.cancel(intentFor(context, null, id))
        }
        val now = System.currentTimeMillis()
        val exact = Build.VERSION.SDK_INT < 31 || manager.canScheduleExactAlarms()
        val ids = mutableListOf<Int>()
        for (e in events) {
            if (e.at <= now) continue
            val pi = intentFor(context, e, e.id)
            if (exact) manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, e.at, pi)
            else manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, e.at, pi)
            ids.add(e.id)
        }
        prefs.edit().putString(KEY_IDS, ids.joinToString(",")).apply()
    }
}

/** One planned adhan: notification id, time (ms since 1970), texts and the sound file. */
data class AdhanEvent(val id: Int, val at: Long, val title: String, val body: String, val res: String) {
    fun toJson(): JSONObject = JSONObject()
        .put("id", id).put("at", at).put("title", title).put("body", body).put("res", res)

    fun putInto(intent: Intent): Intent = intent
        .putExtra("id", id).putExtra("title", title).putExtra("body", body).putExtra("res", res)

    companion object {
        fun fromJson(o: JSONObject) = AdhanEvent(
            o.getInt("id"), o.getLong("at"), o.getString("title"), o.getString("body"), o.getString("res")
        )

        fun fromIntent(intent: Intent): AdhanEvent? {
            val res = intent.getStringExtra("res") ?: return null
            return AdhanEvent(
                intent.getIntExtra("id", 1), 0L,
                intent.getStringExtra("title") ?: "", intent.getStringExtra("body") ?: "", res
            )
        }
    }
}

/** The phone restarted or the app was updated: plan the saved adhans again. */
class AdhanBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = AdhanAlarms.restore(context)
}

/** Prayer time: start the player, or ring the old way if Android won't allow it. */
class AdhanAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val event = AdhanEvent.fromIntent(intent) ?: return
        val started = runCatching { AdhanService.start(context, event, test = false) }.isSuccess
        if (!started) AdhanService.ringTheOldWay(context, event)
    }
}

class AdhanService : Service() {

    companion object {
        private const val ACTION_PLAY = "werd.adhan.PLAY"
        private const val ACTION_STOP = "werd.adhan.STOP"
        private const val ACTION_DISMISSED = "werd.adhan.DISMISSED"
        const val EXTRA_STOP = "werd_stop_adhan"

        @Volatile
        var instance: AdhanService? = null

        fun start(context: Context, event: AdhanEvent, test: Boolean) {
            val intent = event.putInto(Intent(context, AdhanService::class.java))
                .setAction(ACTION_PLAY)
                .putExtra("test", test)
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent)
            else context.startService(intent)
        }

        /** Stops the adhan that is playing (the notification stays). */
        fun stopPlaying() = instance?.finish(removeNotification = false)

        private fun channel(context: Context, vibrate: Boolean): String {
            val id = if (vibrate) "adhan_player_v" else "adhan_player_s"
            if (Build.VERSION.SDK_INT >= 26) {
                val manager = context.getSystemService(NotificationManager::class.java)
                manager.createNotificationChannel(
                    NotificationChannel(
                        id,
                        AdhanAlarms.string(context, "channel", "Adhan"),
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply {
                        description = AdhanAlarms.string(context, "channel_desc", "The adhan when it is time to pray")
                        setSound(null, null) // the app plays the adhan itself
                        enableVibration(vibrate)
                        if (!vibrate) vibrationPattern = longArrayOf(0)
                        lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                    }
                )
            }
            return id
        }

        /** The notification with the adhan as its own sound, at the phone's alarm volume. */
        fun ringTheOldWay(context: Context, event: AdhanEvent) {
            val vibrate = AdhanAlarms.vibrate(context)
            val id = "adhan2_${event.res}_${if (vibrate) "v" else "s"}"
            val sound = Uri.parse("android.resource://${context.packageName}/raw/${event.res}")
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= 26 && manager.getNotificationChannel(id) == null) {
                manager.createNotificationChannel(
                    NotificationChannel(
                        id,
                        AdhanAlarms.string(context, "channel", "Adhan"),
                        NotificationManager.IMPORTANCE_HIGH
                    ).apply {
                        setSound(
                            sound,
                            AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build()
                        )
                        enableVibration(vibrate)
                    }
                )
            }
            val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, id)
            else Notification.Builder(context)
            @Suppress("DEPRECATION")
            builder.setSound(sound)
            manager.notify(event.id, base(context, builder, event).setAutoCancel(true).build())
        }

        private fun base(context: Context, builder: Notification.Builder, event: AdhanEvent): Notification.Builder {
            val launch = (context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java))
                .putExtra(EXTRA_STOP, true)
            val open = PendingIntent.getActivity(
                context, event.id, launch,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            @Suppress("DEPRECATION")
            return builder
                .setSmallIcon(context.applicationInfo.icon)
                .setLargeIcon(BitmapFactory.decodeResource(context.resources, context.applicationInfo.icon))
                .setColor(AdhanAlarms.accent(context))
                .setContentTitle(event.title)
                .setContentText(event.body)
                .setCategory(Notification.CATEGORY_ALARM)
                .setPriority(Notification.PRIORITY_MAX)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setContentIntent(open)
        }
    }

    private var player: MediaPlayer? = null
    private var focus: AudioFocusRequest? = null
    private var event: AdhanEvent? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onDestroy() {
        release()
        if (instance === this) instance = null
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> finish(removeNotification = false)
            ACTION_DISMISSED -> finish(removeNotification = true)
            ACTION_PLAY -> {
                val e = AdhanEvent.fromIntent(intent)
                if (e == null) {
                    stopSelf()
                } else {
                    play(e, intent.getBooleanExtra("test", false))
                }
            }
            else -> stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun pending(action: String, code: Int): PendingIntent = PendingIntent.getService(
        this, code, Intent(this, AdhanService::class.java).setAction(action),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
    )

    private fun notification(e: AdhanEvent, playing: Boolean): Notification {
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channel(this, AdhanAlarms.vibrate(this)))
        else Notification.Builder(this)
        base(this, builder, e).setOnlyAlertOnce(true)
        if (playing) {
            val hint = AdhanAlarms.string(
                this, "stop_hint", "Press a volume button or turn the phone face down to stop"
            )
            builder.setOngoing(true)
                .setStyle(Notification.BigTextStyle().bigText(e.body + "\n" + hint))
                .setDeleteIntent(pending(ACTION_DISMISSED, 2))
            @Suppress("DEPRECATION")
            builder.addAction(
                Notification.Action.Builder(
                    0, AdhanAlarms.string(this, "stop", "Stop"), pending(ACTION_STOP, 1)
                ).build()
            )
        } else {
            builder.setAutoCancel(true)
        }
        return builder.build()
    }

    /** Ringer on silent or vibrate, or Do Not Disturb: the adhan stays quiet. */
    private fun phoneIsQuiet(): Boolean {
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (audio.ringerMode != AudioManager.RINGER_MODE_NORMAL) return true
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return nm.currentInterruptionFilter > NotificationManager.INTERRUPTION_FILTER_ALL
    }

    private fun play(e: AdhanEvent, test: Boolean) {
        // a new adhan replaces one that is still playing
        val old = event
        release()
        if (old != null && old.id != e.id) {
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .notify(old.id, notification(old, playing = false))
        }
        event = e

        val note = notification(e, playing = true)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(e.id, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(e.id, note)
        }

        val volume = AdhanAlarms.volume(this)
        val resId = resources.getIdentifier(e.res, "raw", packageName)
        if (resId == 0 || volume <= 0f || (!test && phoneIsQuiet())) {
            finish(removeNotification = false)
            return
        }

        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (Build.VERSION.SDK_INT >= 26) {
            focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(attributes)
                .build()
            audio.requestAudioFocus(focus!!)
        } else {
            @Suppress("DEPRECATION")
            audio.requestAudioFocus(null, AudioManager.STREAM_ALARM, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        }

        val ok = runCatching {
            player = MediaPlayer().apply {
                setAudioAttributes(attributes)
                setWakeMode(this@AdhanService, PowerManager.PARTIAL_WAKE_LOCK)
                setDataSource(this@AdhanService, Uri.parse("android.resource://$packageName/$resId"))
                setVolume(volume, volume)
                setOnCompletionListener { finish(removeNotification = false) }
                setOnErrorListener { _, _, _ -> finish(removeNotification = false); true }
                setOnPreparedListener {
                    it.start()
                    startStopTriggers()
                }
                prepareAsync()
            }
        }.isSuccess
        if (!ok) finish(removeNotification = false)
    }

    // ---- ways to stop it without looking at the screen: a volume button
    // (or a headset button), or turning the phone face down.

    private var session: MediaSession? = null
    private var volumeReceiver: BroadcastReceiver? = null
    private var sensors: SensorManager? = null
    private var startedAt = 0L
    private var wasUp = false // seen not face down since the adhan started
    private var downSince = 0L

    private val flip = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            val z = event.values[2] // about +9.8 face up, -9.8 face down
            if (z > -3f) {
                wasUp = true
                downSince = 0L
            } else if (z < -8f && wasUp) {
                val now = SystemClock.elapsedRealtime()
                if (downSince == 0L) downSince = now
                else if (now - downSince >= 800) finish(removeNotification = false)
            }
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
    }

    private fun startStopTriggers() {
        if (event == null || session != null) return
        startedAt = SystemClock.elapsedRealtime()

        // Volume buttons go to the playing media session. With "remote"
        // volume the session gets the button press instead of the phone
        // changing its volume, even with the screen off.
        runCatching {
            session = MediaSession(this, "adhan").apply {
                setPlaybackToRemote(object : VolumeProvider(VOLUME_CONTROL_RELATIVE, 100, 50) {
                    override fun onAdjustVolume(direction: Int) = finish(removeNotification = false)
                })
                setCallback(object : MediaSession.Callback() {
                    override fun onStop() = finish(removeNotification = false)
                    override fun onPause() = finish(removeNotification = false)
                })
                setPlaybackState(
                    PlaybackState.Builder()
                        .setActions(PlaybackState.ACTION_STOP or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE)
                        .setState(PlaybackState.STATE_PLAYING, 0L, 1f)
                        .build()
                )
                isActive = true
            }
        }

        // In case the phone changes its volume anyway (another app holds the
        // volume buttons), that change stops the adhan too.
        runCatching {
            val r = object : BroadcastReceiver() {
                override fun onReceive(c: Context, i: Intent) {
                    if (SystemClock.elapsedRealtime() - startedAt > 1000) finish(removeNotification = false)
                }
            }
            val filter = IntentFilter("android.media.VOLUME_CHANGED_ACTION")
            if (Build.VERSION.SDK_INT >= 33) registerReceiver(r, filter, Context.RECEIVER_NOT_EXPORTED)
            else registerReceiver(r, filter)
            volumeReceiver = r
        }

        // face down
        wasUp = false
        downSince = 0L
        runCatching {
            val sm = getSystemService(Context.SENSOR_SERVICE) as SensorManager
            val accel = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            if (accel != null) {
                sm.registerListener(flip, accel, SensorManager.SENSOR_DELAY_NORMAL)
                sensors = sm
            }
        }
    }

    private fun stopStopTriggers() {
        session?.let { runCatching { it.isActive = false; it.release() } }
        session = null
        volumeReceiver?.let { runCatching { unregisterReceiver(it) } }
        volumeReceiver = null
        sensors?.unregisterListener(flip)
        sensors = null
    }

    private fun release() {
        stopStopTriggers()
        player?.let { runCatching { it.stop() }; it.release() }
        player = null
        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (Build.VERSION.SDK_INT >= 26) {
            focus?.let { audio.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            audio.abandonAudioFocus(null)
        }
        focus = null
    }

    /** Stops the sound. The notification stays (without Stop) unless it was swiped away. */
    fun finish(removeNotification: Boolean) {
        release()
        val e = event
        event = null
        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(if (removeNotification) STOP_FOREGROUND_REMOVE else STOP_FOREGROUND_DETACH)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(removeNotification)
        }
        if (e != null && !removeNotification) {
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .notify(e.id, notification(e, playing = false))
        }
        stopSelf()
    }
}
