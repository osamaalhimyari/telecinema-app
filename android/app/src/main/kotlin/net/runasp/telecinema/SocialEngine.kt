package net.runasp.telecinema

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.roundToLong

/**
 * yt-dlp on the phone (YouTube, Instagram, TikTok, Facebook, X…), without
 * Flutter: the share dialog and the download service use it directly.
 *
 * Joining a video with its sound, or turning sound into MP3, needs ffmpeg. The
 * bundled ffmpeg is built for 4 KB memory pages and phones with 16 KB pages
 * refuse to load it, so there video + sound are joined with Android's own
 * MediaMuxer ([Mux]), the sound of a video is taken out the same way, and
 * MP3 is made by Android's decoder + LAME ([Mp3]) — all on the phone.
 */
object SocialEngine {
    private val setupLock = Any()
    private val ffmpegLock = Any()
    @Volatile private var ready = false
    @Volatile private var ffmpegReady = false
    @Volatile private var warming = false

    /** yt-dlp runs share it; an update replaces yt-dlp only when none runs. */
    private val runLock = java.util.concurrent.locks.ReentrantReadWriteLock()

    /** Whether the bundled ffmpeg can run on this phone (4 KB memory pages). */
    val ffmpeg: Boolean by lazy {
        try {
            android.system.Os.sysconf(android.system.OsConstants._SC_PAGESIZE) <= 4096L
        } catch (_: Throwable) {
            true
        }
    }

    /**
     * Gets Python / yt-dlp ready — and ffmpeg [withFfmpeg], where it can run.
     * The first time on a phone their archives are fetched ([EnginePack], with
     * its progress for whoever shows it) and unpacked; later this returns at once.
     */
    fun ensureReady(context: Context, withFfmpeg: Boolean = false, isCanceled: () -> Boolean = { false }) {
        val app = context.applicationContext
        if (!ready) {
            synchronized(setupLock) {
                if (!ready) {
                    EnginePack.ensure(app, EnginePack.Part.PYTHON, isCanceled)
                    YoutubeDL.getInstance().init(app)
                    ready = true
                }
            }
        }
        if (withFfmpeg && ffmpeg && !ffmpegReady) {
            synchronized(ffmpegLock) {
                if (!ffmpegReady) {
                    EnginePack.ensure(app, EnginePack.Part.FFMPEG, isCanceled)
                    FFmpeg.getInstance().init(app)
                    ffmpegReady = true
                }
            }
        }
    }

    /** A link was read, so a download is likely: fetch ffmpeg meanwhile instead of when it starts. */
    private fun warmFfmpeg(context: Context) {
        if (!ffmpeg || ffmpegReady || warming) return
        warming = true
        kotlin.concurrent.thread(name = "engine-ffmpeg") {
            try {
                ensureReady(context, withFfmpeg = true)
            } catch (_: Throwable) {
                // The download asks again and reports it.
            } finally {
                warming = false
            }
        }
    }

    /**
     * Updates yt-dlp at most once a day (sites change and an old yt-dlp stops
     * working). Called off the main thread when the app or a download starts,
     * never while the user waits for a link; a failed update keeps the current one.
     */
    fun updateIfDue(context: Context) {
        val prefs = context.getSharedPreferences("social_dl", Context.MODE_PRIVATE)
        if (System.currentTimeMillis() - prefs.getLong("updated_at", 0L) < 24 * 60 * 60 * 1000L) return
        // Never used yet on this phone: nothing to update (and nothing is fetched just for opening the app).
        if (!EnginePack.ready(context, EnginePack.Part.PYTHON)) return
        try {
            ensureReady(context)
            // Never swap yt-dlp under a running download; try again next time.
            if (!runLock.writeLock().tryLock()) return
            try {
                YoutubeDL.getInstance().updateYoutubeDL(context.applicationContext, YoutubeDL.UpdateChannel.STABLE)
            } finally {
                runLock.writeLock().unlock()
            }
            prefs.edit().putLong("updated_at", System.currentTimeMillis()).apply()
        } catch (_: Throwable) {
        }
    }

