package net.runasp.telecinema

import android.content.Context
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_common.SharedPrefsHelper
import com.yausername.youtubedl_common.utils.ZipUtils
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArraySet
import java.util.zip.Inflater
import java.util.zip.InflaterInputStream

/**
 * The downloader's two big archives — Python with yt-dlp's needs (~14 MB) and
 * ffmpeg's libraries (~35 MB) — are not inside the APK (see `packaging` in
 * android/app/build.gradle.kts): this fetches them the first time they are
 * needed and unpacks them where youtubedl-android looks for them.
 *
 * They come straight out of the library's own release files on Maven Central
 * (an .aar is a zip; only the bytes of the one archive for this phone's
 * processor are requested), so no server of ours is involved. Each archive is
 * checked against the SHA-256 pinned below before it is used. A cut download
 * goes on from where it stopped.
 *
 * How the library is told: its `init` unpacks `lib<name>.zip.so` from the
 * APK's native folder only when the unpacked folder is missing or the size it
 * remembered (its "…LibVersion" preference) differs from that file's size.
 * With the archive left out of the APK that size is 0, so a folder put there
 * by us plus the remembered size "0" makes `init` use it as it is. This leans
 * on those two details of youtubedl-android [VERSION]; the build fails when
 * the dependency's version and [VERSION] differ, so an update of the library
 * can't slip through without new pins (and a look at its `init`).
 *
 * An APK built with the archives inside keeps working: then nothing is fetched.
 */
object EnginePack {
    /** The youtubedl-android release the pins below belong to. */
    const val VERSION = "0.18.1"
    private const val REPO = "https://repo1.maven.org/maven2/io/github/junkfood02/youtubedl-android"

    /** Where one archive sits inside its .aar: first byte, packed (deflate) length, real length, SHA-256. */
    internal class Pin(val offset: Long, val packed: Long, val size: Long, val sha256: String)

    enum class Part(val folder: String, val module: String, val lib: String, val pref: String, private val pins: Map<String, Pin>) {
        PYTHON(
            "python", "library", "libpython.zip.so", "pythonLibVersion",
            mapOf(
                "arm64-v8a" to Pin(3062405, 14052725, 14305904, "7edecb6c9bd3a94456168d44911d8aea9f917bedef90c320a29500d92ac3eb62"),
                "armeabi-v7a" to Pin(17551241, 12571232, 12822487, "4d860f1434442c69f128279705806916def2b323d1b43b7fa6ada7dfab0a0571"),
                "x86" to Pin(30518666, 13711470, 13979299, "66ebb37673d4f005f56e4b433907026e23064fc74e0a10aadd3144de20d8bc82"),
                "x86_64" to Pin(44696446, 14046902, 14302766, "27caa316e09681ada860fdb6b35c1914e541e266e674141361758ac127fe2f15"),
            ),
        ),
        FFMPEG(
            "ffmpeg", "ffmpeg", "libffmpeg.zip.so", "ffmpegLibVersion",
            mapOf(
                "arm64-v8a" to Pin(143854, 35438741, 35624931, "4664a895283f9f31786be39b0c484c1f96631f02c7c7f9c70a4a4a2da324a092"),
                "armeabi-v7a" to Pin(35794629, 30317526, 30476956, "5b4a436358e28fc0f0788f5f917dcce9d35c0107b7454ca78dda3191e6dc120c"),
                "x86" to Pin(66340534, 34327004, 34544829, "45652e124a27c823fdd76c31207caaf5879eab1e3c69677dd2e89df4e6bc6b50"),
                "x86_64" to Pin(100894712, 38391830, 38595503, "79a442979bfc0363fcdd7e47f75daf022891e84fc01f3fdd866af785d22321ef"),
            ),
        );

        internal fun pin(abi: String): Pin = pins[abi] ?: throw IOException("no downloader engine for $abi")
        internal val url get() = "$REPO/$module/$VERSION/$module-$VERSION.aar"
    }

    /** A fetch going on now: [done] of [total] bytes of [part]. */
    class Progress(val part: Part, val done: Long, val total: Long) {
        val percent get() = if (total > 0) (done * 100 / total).toInt().coerceIn(0, 100) else 0
        val megabytes get() = ((total + 500_000) / 1_000_000).toInt().coerceAtLeast(1)
    }

    /** The fetch going on now (for a screen that opens in the middle of it), or null. */
    @Volatile var progress: Progress? = null
        private set

    /** Told on every step of a fetch, and `null` when it ends (any thread). */
    val listeners = CopyOnWriteArraySet<(Progress?) -> Unit>()

    private fun tell(p: Progress?) {
        progress = p
        // The Downloads page, when the app is open.
        SocialBus.send(
            if (p == null) mapOf("id" to "", "prepare" to false)
            else mapOf("id" to "", "prepare" to true, "done" to p.done.toDouble(), "total" to p.total.toDouble())
        )
        for (l in listeners) {
            try {
                l(p)
            } catch (_: Throwable) {
            }
        }
    }

    /** The processor type this app runs as (the name of its native library folder). */
    private fun abi(context: Context): String =
        when (File(context.applicationInfo.nativeLibraryDir).name) {
            "arm64" -> "arm64-v8a"
            "arm" -> "armeabi-v7a"
            "x86_64" -> "x86_64"
            "x86" -> "x86"
            else -> android.os.Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64-v8a"
        }

    private fun root(context: Context) = File(context.noBackupFilesDir, YoutubeDL.baseName)
    private fun folder(context: Context, part: Part) = File(File(root(context), "packages"), part.folder)
    private fun marker(context: Context, part: Part) = File(folder(context, part), ".telecinema-pack")
    private fun stamp(pin: Pin) = "$VERSION ${pin.sha256}"

