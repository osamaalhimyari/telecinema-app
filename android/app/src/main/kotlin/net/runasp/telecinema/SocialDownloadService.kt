package net.runasp.telecinema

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
import com.yausername.youtubedl_android.YoutubeDL
import org.json.JSONObject
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * The finished downloads: each file `dl-<id>.<ext>` has a `dl-<id>.json`
 * beside it (title, site, picture, quality, size…). Read by the Downloads
 * page; written by [SocialDownloadService], so a download started from the
 * share dialog is listed even though the app never opened.
 */
object SocialStore {
    fun dir(context: Context): File =
        File(context.getExternalFilesDir(null) ?: context.filesDir, "downloads").apply { mkdirs() }

    private fun meta(context: Context, id: String) = File(dir(context), "dl-$id.json")

    fun save(context: Context, item: JSONObject) {
        meta(context, item.getString("id")).writeText(item.toString())
    }

    /** Newest first; rows whose file is gone are dropped. */
    fun list(context: Context): List<JSONObject> =
        (dir(context).listFiles { f -> f.name.endsWith(".json") } ?: emptyArray())
            .mapNotNull { f ->
                try {
                    JSONObject(f.readText()).takeIf { File(it.optString("path")).exists() }
                } catch (_: Throwable) {
                    null
                } ?: run { f.delete(); null }
            }
            .sortedByDescending { it.optLong("createdAt") }

    fun delete(context: Context, id: String) {
        val safe = id.replace(Regex("[^A-Za-z0-9_-]"), "")
        dir(context).listFiles()?.filter { it.name.startsWith("dl-$safe.") }?.forEach { it.delete() }
    }
}

/** Download events for the Downloads page while the app is open. */
object SocialBus {
    @Volatile var listener: ((Map<String, Any?>) -> Unit)? = null
    private val main = Handler(Looper.getMainLooper())

    fun send(event: Map<String, Any?>) {
        main.post { listener?.invoke(event) }
    }
}

/**
 * Runs downloads in the background (also when the app is closed), with one
 * progress notification for all of them and a "Downloaded" notification for
 * each finished file. Started from the share dialog or the Downloads page.
 */
class SocialDownloadService : Service() {
    companion object {
        private const val ACTION_START = "net.runasp.telecinema.social.START"
        private const val ACTION_CANCEL = "net.runasp.telecinema.social.CANCEL"
        private const val CH_PROGRESS = "social_downloads"
        private const val CH_DONE = "social_downloads_done"
        private const val ONGOING_ID = 7700

        /** Running downloads: id → job (with "progress"). */
        val active = ConcurrentHashMap<String, JSONObject>()

        /** [job]: id, url, title, site, thumbnail, quality, createdAt. */
        fun start(context: Context, job: JSONObject) {
            val intent = Intent(context, SocialDownloadService::class.java)
                .setAction(ACTION_START).putExtra("job", job.toString())
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
        }

        fun cancel(context: Context, id: String) {
            context.startService(Intent(context, SocialDownloadService::class.java).setAction(ACTION_CANCEL).putExtra("id", id))
        }
    }