    /**
     * Reads [url]: title, picture, site and the qualities to offer — audio
     * first (best first), then video (largest first). Each quality carries
     * what [download] needs to fetch exactly that.
     *
     * A playlist link gives `playlist: true` and its `entries` (url, title,
     * duration, thumbnail, site) instead; its qualities are the "for all" choices
     * ([autoQualities]), each settled per video when it downloads ([resolve]).
     * A video opened inside a playlist (`watch?v=…&list=…`) is that video only.
     *
     * [processId] lets [SocialDownloadService] stop the read (cancel).
     */
    fun info(context: Context, url: String, processId: String? = null): JSONObject {
        ensureReady(context)
        val request = YoutubeDLRequest(url)
        request.addOption("--dump-single-json")
        request.addOption("--flat-playlist")
        request.addOption("--no-playlist")
        request.addOption("--no-warnings")
        val response = locked { YoutubeDL.getInstance().execute(request, processId, null) }
        val raw = JSONObject(response.out.trim().lines().last { it.startsWith("{") })
        warmFfmpeg(context)
        playlist(raw, url)?.let { return it }
        val out = JSONObject()
        for (key in listOf("title", "thumbnail", "duration", "extractor_key", "uploader", "webpage_url")) {
            if (raw.has(key) && !raw.isNull(key)) out.put(key, raw.get(key))
        }
        if (!out.has("webpage_url")) out.put("webpage_url", url)
        out.put("qualities", qualities(raw))
        return out
    }

    /**
     * The videos of a playlist, or null when [raw] is one video — or one post
     * whose parts came already read (they download as one link, as before).
     */
    private fun playlist(raw: JSONObject, url: String): JSONObject? {
        if (raw.optString("_type") != "playlist") return null
        val list = raw.optJSONArray("entries") ?: return null
        val entries = JSONArray()
        for (i in 0 until list.length()) {
            val e = list.optJSONObject(i) ?: continue
            if (e.has("formats")) return null
            val link = listOf(e.optString("url"), e.optString("webpage_url")).firstOrNull { it.startsWith("http") } ?: continue
            val entry = JSONObject().put("url", link).put("title", if (e.isNull("title")) "" else e.optString("title"))
            if (!e.isNull("ie_key")) entry.put("site", e.optString("ie_key"))
            val duration = e.optDouble("duration", 0.0)
            if (!duration.isNaN() && duration > 0) entry.put("duration", duration.roundToLong())
            val thumbs = e.optJSONArray("thumbnails")
            val thumb = if (!e.isNull("thumbnail") && e.optString("thumbnail").startsWith("http")) e.optString("thumbnail")
            else thumbs?.optJSONObject(thumbs.length() - 1)?.optString("url") ?: ""
            if (thumb.startsWith("http")) entry.put("thumbnail", thumb)
            entries.put(entry)
        }
        if (entries.length() == 0) return null
        val out = JSONObject().put("playlist", true).put("entries", entries)
        for (key in listOf("title", "extractor_key", "uploader", "webpage_url")) {
            if (raw.has(key) && !raw.isNull(key)) out.put(key, raw.get(key))
        }
        if (!out.has("webpage_url")) out.put("webpage_url", url)
        // "YoutubeTab" (a playlist or channel page), "YoutubeSearchURL" → "Youtube".
        out.put("extractor_key", out.optString("extractor_key").removeSuffix("Tab").removeSuffix("SearchURL"))
        out.put("qualities", autoQualities())
        return out
    }

    /** One choice for every video of a playlist: the best audio, or the best video up to a height. */
    private fun autoQualities(): JSONArray {
        val out = JSONArray()
        out.put(q("audio", "auto", "", 0).put("mp3", true))
        out.put(q("audio", "auto", "", 0))
        for (h in listOf(0, 1080, 720, 480, 360)) out.put(q("video", "auto", "", 0).put("height", h))
        return out
    }