    /** Whether [part] is in place (in the APK, or fetched and unpacked) — no network. */
    fun ready(context: Context, part: Part): Boolean {
        val app = context.applicationContext
        if (bundled(app, part)) return true
        return try {
            marker(app, part).readText() == stamp(part.pin(abi(app)))
        } catch (_: Throwable) {
            false
        }
    }

    private fun bundled(context: Context, part: Part) = File(context.applicationInfo.nativeLibraryDir, part.lib).length() > 0

    private val locks = Part.values().associateWith { Any() }

    /**
     * Makes sure [part] is unpacked where the library expects it; fetches it
     * first when needed (a network error is an [IOException] whose message
     * starts with "Unable to download"). Call before the library's `init`.
     */
    fun ensure(context: Context, part: Part, isCanceled: () -> Boolean = { false }) {
        val app = context.applicationContext
        // The archive ships in this APK: the library unpacks it itself.
        if (bundled(app, part)) return
        synchronized(locks.getValue(part)) {
            val pin = part.pin(abi(app))
            val dir = folder(app, part)
            if (!ready(app, part)) {
                if (dir.isDirectory && SharedPrefsHelper.get(app, part.pref) == pin.size.toString()) {
                    // Unpacked by an earlier version of the app that carried this very archive: keep it.
                    marker(app, part).writeText(stamp(pin))
                } else {
                    install(app, part, pin, dir, isCanceled)
                }
            }
            // "The archive in the APK has size 0, as when this folder was unpacked": init leaves it alone.
            if (SharedPrefsHelper.get(app, part.pref) != "0") SharedPrefsHelper.update(app, part.pref, "0")
        }
    }

    private fun install(context: Context, part: Part, pin: Pin, dir: File, isCanceled: () -> Boolean) {
        val work = File(root(context), "fetch").apply { mkdirs() }
        val packed = File(work, "${part.folder}-$VERSION.part")
        val zip = File(work, "${part.folder}-$VERSION.zip")
        // Leftovers of another version.
        work.listFiles()?.filter { it.name.startsWith("${part.folder}-") && it != packed && it != zip }?.forEach { it.delete() }
        try {
            tell(Progress(part, packed.length().coerceAtMost(pin.packed), pin.packed))
            if (!(zip.length() == pin.size && sha256(zip) == pin.sha256)) {
                zip.delete()
                fetch(part, pin, packed, isCanceled)
                inflate(packed, zip)
                if (zip.length() != pin.size || sha256(zip) != pin.sha256) {
                    // Not the file that was pinned: never unpack it; start clean next time.
                    packed.delete()
                    zip.delete()
                    throw IOException("downloader engine checksum mismatch (${part.folder})")
                }
                packed.delete()
            }
            dir.deleteRecursively()
            dir.mkdirs()
            try {
                ZipUtils.unzip(zip, dir)
                marker(context, part).writeText(stamp(pin))
            } catch (e: Throwable) {
                dir.deleteRecursively()
                throw e
            }
            zip.delete()
        } finally {
            tell(null)
        }
    }

    /** Downloads the archive's packed bytes into [packed], going on from what is already there. */
    private fun fetch(part: Part, pin: Pin, packed: File, isCanceled: () -> Boolean) {
        if (packed.length() > pin.packed) packed.delete()
        var failures = 0
        while (packed.length() < pin.packed) {
            if (isCanceled()) throw YoutubeDL.CanceledException()
            val have = packed.length()
            try {
                val c = URL(part.url).openConnection() as HttpURLConnection
                c.connectTimeout = 15_000
                c.readTimeout = 30_000
                c.setRequestProperty("Range", "bytes=${pin.offset + have}-${pin.offset + pin.packed - 1}")
                c.setRequestProperty("Accept-Encoding", "identity")
                try {
                    // 206 = exactly the bytes asked for; anything else is not what was pinned.
                    if (c.responseCode != HttpURLConnection.HTTP_PARTIAL) throw IOException("HTTP ${c.responseCode}")
                    c.inputStream.use { input ->
                        RandomAccessFile(packed, "rw").use { out ->
                            out.seek(have)
                            val buffer = ByteArray(1 shl 16)
                            var done = have
                            var shown = -1
                            while (true) {
                                if (isCanceled()) throw YoutubeDL.CanceledException()
                                val n = input.read(buffer)
                                if (n < 0) break
                                out.write(buffer, 0, n)
                                done += n
                                val p = Progress(part, done, pin.packed)
                                if (p.percent != shown) {
                                    shown = p.percent
                                    tell(p)
                                }
                            }
                        }
                    }
                } finally {
                    c.disconnect()
                }
                if (packed.length() > have) failures = 0
            } catch (e: YoutubeDL.CanceledException) {
                throw e
            } catch (e: IOException) {
                // What arrived stays; three tries in a row without a byte give up (the next start goes on from here).
                if (packed.length() == have && ++failures >= 3) {
                    throw IOException("Unable to download the downloader engine (${part.folder}): ${e.message}", e)
                }
                try {
                    Thread.sleep(1500)
                } catch (_: InterruptedException) {
                    throw IOException("Unable to download the downloader engine (${part.folder}): interrupted")
                }
            }
        }
    }

    private fun inflate(packed: File, zip: File) {
        val inflater = Inflater(true)
        try {
            InflaterInputStream(packed.inputStream().buffered(1 shl 16), inflater, 1 shl 16).use { input ->
                zip.outputStream().buffered(1 shl 16).use { input.copyTo(it, 1 shl 16) }
            }
        } catch (e: Throwable) {
            zip.delete()
            packed.delete()
            throw IOException("downloader engine could not be unpacked", e)
        } finally {
            inflater.end()
        }
    }

    private fun sha256(file: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(1 shl 16)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                md.update(buffer, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }
}
