package net.runasp.telecinema

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.util.concurrent.Executors

/**
 * The Downloads page's view of the downloads ([SocialDownloadService] does
 * the work, so it goes on with the app closed).
 *
 * `telecinema/social_dl`:
 *  - `info(url)` → JSON text: title, thumbnail, site, uploader and the
 *    qualities (audio first, then video), as the share dialog shows them.
 *  - `start(jobs)` (JSON array text; each: id, url, title, site, thumbnail,
 *    quality, createdAt). Fails with code `limit` when the storage limit is reached.
 *  - `cancel(id)`, `delete(id)`, `list()` (finished and failed, JSON array text),
 *    `active()` (waiting and running, JSON array text), `setSignedIn(bool)`.
 *  - `storage()` → JSON text `{used, limit}` in bytes (limit 0 = none), `setLimit(bytes)`.
 *
 * `telecinema/social_dl/progress` events: `{id, started, job}`, `{id, running}`
 * (its turn came), `{id, progress}`, `{id, done, item}`, `{id, error}`, `{id, canceled}`;
 * and `{prepare: true, done, total}` / `{prepare: false}` while the downloader
 * itself is fetched, the first time on a phone ([EnginePack]).
 */
class SocialDownloader(private val context: Context, engine: FlutterEngine) {
    private val main = Handler(Looper.getMainLooper())
    private val pool = Executors.newCachedThreadPool()
    private var sink: EventChannel.EventSink? = null

    init {
        val messenger = engine.dartExecutor.binaryMessenger
        EventChannel(messenger, "telecinema/social_dl/progress").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
                SocialBus.listener = { e -> sink?.success(e) }
            }

            override fun onCancel(arguments: Any?) {
                sink = null
                SocialBus.listener = null
            }
        })
        MethodChannel(messenger, "telecinema/social_dl").setMethodCallHandler { call, result ->
            when (call.method) {
                "info" -> {
                    val url = call.argument<String>("url") ?: ""
                    pool.execute {
                        try {
                            val json = SocialEngine.info(context, url).toString()
                            main.post { result.success(json) }
                        } catch (e: Throwable) {
                            main.post { result.error("info", (e.message ?: e.javaClass.simpleName).take(2000), null) }
                        }
                    }
                }
                "start" -> pool.execute {
                    try {
                        val list = JSONArray(call.argument<String>("jobs") ?: "[]")
                        val jobs = (0 until list.length()).map { list.getJSONObject(it) }
                        // One download: its size is known. A playlist: each video is checked when its turn comes.
                        val extra = jobs.singleOrNull()?.optJSONObject("quality")?.optLong("bytes", 0) ?: 0L
                        if (SocialStore.overLimit(context, extra)) {
                            main.post { result.error("limit", SocialStore.LIMIT_ERROR, null) }
                        } else {
                            SocialDownloadService.enqueue(context, jobs)
                            main.post { result.success(null) }
                        }
                    } catch (e: Throwable) {
                        main.post { result.error("start", e.message, null) }
                    }
                }
                "storage" -> pool.execute {
                    val json = org.json.JSONObject()
                        .put("used", SocialStore.used(context)).put("limit", SocialStore.limit(context)).toString()
                    main.post { result.success(json) }
                }
                "setLimit" -> {
                    SocialStore.setLimit(context, (call.argument<Number>("bytes") ?: 0).toLong())
                    result.success(null)
                }
                "cancel" -> {
                    SocialDownloadService.cancel(context, call.argument<String>("id") ?: "")
                    result.success(null)
                }
                "delete" -> {
                    val id = call.argument<String>("id") ?: ""
                    pool.execute {
                        SocialStore.delete(context, id)
                        main.post { result.success(null) }
                    }
                }
                "list" -> pool.execute {
                    val json = JSONArray(SocialStore.list(context)).toString()
                    main.post { result.success(json) }
                }
                "active" -> result.success(JSONArray(SocialDownloadService.active.values.toList()).toString())
                "setSignedIn" -> {
                    context.getSharedPreferences("social_dl", Context.MODE_PRIVATE).edit()
                        .putBoolean("signed_in", call.argument<Boolean>("value") == true).apply()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Keep yt-dlp current without making anyone wait for it.
        pool.execute { SocialEngine.updateIfDue(context) }
    }
}