    /**
     * Settles a "for all" choice ([auto]) for one video: reads [url] and takes
     * its MP3 / best audio row, or its largest video row at or below the
     * height (the smallest one when all are larger). Returns the video's info
     * and the row to give [download].
     */
    fun resolve(context: Context, id: String, url: String, auto: JSONObject): Pair<JSONObject, JSONObject> {
        val info = info(context, url, id)
        if (info.optBoolean("playlist")) throw IllegalStateException("Unsupported URL: a list inside a list")
        val list = info.optJSONArray("qualities")
        val rows = (0 until (list?.length() ?: 0)).mapNotNull { list!!.optJSONObject(it) }
        val mine = rows.filter { it.optString("kind") == auto.optString("kind") }
        val picked = if (auto.optString("kind") == "audio") {
            mine.firstOrNull { it.optBoolean("mp3") == auto.optBoolean("mp3") } ?: mine.firstOrNull()
        } else {
            val max = auto.optInt("height", 0)
            if (max <= 0) mine.firstOrNull() else mine.firstOrNull { it.optInt("height", 0) in 1..max } ?: mine.lastOrNull()
        }
        return info to (picked ?: rows.firstOrNull() ?: throw IllegalStateException("no formats"))
    }

    private fun <T> locked(block: () -> T): T {
        runLock.readLock().lock()
        try {
            return block()
        } finally {
            runLock.readLock().unlock()
        }
    }

    // ---- Qualities ---------------------------------------------------------

    private class F(val o: JSONObject) {
        val id: String = o.optString("format_id")
        val ext: String = o.optString("ext")
        val height: Int = o.optInt("height", 0)
        // null = the site didn't say (not "none", which means absent).
        val vcodec: String? = if (o.isNull("vcodec")) null else o.optString("vcodec").ifEmpty { null }
        val acodec: String? = if (o.isNull("acodec")) null else o.optString("acodec").ifEmpty { null }
        val abr: Double = o.optDouble("abr", 0.0).let { if (it.isNaN()) 0.0 else it }
        val tbr: Double = o.optDouble("tbr", 0.0).let { if (it.isNaN()) 0.0 else it }
        val channels: Int = o.optInt("audio_channels", 0)
        val size: Long = when {
            o.has("filesize") && !o.isNull("filesize") -> o.optLong("filesize")
            o.has("filesize_approx") && !o.isNull("filesize_approx") -> o.optLong("filesize_approx")
            else -> 0L
        }
        val hasVideo get() = vcodec != "none" && height > 0 && ext != "mhtml"
        val hasAudio get() = acodec != "none" && (acodec != null || hasVideo || vcodec == "none")
        val audioOnly get() = acodec != "none" && vcodec == "none"
        val avc get() = vcodec?.startsWith("avc1") == true || vcodec?.startsWith("h264") == true
        val aac get() = acodec == null || acodec.startsWith("mp4a") || acodec.startsWith("aac")
    }

    private fun q(kind: String, mode: String, format: String, bytes: Long) = JSONObject()
        .put("kind", kind).put("mode", mode).put("format", format).put("bytes", bytes)

    /** Rough size from the bitrate when the site doesn't give one. */
    private fun guess(f: F, duration: Double): Long =
        if (f.size > 0) f.size else if (duration > 0 && (f.abr > 0 || f.tbr > 0)) ((if (f.abr > 0) f.abr else f.tbr) * 125 * duration).roundToLong() else 0L

