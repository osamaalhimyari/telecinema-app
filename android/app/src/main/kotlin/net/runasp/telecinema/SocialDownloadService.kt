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
 * The downloads: each one has a record `dl-<id>.json` (title, site, picture,
 * quality, link…) from the moment it is asked for, and its file
 * `dl-<id>.<ext>` beside it once finished. `status` is `queued` (waiting or
 * running), `done` or `failed` (with `error`), so a failed download, one cut
 * by the app closing, or one whose file was deleted can be downloaded again
 * from the Downloads page — also after a restart. Written by
 * [SocialDownloadService], so a download started from the share dialog is
 * listed even though the app never opened.
 */
object SocialStore {
    /** The start was refused: the downloads already fill the limit the user set. */
    const val LIMIT_ERROR = "storage-limit"
    const val FILE_GONE = "file-gone"
    const val INTERRUPTED = "interrupted"

    fun dir(context: Context): File =
        File(context.getExternalFilesDir(null) ?: context.filesDir, "downloads").apply { mkdirs() }

    private fun safe(id: String) = id.replace(Regex("[^A-Za-z0-9_-]"), "")

    private fun meta(context: Context, id: String) = File(dir(context), "dl-${safe(id)}.json")

    @Synchronized
    fun save(context: Context, item: JSONObject) {
        val file = meta(context, item.getString("id"))
        val tmp = File(file.path + ".tmp")
        tmp.writeText(item.toString())
        if (!tmp.renameTo(file)) {
            file.writeText(item.toString())
            tmp.delete()
        }
    }

    fun read(context: Context, id: String): JSONObject? = try {
        JSONObject(meta(context, id).readText())
    } catch (_: Throwable) {
        null
    }

    /** Marks a download as failed, keeping what is needed to download it again. */
    fun fail(context: Context, job: JSONObject, error: String) {
        val item = JSONObject(job.toString())
        item.remove("progress")
        item.remove("waiting")
        item.remove("stage")
        save(context, item.put("status", "failed").put("error", error))
    }

    /**
     * Finished and failed downloads, newest first (the waiting / running ones
     * are [SocialDownloadService.active]). A record still `queued` with
     * nothing running was cut off, and a finished one whose file is gone
     * was deleted outside the app: both are listed as failed.
     */
    fun list(context: Context): List<JSONObject> =
        (dir(context).listFiles { f -> f.name.endsWith(".json") } ?: emptyArray())
            .mapNotNull { f ->
                val item = try {
                    JSONObject(f.readText())
                } catch (_: Throwable) {
                    f.delete()
                    return@mapNotNull null
                }
                when (item.optString("status", "done")) {
                    "failed" -> item
                    "queued" ->
                        if (SocialDownloadService.active.containsKey(item.optString("id"))) null
                        else item.put("status", "failed").put("error", INTERRUPTED)
                    else ->
                        if (File(item.optString("path")).exists()) item.put("status", "done")
                        else item.put("status", "failed").put("error", FILE_GONE)
                }
            }
            .sortedByDescending { it.optLong("createdAt") }

    /** Removes a download: its record, its file and anything half-written. */
    fun delete(context: Context, id: String) {
        dir(context).listFiles()?.filter { it.name.startsWith("dl-${safe(id)}.") }?.forEach { it.delete() }
    }

    // ---- Storage limit ----------------------------------------------------

    /** Bytes the downloads take now (also the ones being written). */
    fun used(context: Context): Long =
        (dir(context).listFiles() ?: emptyArray()).filter { !it.name.endsWith(".json") }.sumOf { it.length() }

    private fun prefs(context: Context) = context.getSharedPreferences("social_dl", Context.MODE_PRIVATE)

    /** "Keep at most" from the Downloads page, in bytes; 0 = no limit. */
    fun limit(context: Context): Long = prefs(context).getLong("limit_bytes", 0L)

    fun setLimit(context: Context, bytes: Long) {
        prefs(context).edit().putLong("limit_bytes", bytes.coerceAtLeast(0L)).apply()
    }

