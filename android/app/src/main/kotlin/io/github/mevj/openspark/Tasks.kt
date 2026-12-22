package io.github.mevj.openspark

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.Service
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.core.net.toUri
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Wakes the app for scheduled tasks. */
object Tasks {
    private const val NEXT = "next"

    /** The app's own channel while it is open, so that it runs the tasks itself. */
    var open: MethodChannel? = null
        private set

    /** What a tapped notification leads to, until the app has taken it. */
    var chat: String? = null

    fun connect(activity: MainActivity, messenger: BinaryMessenger) {
        open = MethodChannel(messenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "plan" -> {
                        plan(activity, (call.arguments as Number).toLong())
                        result.success(null)
                    }
                    "takeChat" -> {
                        result.success(chat)
                        chat = null
                    }
                    "alert" -> {
                        Background.alert(
                            activity,
                            call.argument<String>("alert")!!,
                            call.argument<String>("chat"),
                        )
                        result.success(null)
                    }
                    "canBeOnTime" -> result.success(canBeOnTime(activity))
                    "askToBeOnTime" -> {
                        if (Build.VERSION.SDK_INT >= 31) {
                            activity.startActivity(
                                Intent(
                                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                    "package:${activity.packageName}".toUri(),
                                ),
                            )
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    /** Ends a run that the closing app can't finish or tell about any more. */
    var onClose: (() -> Unit)? = null

    fun disconnect() {
        open = null
        onClose?.invoke()
    }

    fun canBeOnTime(context: Context) = Build.VERSION.SDK_INT < 31 ||
        context.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()

    /** Remembers the time, as Android forgets alarms when the phone restarts. */
    fun plan(context: Context, time: Long) {
        saved(context).edit().putLong(NEXT, time).apply()
        val alarms = context.getSystemService(AlarmManager::class.java)
        val alarm = PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, TaskAlarm::class.java),
            PendingIntent.FLAG_IMMUTABLE,
        )
        when {
            time == 0L -> alarms.cancel(alarm)
            canBeOnTime(context) ->
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, alarm)
            else -> alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, alarm)
        }
    }

    fun planAgain(context: Context) = plan(context, saved(context).getLong(NEXT, 0))

    private fun saved(context: Context) =
        context.getSharedPreferences("tasks", Context.MODE_PRIVATE)

    const val CHANNEL = "open_spark/tasks"
}

class TaskAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        // With equals, as the code scan doesn't see a check in ==.
        if (Intent.ACTION_BOOT_COMPLETED.equals(action) ||
            Intent.ACTION_MY_PACKAGE_REPLACED.equals(action) ||
            AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED.equals(action)
        ) {
            // The phone was restarted, the app updated or exact times allowed.
            Tasks.planAgain(context)
            return
        }
        // Only the app's own alarm comes without one.
        if (action != null) return
        if (Tasks.canBeOnTime(context)) {
            try {
                ContextCompat.startForegroundService(context, Intent(context, TaskService::class.java))
                return
            } catch (e: IllegalStateException) {
                // Android doesn't allow it now, so the job below has to do.
            }
        }
        val job = JobInfo.Builder(JOB, ComponentName(context, TaskJob::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
        if (Build.VERSION.SDK_INT >= 31) job.setExpedited(true)
        context.getSystemService(JobScheduler::class.java).schedule(job.build())
    }

    private companion object {
        const val JOB = 1
    }
}

/** Has several minutes, and starts once there is a network. */
class TaskJob : JobService() {
    private var run: TaskRun? = null

    override fun onStartJob(params: JobParameters): Boolean {
        run = TaskRun(this) { jobFinished(params, false) }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        run?.stop()
        return false
    }
}

/** Has hours, but Android only allows it at an exact time. */
class TaskService : Service() {
    private var run: TaskRun? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        Background.createChannels(this)
        ServiceCompat.startForeground(
            this,
            ID,
            Background.builder(this, Background.RUNNING, "Running a scheduled task…")
                .setOngoing(true)
                .setProgress(0, 0, true)
                .build(),
            if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0,
        )
        if (run == null) {
            wakeLock = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "openspark:task")
                .apply { acquire(MAX_TIME) }
            run = TaskRun(this) { stopSelf() }
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        run?.stop()
        stopSelf()
    }

    override fun onDestroy() {
        wakeLock?.takeIf { it.isHeld }?.release()
        super.onDestroy()
    }

    private companion object {
        const val ID = 3
        const val MAX_TIME = 60 * 60 * 1000L
    }
}

/** Lets the open app run what is due, or starts it without a screen. */
private class TaskRun(private val context: Context, private val onEnd: () -> Unit) {
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null
    private var isDone = false

    init {
        val app = Tasks.open
        if (app != null) {
            channel = app
            Tasks.onClose = { end(null) }
            app.invokeMethod(
                "run",
                null,
                object : MethodChannel.Result {
                    override fun success(result: Any?) = end(result as? Map<*, *>)
                    override fun error(code: String, message: String?, details: Any?) = end(null)
                    override fun notImplemented() = end(null)
                },
            )
        } else {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context.applicationContext)
            loader.ensureInitializationComplete(context.applicationContext, null)
            val engine = FlutterEngine(context.applicationContext)
            this.engine = engine
            channel = MethodChannel(engine.dartExecutor.binaryMessenger, Tasks.CHANNEL).apply {
                setMethodCallHandler { call, result ->
                    result.success(null)
                    val report = call.arguments as? Map<*, *>
                    (report?.get("next") as? Number)?.let { Tasks.plan(context, it.toLong()) }
                    end(report)
                }
            }
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "runTasks"),
            )
        }
    }

    fun stop() {
        channel?.invokeMethod("stop", null)
    }

    private fun end(report: Map<*, *>?) {
        if (isDone) return
        isDone = true
        if (engine == null) Tasks.onClose = null
        (report?.get("alert") as? String)?.let {
            Background.alert(context, it, report["chat"] as? String)
        }
        // Not within the call that came from this engine.
        Handler(Looper.getMainLooper()).post {
            engine?.destroy()
            onEnd()
        }
    }
}