    private fun qualities(raw: JSONObject): JSONArray {
        val duration = raw.optDouble("duration", 0.0).let { if (it.isNaN()) 0.0 else it }
        val list = raw.optJSONArray("formats")
        val formats = (0 until (list?.length() ?: 0)).mapNotNull { list!!.optJSONObject(it) }.map { F(it) }
            .filter { !it.id.contains("drc") && it.o.optString("protocol") != "mhtml" }
        val out = JSONArray()
        if (formats.isEmpty()) {
            // The site names no formats: take what it gives; the file decides video or audio.
            out.put(q("video", "plain", "b", raw.optLong("filesize", raw.optLong("filesize_approx", 0))).put("height", 0))
            return out
        }

        // Audio: best first, one row per level, M4A preferred at each level.
        val audio = formats.filter { it.audioOnly }.sortedWith(compareByDescending<F> { if (it.abr > 0) it.abr else it.tbr }.thenByDescending { it.ext == "m4a" })
        val bestAudio = audio.firstOrNull()
        if (ffmpeg && formats.any { it.hasAudio }) {
            out.put(q("audio", "mp3", "ba/b", bestAudio?.let { guess(it, duration) } ?: 0).put("mp3", true))
        } else if (!ffmpeg) {
            // No ffmpeg: the sound is downloaded as it is (stereo M4A first — every
            // phone decodes it, and MP3 is stereo anyway — else the best, else the
            // smallest file with picture and sound) and turned into MP3 on the
            // phone ([Mp3]).
            val stereo = audio.filter { it.channels <= 2 }
            val source = stereo.firstOrNull { it.ext == "m4a" } ?: stereo.firstOrNull()
                ?: audio.firstOrNull { it.ext == "m4a" } ?: bestAudio
                ?: formats.filter { it.hasVideo && it.hasAudio && it.acodec != null }.minByOrNull { it.height }
            if (source != null) {
                val bytes = if (duration > 0) (duration * Mp3.KBPS * 125).roundToLong() else 0L
                out.put(q("audio", "mp3x", source.id, bytes).put("mp3", true))
            }
        }
        val levels = LinkedHashMap<Int, F>()
        for (f in audio) {
            val kbps = if (f.abr > 0) f.abr else f.tbr
            val level = when {
                kbps >= 112 -> 2
                kbps >= 64 -> 1
                else -> 0
            }
            val cur = levels[level]
            if (cur == null || (f.ext == "m4a" && cur.ext != "m4a")) levels[level] = f
        }
        for (f in levels.values.sortedByDescending { if (it.abr > 0) it.abr else it.tbr }) {
            out.put(
                q("audio", "plain", f.id, guess(f, duration))
                    .put("ext", f.ext).put("abr", (if (f.abr > 0) f.abr else f.tbr).toInt())
            )
        }
        if (audio.isEmpty() && !ffmpeg) {
            // Only files with picture and sound: take the sound out of one.
            formats.filter { it.hasVideo && it.aac && (it.ext == "mp4" || it.ext == "m4a") }
                .minByOrNull { it.height }
                ?.let { out.put(q("audio", "extract", it.id, guess(it, duration) / 8).put("ext", "m4a")) }
        }

        // Video: one row per height, largest first.
        val withSound = formats.filter { it.hasVideo && it.hasAudio }
        val pictureOnly = formats.filter { it.hasVideo && !it.hasAudio }
        val m4a = audio.firstOrNull { it.ext == "m4a" }
        val heights = formats.filter { it.hasVideo }.map { it.height }.distinct().sortedDescending()
        for (h in heights) {
            val prog = withSound.filter { it.height == h }
                .sortedWith(compareByDescending<F> { it.ext == "mp4" }.thenByDescending { it.tbr }).firstOrNull()
            if (ffmpeg) {
                val pic = pictureOnly.filter { it.height == h }
                    .sortedWith(compareByDescending<F> { it.ext == "mp4" }.thenByDescending { it.avc }.thenByDescending { it.tbr }).firstOrNull()
                val sound = if (pic?.ext == "mp4") m4a ?: bestAudio else bestAudio
                when {
                    pic != null && sound != null && (prog == null || pic.tbr > prog.tbr) ->
                        out.put(q("video", "plain", "${pic.id}+${sound.id}", guess(pic, duration) + guess(sound, duration)).put("height", h))
                    prog != null -> out.put(q("video", "plain", prog.id, guess(prog, duration)).put("height", h))
                    pic != null -> out.put(q("video", "plain", pic.id, guess(pic, duration)).put("height", h))
                }
            } else {
                val pic = pictureOnly.filter { it.height == h && it.avc && it.ext == "mp4" }.maxByOrNull { it.tbr }
                when {
                    prog != null && (pic == null || m4a == null || prog.tbr >= pic.tbr) ->
                        out.put(q("video", "plain", prog.id, guess(prog, duration)).put("height", h))
                    pic != null && m4a != null ->
                        out.put(
                            q("video", "mux", "${pic.id}+${m4a.id}", guess(pic, duration) + guess(m4a, duration))
                                .put("height", h).put("video", pic.id).put("audio", m4a.id)
                        )
                }
            }
        }
        if (out.length() == 0) out.put(q("video", "plain", "b", 0).put("height", 0))
        return out
    }