    /**
     * Whether a new download of about [extra] bytes (0 = unknown) doesn't fit
     * the limit. Nothing is ever deleted to make room: the start is refused
     * and the user deletes downloads or raises the limit.
     */
    fun overLimit(context: Context, extra: Long): Boolean {
        val limit = limit(context)
        if (limit <= 0) return false
        val used = used(context)
        return used >= limit || used + extra.coerceAtLeast(0L) > limit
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

        private const val LIMIT_ID = 7699

        /** Waiting and running downloads: id → job (with "progress", "waiting" and "stage"). Two run at a time. */
        val active = ConcurrentHashMap<String, JSONObject>()

        /**
         * Queues [jobs] (each: id, url, title, site, thumbnail, quality,
         * createdAt). Their records are written first, so the service is
         * handed ids only and a whole playlist fits in one start.
         */
        fun enqueue(context: Context, jobs: List<JSONObject>) {
            val ids = ArrayList<String>()
            for (job in jobs) {
                val id = job.optString("id")
                if (id.isEmpty() || active.containsKey(id)) continue
                for (key in listOf("path", "size", "status", "error", "progress", "kind", "waiting", "stage")) job.remove(key)
                for (key in listOf("title", "site", "thumbnail")) if (!job.has(key)) job.put(key, "")
                SocialStore.save(context, job.put("status", "queued"))
                ids.add(id)
            }
            if (ids.isEmpty()) return
            val intent = Intent(context, SocialDownloadService::class.java)
                .setAction(ACTION_START).putStringArrayListExtra("ids", ids)
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
        }

        fun start(context: Context, job: JSONObject) = enqueue(context, listOf(job))

        fun cancel(context: Context, id: String) {
            context.startService(Intent(context, SocialDownloadService::class.java).setAction(ACTION_CANCEL).putExtra("id", id))
        }
    }

    private val pool = Executors.newFixedThreadPool(2)
    private val canceled = ConcurrentHashMap.newKeySet<String>()

    /** The downloads whose turn came (the others in [active] wait). */
    private val running = ConcurrentHashMap.newKeySet<String>()
    @Volatile private var timedOut = false
    private val main = Handler(Looper.getMainLooper())
    private var lastNotify = 0L
    private var lastStartId = 0
    private lateinit var nm: NotificationManager

