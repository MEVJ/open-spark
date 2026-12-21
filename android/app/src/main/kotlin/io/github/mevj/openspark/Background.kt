package io.github.mevj.openspark

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Lets a reply finish while the phone is locked or another app is open. */
class Background(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "open_spark/background")
    private val notifications = NotificationManagerCompat.from(activity)

    init {
        createChannels(activity)
        ReplyService.onStop = { channel.invokeMethod("stop", null) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> start(call.arguments as String)
                "end" -> end()
                "alert" -> alert(activity, call.arguments as String)
                "seen" -> notifications.cancel(ALERT_ID)
                "ask" -> ask()
            }
            result.success(null)
        }
    }

    private fun start(text: String) {
        val intent = Intent(activity, ReplyService::class.java).putExtra(ReplyService.TEXT, text)
        try {
            // Not startForegroundService, which crashes the app if the reply ends right away.
            activity.startService(intent)
        } catch (e: IllegalStateException) {
            // The app is already in the background. The reply goes on for as long as Android allows.
        }
    }

    private fun end() {
        activity.stopService(Intent(activity, ReplyService::class.java))
    }

    /** Asks once. Replies go on without permission too, but nothing shows it. */
    private fun ask() {
        if (Build.VERSION.SDK_INT < 33) return
        val permission = Manifest.permission.POST_NOTIFICATIONS
        val saved = activity.getSharedPreferences("background", Context.MODE_PRIVATE)
        if (activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED ||
            saved.getBoolean("asked", false)
        ) {
            return
        }
        saved.edit().putBoolean("asked", true).apply()
        activity.requestPermissions(arrayOf(permission), PERMISSION_REQUEST)
    }

    /** The notification of a running reply was hidden until now. */
    fun onPermission(granted: Boolean) {
        if (granted) ReplyService.shown?.let(::start)
    }

    fun close() {
        ReplyService.onStop = null
        end()
    }

    companion object {
        const val PERMISSION_REQUEST = 4103
        const val RUNNING = "running"
        const val CHAT = "chat"
        private const val ALERTS = "alerts"
        private const val ALERT_ID = 2

        fun createChannels(context: Context) =
            NotificationManagerCompat.from(context).createNotificationChannelsCompat(
                listOf(
                    NotificationChannelCompat
                        .Builder(RUNNING, NotificationManagerCompat.IMPORTANCE_LOW)
                        .setName("Running replies")
                        .setShowBadge(false)
                        .build(),
                    NotificationChannelCompat
                        .Builder(ALERTS, NotificationManagerCompat.IMPORTANCE_DEFAULT)
                        .setName("Finished replies and questions")
                        .build(),
                ),
            )

        /** A tap opens [chat], or the app as it was. */
        @SuppressLint("MissingPermission") // Without permission Android shows nothing.
        fun alert(context: Context, text: String, chat: String? = null) {
            createChannels(context)
            NotificationManagerCompat.from(context).notify(
                ALERT_ID,
                builder(context, ALERTS, text, chat).setAutoCancel(true).build(),
            )
        }

        /** The text never holds anything from a chat, as it can show on the lock screen. */
        fun builder(
            context: Context,
            channel: String,
            text: String,
            chat: String? = null,
        ): NotificationCompat.Builder {
            val open = Intent(context, MainActivity::class.java)
                .setAction(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra(CHAT, chat)
            return NotificationCompat.Builder(context, channel)
                .setSmallIcon(R.drawable.ic_notification)
                .setColor(context.getColor(R.color.icon_background))
                .setContentTitle(text)
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setContentIntent(
                    PendingIntent.getActivity(
                        context,
                        if (chat == null) 0 else 1,
                        open,
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                    ),
                )
        }
    }
}

/** Runs only while the model works, so that Android keeps the app and its connection alive. */
class ReplyService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            // The app ends this service once the reply has stopped.
            onStop?.invoke() ?: stopSelf()
            return START_NOT_STICKY
        }
        val text = intent?.getStringExtra(TEXT)
        if (text == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        shown = text
        try {
            ServiceCompat.startForeground(
                this,
                ID,
                notification(text),
                if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0,
            )
        } catch (e: IllegalStateException) { // The app went to the background just now.
            stopSelf()
            return START_NOT_STICKY
        }
        if (wakeLock == null) {
            wakeLock = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "openspark:reply")
                .apply { acquire(MAX_TIME) }
        }
        return START_NOT_STICKY
    }

    private fun notification(text: String): Notification {
        val stop = PendingIntent.getService(
            this,
            0,
            Intent(this, ReplyService::class.java).setAction(STOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        return Background.builder(this, Background.RUNNING, text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(0, 0, true)
            .addAction(0, "Stop", stop)
            .build()
    }

    /** Android 15 allows six hours a day. */
    override fun onTimeout(startId: Int, fgsType: Int) = stopSelf()

    override fun onDestroy() {
        shown = null
        wakeLock?.takeIf { it.isHeld }?.release()
        super.onDestroy()
    }

    companion object {
        const val TEXT = "text"
        private const val STOP = "stop"
        private const val ID = 1
        private const val MAX_TIME = 6 * 60 * 60 * 1000L

        /** Set while the app is open. */
        var onStop: (() -> Unit)? = null

        /** What the notification says now. */
        var shown: String? = null
            private set
    }
}