    // ---- Download ----------------------------------------------------------

    /**
     * Downloads [quality] of [url] into [dir] as `dl-<id>.<ext>` and returns
     * the file. Removes every partial file when it fails or is canceled.
     * [title] goes into an MP3's tag; [onStage] is told "mp3" when the
     * download is over and the conversion to MP3 starts.
     */
    fun download(
        context: Context,
        id: String,
        url: String,
        quality: JSONObject,
        dir: File,
        title: String,
        isCanceled: () -> Boolean,
        onStage: (String) -> Unit,
        onProgress: (Float) -> Unit,
    ): File {
        val prefix = "dl-" + id.replace(Regex("[^A-Za-z0-9_-]"), "")
        val mode = quality.optString("mode", "plain")
        val format = quality.optString("format", "b")
        try {
            ensureReady(context, withFfmpeg = true, isCanceled = isCanceled)
            if (isCanceled()) throw YoutubeDL.CanceledException()
            when (mode) {
                "mux" -> {
                    val v = fetch(id, url, quality.optString("video"), File(dir, "$prefix.v.%(ext)s"), emptyList()) { onProgress(it * 0.85f) }
                    if (isCanceled()) throw YoutubeDL.CanceledException()
                    val a = fetch(id, url, quality.optString("audio"), File(dir, "$prefix.a.%(ext)s"), emptyList()) { onProgress(85f + it * 0.13f) }
                    val out = File(dir, "$prefix.mp4")
                    Mux.copy(listOf(v to "video/", a to "audio/"), out)
                    v.delete(); a.delete()
                    return out
                }
                "extract" -> {
                    val src = fetch(id, url, format, File(dir, "$prefix.s.%(ext)s"), emptyList()) { onProgress(it * 0.95f) }
                    val out = File(dir, "$prefix.m4a")
                    Mux.copy(listOf(src to "audio/"), out)
                    src.delete()
                    return out
                }
                "mp3x" -> {
                    val src = fetch(id, url, format, File(dir, "$prefix.s.%(ext)s"), emptyList()) { onProgress(it * 0.6f) }
                    if (isCanceled()) throw YoutubeDL.CanceledException()
                    onStage("mp3")
                    val out = File(dir, "$prefix.mp3")
                    Mp3.encode(src, out, title, isCanceled) { onProgress(60f + it * 0.4f) }
                    src.delete()
                    return out
                }
                "mp3" -> return fetch(
                    id, url, format, File(dir, "$prefix.%(ext)s"),
                    listOf("-x", "--audio-format", "mp3", "--audio-quality", "0"), onProgress
                )
                else -> {
                    val extra = if (ffmpeg && format.contains('+')) listOf("--merge-output-format", "mp4") else emptyList()
                    return fetch(id, url, format, File(dir, "$prefix.%(ext)s"), extra, onProgress)
                }
            }
        } catch (e: Throwable) {
            // Everything of this download but its record (the Downloads page offers "download again").
            dir.listFiles()?.filter { it.name.startsWith("$prefix.") && !it.name.endsWith(".json") }?.forEach { it.delete() }
            throw e
        }
    }