    /** The downloader's first-time fetch moves: show it in the notification. */
    private val onEngine: (EnginePack.Progress?) -> Unit = { main.post { refresh(force = it == null) } }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(CH_PROGRESS, getString(R.string.dl_channel), NotificationManager.IMPORTANCE_LOW))
            nm.createNotificationChannel(NotificationChannel(CH_DONE, getString(R.string.dl_channel_done), NotificationManager.IMPORTANCE_DEFAULT))
        }
        EnginePack.listeners.add(onEngine)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        lastStartId = startId
        when (intent?.action) {
            ACTION_START -> {
                val jobs = (intent.getStringArrayListExtra("ids") ?: arrayListOf())
                    .mapNotNull { SocialStore.read(this, it) }
                    .filter { it.optString("status") == "queued" && !active.containsKey(it.optString("id")) }
                if (!goForeground()) {
                    // Android refused (e.g. Android 15's daily limit for background transfers).
                    for (job in jobs) {
                        SocialStore.fail(this, job, "foreground service not allowed")
                        SocialBus.send(mapOf("id" to job.optString("id"), "error" to "foreground service not allowed"))
                    }
                    jobs.firstOrNull()?.let { notifyEnd(it.optString("id"), it.optString("title"), getString(R.string.dl_err_failed), false) }
                    stopIfIdle()
                    return START_NOT_STICKY
                }
                for (job in jobs) {
                    job.remove("status")
                    job.put("progress", 0.0)
                    job.put("waiting", true)
                    job.put("stage", "")
                    active[job.getString("id")] = job
                    SocialBus.send(mapOf("id" to job.getString("id"), "started" to true, "job" to job.toString()))
                    pool.execute { run(job) }
                }
                if (jobs.isEmpty()) stopIfIdle() else refresh(force = true)
            }
            ACTION_CANCEL -> {
                val id = intent.getStringExtra("id") ?: ""
                val job = active[id]
                if (job == null) {
                    stopIfIdle()
                } else if (!running.contains(id)) {
                    // Still waiting for its turn: gone at once.
                    active.remove(id)
                    SocialStore.delete(this, id)
                    SocialBus.send(mapOf("id" to id, "canceled" to true))
                    refresh(force = true)
                    stopIfIdle()
                } else {
                    canceled.add(id)
                    pool.execute {
                        try {
                            YoutubeDL.getInstance().destroyProcessById(id)
                        } catch (_: Throwable) {
                        }
                    }
                }
            }
            else -> stopIfIdle()
        }
        return START_NOT_STICKY
    }

    private fun run(job: JSONObject) {
        val id = job.getString("id")
        // Canceled while it waited.
        if (active[id] !== job) return
        running.add(id)
        job.put("waiting", false)
        SocialBus.send(mapOf("id" to id, "running" to true))
        try {
            SocialEngine.updateIfDue(this)
            if (canceled.contains(id)) throw YoutubeDL.CanceledException()
            var quality = job.getJSONObject("quality")
            if (quality.optString("mode") == "auto") {
                // A playlist's "for all" choice: settle it for this video.
                val (info, picked) = SocialEngine.resolve(this, id, job.getString("url"), quality)
                var named = false
                for ((key, from) in listOf("title" to "title", "thumbnail" to "thumbnail", "site" to "extractor_key")) {
                    // What the playlist didn't say about this video.
                    if (job.optString(key).isEmpty() && info.optString(from).isNotEmpty()) {
                        job.put(key, info.optString(from))
                        named = true
                    }
                }
                if (named) SocialBus.send(mapOf("id" to id, "started" to true, "job" to job.toString()))
                quality = picked
            }
            if (SocialStore.overLimit(this, quality.optLong("bytes", 0))) throw IllegalStateException(SocialStore.LIMIT_ERROR)
            val file = SocialEngine.download(
                this, id, job.getString("url"), quality, SocialStore.dir(this), job.optString("title"),
                { canceled.contains(id) },
                { stage ->
                    job.put("stage", stage)
                    main.post { refresh(force = true) }
                },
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
            item.remove("waiting")
            item.remove("stage")
            item.put("status", "done")
            item.put("path", file.absolutePath)
            item.put("size", file.length())
            item.put("kind", kindOf(file, quality.optString("kind", "video")))
            val asked = item.getJSONObject("quality")
            if (asked.optString("mode") == "auto") {
                // Show what this video got ("480p", "M4A"); downloading again asks for the same.
                asked.put("exact", true)
                if (quality.optInt("height", 0) > 0) asked.put("height", quality.optInt("height"))
                if (quality.optString("kind") == "audio" && !asked.optBoolean("mp3")) asked.put("ext", file.extension)
            }
            SocialStore.save(this, item)
            SocialBus.send(mapOf("id" to id, "done" to true, "item" to item.toString()))
            notifyEnd(id, job.optString("title"), getString(R.string.dl_done), true)
        } catch (e: Throwable) {
            if (!timedOut && (canceled.contains(id) || e is YoutubeDL.CanceledException)) {
                SocialStore.delete(this, id)
                SocialBus.send(mapOf("id" to id, "canceled" to true))
            } else {
                val msg = (if (timedOut) "timeout" else e.message ?: e.javaClass.simpleName).take(2000)
                SocialStore.fail(this, job, msg)
                SocialBus.send(mapOf("id" to id, "error" to msg))
                // A playlist stopped by the storage limit says so once, not once per video.
                if (msg == SocialStore.LIMIT_ERROR) notifyLimit() else notifyEnd(id, job.optString("title"), getString(ShareErrors.of(msg)), false)
            }
        } finally {
            canceled.remove(id)
            running.remove(id)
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
        val first = jobs.firstOrNull { running.contains(it.optString("id")) } ?: jobs.firstOrNull()
        // The one-time fetch of the downloader itself comes before any download moves.
        val engine = if (first == null) null else EnginePack.progress
        val pct = engine?.percent ?: first?.optDouble("progress", 0.0)?.toInt() ?: 0
        val b = builder(CH_PROGRESS)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openApp("downloads"))
            .setContentTitle(
                if (jobs.size > 1) getString(R.string.dl_many, jobs.size) else first?.optString("title") ?: getString(R.string.dl_channel)
            )
            .setContentText(
                when {
                    first == null -> getString(R.string.dl_starting)
                    engine != null -> getString(R.string.dl_preparing, engine.megabytes) + " $pct%"
                    first.optString("stage") == "mp3" -> getString(R.string.dl_converting, pct)
                    else -> "$pct%"
                }
            )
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
        // What was cut stays on the Downloads page as failed, to download again.
        timedOut = true
        for ((id, job) in active.entries.toList()) {
            if (!running.contains(id)) {
                active.remove(id)
                SocialStore.fail(this, job, "timeout")
                SocialBus.send(mapOf("id" to id, "error" to "timeout"))
                continue
            }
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

    private fun notifyLimit() {
        val n = builder(CH_DONE)
            .setSmallIcon(android.R.drawable.stat_notify_error)
            .setContentTitle(getString(R.string.dl_channel))
            .setContentText(getString(R.string.dl_err_limit))
            .setStyle(Notification.BigTextStyle().bigText(getString(R.string.dl_err_limit)))
            .setAutoCancel(true)
            .setContentIntent(openApp("downloads"))
            .build()
        nm.notify(LIMIT_ID, n)
    }

    /** Stops when nothing runs, unless a newer start is already on its way. */
    private fun stopIfIdle() {
        if (active.isEmpty() && stopSelfResult(lastStartId)) {
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
        }
    }

    override fun onDestroy() {
        EnginePack.listeners.remove(onEngine)
        pool.shutdownNow()
        super.onDestroy()
    }
}

/** yt-dlp's error text → a message the user understands. */
object ShareErrors {
    fun of(message: String?): Int {
        val m = (message ?: "").lowercase()
        return when {
            m.contains(SocialStore.LIMIT_ERROR) -> R.string.dl_err_limit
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