    private val pool = Executors.newFixedThreadPool(2)
    private val canceled = ConcurrentHashMap.newKeySet<String>()
    private val main = Handler(Looper.getMainLooper())
    private var lastNotify = 0L
    private var lastStartId = 0
    private lateinit var nm: NotificationManager

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(CH_PROGRESS, getString(R.string.dl_channel), NotificationManager.IMPORTANCE_LOW))
            nm.createNotificationChannel(NotificationChannel(CH_DONE, getString(R.string.dl_channel_done), NotificationManager.IMPORTANCE_DEFAULT))
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastStartId = startId
        when (intent?.action) {
            ACTION_START -> {
                val job = try {
                    JSONObject(intent.getStringExtra("job") ?: "")
                } catch (_: Throwable) {
                    null
                }
                if (!goForeground()) {
                    // Android refused (e.g. Android 15's daily limit for background transfers).
                    if (job != null) {
                        SocialBus.send(mapOf("id" to job.optString("id"), "error" to "foreground service not allowed"))
                        notifyEnd(job.optString("id"), job.optString("title"), getString(R.string.dl_err_failed), false)
                    }
                    stopIfIdle()
                    return START_NOT_STICKY
                }
                if (job != null && !active.containsKey(job.optString("id"))) {
                    job.put("progress", 0.0)
                    active[job.getString("id")] = job
                    SocialBus.send(mapOf("id" to job.getString("id"), "started" to true, "job" to job.toString()))
                    pool.execute { run(job) }
                    refresh(force = true)
                } else {
                    stopIfIdle()
                }
            }
            ACTION_CANCEL -> {
                val id = intent.getStringExtra("id") ?: ""
                if (active.containsKey(id)) {
                    canceled.add(id)
                    pool.execute {
                        try {
                            YoutubeDL.getInstance().destroyProcessById(id)
                        } catch (_: Throwable) {
                        }
                    }
                } else {
                    stopIfIdle()
                }
            }
            else -> stopIfIdle()
        }
        return START_NOT_STICKY
    }

    private fun run(job: JSONObject) {
        val id = job.getString("id")
        try {
            SocialEngine.updateIfDue(this)
            val file = SocialEngine.download(
                this, id, job.getString("url"), job.getJSONObject("quality"), SocialStore.dir(this),
                { canceled.contains(id) },
            ) { p ->
                job.put("progress", p.toDouble())
                SocialBus.send(mapOf("id" to id, "progress" to p.toDouble()))
                main.post { refresh(force = false) }
            }
            if (canceled.contains(id)) {
                file.delete()
                throw YoutubeDL.CanceledException()
            }
            val item = JSONObject(job.toString())
            item.remove("progress")
            item.put("path", file.absolutePath)
            item.put("size", file.length())
            item.put("kind", kindOf(file, job.getJSONObject("quality").optString("kind", "video")))
            SocialStore.save(this, item)
            SocialBus.send(mapOf("id" to id, "done" to true, "item" to item.toString()))
            notifyEnd(id, job.optString("title"), getString(R.string.dl_done), true)
        } catch (e: Throwable) {
            if (canceled.contains(id) || e is YoutubeDL.CanceledException) {
                SocialBus.send(mapOf("id" to id, "canceled" to true))
            } else {
                val msg = (e.message ?: e.javaClass.simpleName).take(2000)
                SocialBus.send(mapOf("id" to id, "error" to msg))
                notifyEnd(id, job.optString("title"), getString(ShareErrors.of(msg)), false)
            }
        } finally {
            canceled.remove(id)
            active.remove(id)
            main.post {
                refresh(force = true)
                stopIfIdle()
            }
        }
    }

    /** An audio row stays audio (YouTube audio can be .webm); a "best" row goes by the file. */
    private fun kindOf(file: File, picked: String): String = when {
        picked == "audio" -> "audio"
        file.extension.lowercase() in setOf("mp3", "m4a", "aac", "opus", "ogg", "oga", "wav", "flac", "weba", "mka") -> "audio"
        else -> "video"
    }

    private fun openApp(extra: String): PendingIntent {
        val open = (packageManager.getLaunchIntentForPackage(packageName) ?: Intent(this, MainActivity::class.java))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("open", extra)
        return PendingIntent.getActivity(this, extra.hashCode(), open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun builder(channel: String): Notification.Builder =
        if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channel) else @Suppress("DEPRECATION") Notification.Builder(this)

    private fun ongoing(): Notification {
        val jobs = active.values.toList()
        val first = jobs.firstOrNull()
        val pct = first?.optDouble("progress", 0.0)?.toInt() ?: 0
        val b = builder(CH_PROGRESS)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openApp("downloads"))
            .setContentTitle(
                if (jobs.size > 1) getString(R.string.dl_many, jobs.size) else first?.optString("title") ?: getString(R.string.dl_channel)
            )
            .setContentText(if (first == null) getString(R.string.dl_starting) else "$pct%")
            .setProgress(100, pct, first == null || pct <= 0)
        if (first != null && jobs.size == 1) {
            val cancel = PendingIntent.getService(
                this, 1,
                Intent(this, SocialDownloadService::class.java).setAction(ACTION_CANCEL).putExtra("id", first.getString("id")),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            @Suppress("DEPRECATION")
            b.addAction(android.R.drawable.ic_menu_close_clear_cancel, getString(R.string.dl_cancel), cancel)
        }
        return b.build()
    }

    private fun goForeground(): Boolean = try {
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(ONGOING_ID, ongoing(), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(ONGOING_ID, ongoing())
        }
        true
    } catch (_: Throwable) {
        false
    }

    /** Android 15+: the daily time for background transfers ran out. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        for (id in active.keys) {
            canceled.add(id)
            try {
                YoutubeDL.getInstance().destroyProcessById(id)
            } catch (_: Throwable) {
            }
        }
        if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    /** Redraws the progress notification (at most twice a second unless forced). */
    private fun refresh(force: Boolean) {
        val now = System.currentTimeMillis()
        if (!force && now - lastNotify < 500) return
        lastNotify = now
        if (active.isNotEmpty()) nm.notify(ONGOING_ID, ongoing())
    }

    private fun notifyEnd(id: String, title: String, text: String, ok: Boolean) {
        val n = builder(CH_DONE)
            .setSmallIcon(if (ok) android.R.drawable.stat_sys_download_done else android.R.drawable.stat_notify_error)
            .setContentTitle(title.ifEmpty { getString(R.string.dl_channel) })
            .setContentText(text)
            .setAutoCancel(true)
            .setContentIntent(openApp("downloads"))
            .build()
        nm.notify(7701 + (id.hashCode() and 0xffff), n)
    }

    /** Stops when nothing runs, unless a newer start is already on its way. */
    private fun stopIfIdle() {
        if (active.isEmpty() && stopSelfResult(lastStartId)) {
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
        }
    }

    override fun onDestroy() {
        pool.shutdownNow()
        super.onDestroy()
    }
}

/** yt-dlp's error text → a message the user understands. */
object ShareErrors {
    fun of(message: String?): Int {
        val m = (message ?: "").lowercase()
        return when {
            m.contains("unsupported url") || m.contains("is not a valid url") -> R.string.dl_err_unsupported
            m.contains("drm") -> R.string.dl_err_drm
            listOf("private", "login", "logged-in", "sign in", "cookies", "not accessible").any { m.contains(it) } -> R.string.dl_err_private
            listOf("unavailable", "removed", "not available", "404").any { m.contains(it) } -> R.string.dl_err_unavailable
            m.contains("no space") || m.contains("enospc") -> R.string.dl_err_space
            listOf("errno 7", "no address associated", "unable to download", "timed out", "network").any { m.contains(it) } -> R.string.dl_err_network
            else -> R.string.dl_err_failed
        }
    }
}