    /** One yt-dlp run; returns the file it wrote (the template's name). */
    private fun fetch(
        id: String,
        url: String,
        format: String,
        template: File,
        extra: List<String>,
        onProgress: (Float) -> Unit,
    ): File {
        val request = YoutubeDLRequest(url)
        request.addOption("--no-playlist")
        request.addOption("--no-mtime")
        request.addOption("--no-warnings")
        request.addOption("--no-part")
        if (!ffmpeg) request.addOption("--fixup", "never")
        request.addOption("-f", format)
        request.addOption("-o", template.absolutePath)
        var i = 0
        while (i < extra.size) {
            if (i + 1 < extra.size && !extra[i + 1].startsWith("-")) {
                request.addOption(extra[i], extra[i + 1]); i += 2
            } else {
                request.addOption(extra[i]); i += 1
            }
        }
        // "137+140" downloads two parts, each reported 0→100: spread them over
        // the bar so it never jumps back.
        val parts = format.substringBefore('/').split('+').size.coerceAtLeast(1)
        var part = 0
        var last = 0f
        var shown = 0f
        locked {
            YoutubeDL.getInstance().execute(request, id) { progress, _, _ ->
                val p = progress.coerceIn(0f, 100f)
                if (p + 50f < last && part < parts - 1) part++
                last = p
                val total = (part * 100f + p) / parts
                if (total >= shown) {
                    shown = total
                    onProgress(total)
                }
            }
        }
        val stem = template.name.substringBefore(".%(ext)s")
        return template.parentFile?.listFiles()
            ?.filter { it.name.startsWith("$stem.") && it.name.removePrefix("$stem.").none { c -> c == '.' } && !it.name.endsWith(".json") && !it.name.endsWith(".ytdl") }
            ?.maxByOrNull { it.length() }
            ?: throw IllegalStateException("no file")
    }
}

/** Joins tracks into one MP4 with Android's own muxer (no ffmpeg, no re-encoding). */
object Mux {
    /** Copies the first track whose type starts with each prefix ("video/", "audio/") into [out]. */
    fun copy(sources: List<Pair<File, String>>, out: File) {
        val tracks = ArrayList<Triple<MediaExtractor, Int, Int>>()
        val extractors = ArrayList<MediaExtractor>()
        val muxer = MediaMuxer(out.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        try {
            var maxSample = 1 shl 20
            for ((file, prefix) in sources) {
                val ex = MediaExtractor()
                extractors.add(ex)
                ex.setDataSource(file.absolutePath)
                val t = (0 until ex.trackCount).firstOrNull {
                    ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith(prefix) == true
                } ?: throw IllegalStateException("no $prefix track in ${file.name}")
                ex.selectTrack(t)
                val fmt = ex.getTrackFormat(t)
                if (fmt.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) maxSample = maxOf(maxSample, fmt.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
                if (prefix == "video/" && fmt.containsKey(MediaFormat.KEY_ROTATION)) muxer.setOrientationHint(fmt.getInteger(MediaFormat.KEY_ROTATION))
                tracks.add(Triple(ex, t, muxer.addTrack(fmt)))
            }
            muxer.start()
            val buffer = ByteBuffer.allocateDirect(maxOf(maxSample, 8 shl 20))
            val info = MediaCodec.BufferInfo()
            val live = tracks.toMutableList()
            // Interleave by time: always write the track that is furthest behind.
            while (live.isNotEmpty()) {
                val next = live.minByOrNull { it.first.sampleTime }!!
                val ex = next.first
                buffer.clear()
                val size = ex.readSampleData(buffer, 0)
                if (size < 0) {
                    live.remove(next)
                    continue
                }
                info.set(0, size, ex.sampleTime, if (ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                muxer.writeSampleData(next.third, buffer, info)
                ex.advance()
            }
            muxer.stop()
        } catch (e: Throwable) {
            out.delete()
            throw e
        } finally {
            try {
                muxer.release()
            } catch (_: Throwable) {
            }
            extractors.forEach { it.release() }
        }
    }
}
