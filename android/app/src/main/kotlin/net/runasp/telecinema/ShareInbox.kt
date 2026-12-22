package net.runasp.telecinema

import android.Manifest
import android.app.Activity
import android.app.Dialog
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.ColorStateList
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Outline
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.view.Window
import android.view.WindowManager
import android.widget.CheckBox
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * A link for the Flutter side: a shared link while signed out (the app opens
 * Downloads with it after sign-in), or "telecinema://downloads" from a
 * download notification. Dart calls `take()` on start and on each `shared` ping.
 */
object ShareInbox {
    const val OPEN_DOWNLOADS = "telecinema://downloads"
    private var pending: String? = null
    private var channel: MethodChannel? = null

    /** The first http(s) link in a shared text ("Look at this! https://…"). */
    fun linkIn(text: String?): String? =
        text?.let { Regex("""https?://\S+""").find(it)?.value?.trimEnd('.', ',', ')', '"', '\'') }

    @Synchronized
    fun offer(link: String) {
        pending = link
        channel?.invokeMethod("shared", null)
    }

    @Synchronized
    fun attach(engine: FlutterEngine) {
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, "telecinema/share_in")
        ch.setMethodCallHandler { call, result ->
            if (call.method == "take") {
                synchronized(this) {
                    result.success(pending)
                    pending = null
                }
            } else {
                result.notImplemented()
            }
        }
        channel = ch
    }

    @Synchronized
    fun detach() {
        channel = null
    }

    /** Set by the app on every sign-in / sign-out. */
    fun signedIn(context: Context): Boolean =
        context.getSharedPreferences("social_dl", Context.MODE_PRIVATE).getBoolean("signed_in", false)
}


/**
 * "Share → Download with TeleCinema" from YouTube, Instagram, TikTok…: a sheet
 * at the bottom, over the other app, in the app's own colours. It reads the
 * link, lists the qualities (audio first, then video), and the picked one
 * downloads in the background with a progress notification. A playlist link
 * lists its videos to tick, then one quality for all of them. TeleCinema itself
 * doesn't open. While signed out, the app opens instead (to sign in) and shows
 * the link on the Downloads page.
 */
class ShareReceiverActivity : Activity() {
    private val main = Handler(Looper.getMainLooper())
    private var sheet: Dialog? = null
    private var body: FrameLayout? = null
    private var pendingJobs: List<JSONObject>? = null
    private var closed = false
    private var reading = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handle(intent)
    }

    /** Another share while this sheet is open: start over with the new link. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    private fun handle(intent: Intent?) {
        val link = if (intent?.action == Intent.ACTION_SEND) {
            ShareInbox.linkIn(intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString())
                ?: ShareInbox.linkIn(intent.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString())
        } else {
            null
        }
        when {
            link == null -> {
                Toast.makeText(this, R.string.dl_err_no_link, Toast.LENGTH_LONG).show()
                close()
            }
            !ShareInbox.signedIn(this) -> {
                ShareInbox.offer(link)
                openApp()
                close()
            }
            else -> read(link)
        }
    }

    private fun openApp() {
        packageManager.getLaunchIntentForPackage(packageName)?.let { open ->
            open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            startActivity(open)
        }
    }

    // ---- Look --------------------------------------------------------------

    private fun dp(v: Int) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics).toInt()
    private fun color(id: Int) = getColor(id)
    private val accent get() = color(R.color.tc_accent)
    private val text1 get() = color(R.color.tc_text)
    private val text2 get() = color(R.color.tc_text2)
    private val well get() = color(R.color.tc_well)

    private fun rounded(fill: Int, radius: Int) = GradientDrawable().apply {
        setColor(fill)
        cornerRadius = dp(radius).toFloat()
    }

    private fun label(text: CharSequence, sp: Float, color: Int, bold: Boolean = false, lines: Int = 1) =
        TextView(this).apply {
            this.text = text
            setTextSize(TypedValue.COMPLEX_UNIT_SP, sp)
            setTextColor(color)
            if (bold) setTypeface(typeface, Typeface.BOLD)
            maxLines = lines
            ellipsize = TextUtils.TruncateAt.END
            textAlignment = View.TEXT_ALIGNMENT_VIEW_START
        }

    private fun icon(res: Int, tint: Int, size: Int) = ImageView(this).apply {
        setImageResource(res)
        imageTintList = ColorStateList.valueOf(tint)
        layoutParams = LinearLayout.LayoutParams(dp(size), dp(size))
    }

    private fun ripple(radius: Int) = RippleDrawable(
        ColorStateList.valueOf((accent and 0x00FFFFFF) or 0x33000000), null, rounded(Color.WHITE, radius),
    )

    /** The sheet: handle, title + close, then [body] (reading / list / error). */
    private fun ensureSheet(): FrameLayout {
        body?.let { return it }
        val content = FrameLayout(this)
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutDirection = View.LAYOUT_DIRECTION_LOCALE
            background = GradientDrawable().apply {
                setColor(color(R.color.tc_surface))
                val r = dp(24).toFloat()
                cornerRadii = floatArrayOf(r, r, r, r, 0f, 0f, 0f, 0f)
            }
            setPadding(0, dp(10), 0, dp(16))
            // Drag-handle look, as the app's own sheets.
            addView(View(context).apply { background = rounded(color(R.color.tc_handle), 2) },
                LinearLayout.LayoutParams(dp(36), dp(4)).apply { gravity = Gravity.CENTER_HORIZONTAL; bottomMargin = dp(8) })
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(20), dp(4), dp(8), dp(4))
                addView(icon(R.drawable.ic_dl_download, accent, 22))
                addView(label(getString(R.string.share_label), 16f, text1, bold = true),
                    LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(10) })
                addView(ImageView(context).apply {
                    setImageResource(R.drawable.ic_dl_close)
                    imageTintList = ColorStateList.valueOf(text2)
                    setPadding(dp(10), dp(10), dp(10), dp(10))
                    background = ripple(20)
                    contentDescription = getString(R.string.dl_cancel)
                    setOnClickListener { sheet?.dismiss() }
                }, LinearLayout.LayoutParams(dp(44), dp(44)))
            })
            addView(content, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
        }
        val d = Dialog(this).apply {
            requestWindowFeature(Window.FEATURE_NO_TITLE)
            setContentView(root)
            setCanceledOnTouchOutside(true)
            setOnDismissListener { close() }
            window?.apply {
                setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
                setGravity(Gravity.BOTTOM)
                val w = minOf(resources.displayMetrics.widthPixels, dp(560))
                setLayout(w, ViewGroup.LayoutParams.WRAP_CONTENT)
                addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
                setDimAmount(0.45f)
                attributes = attributes.apply { windowAnimations = android.R.style.Animation_InputMethod }
            }
        }
        sheet = d
        body = content
        d.show()
        return content
    }

    private fun setBody(view: View) {
        val content = ensureSheet()
        content.removeAllViews()
        content.addView(view, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT))
    }

    private fun close() {
        if (closed) return
        closed = true
        finish()
    }

    // ---- 1. Reading the link ----------------------------------------------

    private fun read(link: String) {
        val run = ++reading
        val status = label(getString(R.string.dl_reading), 14f, text2, lines = 3)
        setBody(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(20), dp(20), dp(20), dp(20))
            addView(ProgressBar(context).apply { indeterminateTintList = ColorStateList.valueOf(accent) },
                LinearLayout.LayoutParams(dp(28), dp(28)))
            addView(status, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(14) })
        })
        // The first time on this phone the downloader itself is fetched: say so, with how far it is.
        val onEngine: (EnginePack.Progress?) -> Unit = { p ->
            main.post {
                if (run == reading) status.text = if (p == null) getString(R.string.dl_reading) else getString(R.string.dl_preparing, p.megabytes) + " ${p.percent}%"
            }
        }
        EnginePack.listeners.add(onEngine)
        thread(name = "share-info") {
            try {
                val info = try {
                    SocialEngine.info(this, link)
                } finally {
                    EnginePack.listeners.remove(onEngine)
                }
                val picture = info.optString("thumbnail").takeIf { it.startsWith("http") }?.let { thumb(it) }
                main.post {
                    if (closed || run != reading) return@post
                    if (info.optBoolean("playlist")) pickVideos(info) else pick(info, picture)
                }
            } catch (e: Throwable) {
                main.post { if (!closed && run == reading) fail(getString(ShareErrors.of(e.message))) }
            }
            SocialEngine.updateIfDue(this)
        }
    }

    private fun thumb(url: String): Bitmap? = try {
        val c = URL(url).openConnection() as HttpURLConnection
        c.connectTimeout = 5000
        c.readTimeout = 5000
        c.inputStream.use { BitmapFactory.decodeStream(it) }
    } catch (_: Throwable) {
        null
    }

    private fun fail(message: String) {
        setBody(LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(20), dp(18), dp(20), dp(18))
            addView(icon(R.drawable.ic_dl_error, color(android.R.color.holo_red_light), 24))
            addView(label(message, 14f, text1, lines = 4),
                LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(14) })
        })
    }

    // ---- 2. The qualities ---------------------------------------------------

    /** The link: picture (or an icon), title and a line under it. */
    private fun card(picture: Bitmap?, title: String, meta: String, iconRes: Int = R.drawable.ic_dl_video): View =
        LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = rounded(well, 14)
            setPadding(dp(10), dp(10), dp(12), dp(10))
            addView(ImageView(context).apply {
                if (picture != null) setImageBitmap(picture) else {
                    setImageResource(iconRes)
                    imageTintList = ColorStateList.valueOf(text2)
                    setPadding(dp(18), dp(10), dp(18), dp(10))
                }
                scaleType = ImageView.ScaleType.CENTER_CROP
                background = rounded(color(R.color.tc_handle), 10)
                outlineProvider = object : ViewOutlineProvider() {
                    override fun getOutline(view: View, outline: Outline) {
                        outline.setRoundRect(0, 0, view.width, view.height, dp(10).toFloat())
                    }
                }
                clipToOutline = true
            }, LinearLayout.LayoutParams(dp(112), dp(63)))
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                addView(label(title, 14f, text1, bold = true, lines = 2))
                if (meta.isNotEmpty()) addView(label(meta, 12f, text2).apply { setPadding(0, dp(4), 0, 0) })
            }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(12) })
        }

    private fun header(text: String) = label(text, 12f, accent, bold = true).apply {
        letterSpacing = 0.06f
        setPadding(dp(8), dp(14), dp(8), dp(6))
    }

    /** Long lists scroll inside the sheet (at most [part] of the screen). */
    private fun scrolling(list: View, part: Float = 0.7f): View {
        val scroll = ScrollView(this).apply {
            isVerticalScrollBarEnabled = false
            addView(list)
        }
        val box = object : FrameLayout(this) {
            override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
                val max = (resources.displayMetrics.heightPixels * part).toInt()
                super.onMeasure(widthMeasureSpec, MeasureSpec.makeMeasureSpec(max, MeasureSpec.AT_MOST))
            }
        }
        box.addView(scroll)
        return box
    }

    /** The quality rows of [info], audio first; [onPick] gets the tapped one. */
    private fun qualityRows(list: LinearLayout, info: JSONObject, onPick: (JSONObject) -> Unit) {
        val qualities = info.optJSONArray("qualities")
        val items = (0 until (qualities?.length() ?: 0)).mapNotNull { qualities!!.optJSONObject(it) }
        for ((kind, title) in listOf("audio" to R.string.dl_audio, "video" to R.string.dl_video)) {
            val rows = items.filter { it.optString("kind") == kind }
            if (rows.isEmpty()) continue
            list.addView(header(getString(title)))
            for (q in rows) list.addView(row(q, kind == "audio") { onPick(q) })
        }
    }

    private fun pick(info: JSONObject, picture: Bitmap?) {
        val list = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(4), dp(12), dp(4))
        }
        val meta = listOf(info.optString("extractor_key"), info.optString("uploader")).filter { it.isNotBlank() }.joinToString(" · ")
        list.addView(card(picture, info.optString("title"), meta),
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { bottomMargin = dp(4) })
        qualityRows(list, info) { q ->
            start(listOf(job(info.optString("webpage_url"), info.optString("title"), info.optString("extractor_key"), info.optString("thumbnail"), q, System.currentTimeMillis(), 0)))
        }
        setBody(scrolling(list))
    }

    // ---- 2b. A playlist: its videos, then one quality for all ---------------

    private fun playlistCard(info: JSONObject, count: Int): View {
        val meta = listOf(getString(R.string.dl_videos_n, count), info.optString("extractor_key"), info.optString("uploader"))
            .filter { it.isNotBlank() }.joinToString(" · ")
        return card(null, info.optString("title"), meta, R.drawable.ic_dl_list)
    }

    private fun duration(seconds: Long): String {
        if (seconds <= 0) return ""
        val h = seconds / 3600
        val m = seconds % 3600 / 60
        val sec = seconds % 60
        return if (h > 0) String.format(java.util.Locale.US, "%d:%02d:%02d", h, m, sec) else String.format(java.util.Locale.US, "%d:%02d", m, sec)
    }

    private fun tick(checked: Boolean) = CheckBox(this).apply {
        isChecked = checked
        buttonTintList = ColorStateList(arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf()), intArrayOf(accent, text2))
        // The whole row is the button.
        isClickable = false
        isFocusable = false
    }

    private fun pickVideos(info: JSONObject) {
        val array = info.optJSONArray("entries")
        val entries = (0 until (array?.length() ?: 0)).mapNotNull { array!!.optJSONObject(it) }
        val chosen = BooleanArray(entries.size) { true }
        val ticks = ArrayList<CheckBox>()
        val all = tick(true)
        val go = label("", 15f, Color.WHITE, bold = true).apply {
            gravity = Gravity.CENTER
            textAlignment = View.TEXT_ALIGNMENT_CENTER
            background = rounded(accent, 14)
            minimumHeight = dp(48)
            setPadding(dp(16), dp(12), dp(16), dp(12))
        }
        fun sync() {
            val n = chosen.count { it }
            all.isChecked = n == entries.size
            go.text = getString(R.string.dl_download_n, n)
            go.isEnabled = n > 0
            go.alpha = if (n > 0) 1f else 0.4f
        }
        val list = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(4), dp(12), dp(4))
        }
        list.addView(playlistCard(info, entries.size),
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { bottomMargin = dp(4) })
        fun line(box: CheckBox, title: String, bold: Boolean, chip: String, onTap: () -> Unit) = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(48)
            setPadding(dp(4), dp(4), dp(12), dp(4))
            background = ripple(12)
            isClickable = true
            setOnClickListener { onTap() }
            addView(box)
            addView(label(title, 14f, text1, bold = bold, lines = 2),
                LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(6) })
            if (chip.isNotEmpty()) {
                addView(label(chip, 12f, text2).apply {
                    background = rounded(well, 8)
                    setPadding(dp(8), dp(3), dp(8), dp(3))
                }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { marginStart = dp(8) })
            }
        }
        list.addView(line(all, getString(R.string.dl_select_all), true, "") {
            val on = chosen.any { !it }
            for (i in chosen.indices) {
                chosen[i] = on
                ticks[i].isChecked = on
            }
            sync()
        })
        entries.forEachIndexed { i, e ->
            val box = tick(true)
            ticks.add(box)
            list.addView(line(box, e.optString("title").ifBlank { e.optString("url") }, false, duration(e.optLong("duration", 0))) {
                chosen[i] = !chosen[i]
                box.isChecked = chosen[i]
                sync()
            })
        }
        go.setOnClickListener { pickForAll(info, entries.filterIndexed { i, _ -> chosen[i] }) }
        sync()
        setBody(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(scrolling(list, 0.55f))
            addView(go, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                setMargins(dp(16), dp(10), dp(16), 0)
            })
        })
    }

    /** One quality for every picked video: each takes its best at or below it. */
    private fun pickForAll(info: JSONObject, entries: List<JSONObject>) {
        val list = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(12), dp(4), dp(12), dp(4))
        }
        list.addView(playlistCard(info, entries.size),
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { bottomMargin = dp(4) })
        list.addView(label(getString(R.string.dl_quality_all), 13f, text2).apply { setPadding(dp(8), dp(10), dp(8), 0) })
        qualityRows(list, info) { q ->
            val now = System.currentTimeMillis()
            start(entries.mapIndexed { i, e -> job(e.optString("url"), e.optString("title"), e.optString("site"), e.optString("thumbnail"), q, now, i) })
        }
        setBody(scrolling(list))
    }

    private fun qualityLabel(q: JSONObject): String = when {
        q.optBoolean("mp3") -> "MP3"
        q.optString("mode") == "auto" && q.optString("kind") == "audio" -> getString(R.string.dl_best)
        q.optString("mode") == "auto" && q.optInt("height", 0) > 0 -> getString(R.string.dl_up_to, "${q.optInt("height")}p")
        q.optString("kind") == "audio" -> {
            val ext = q.optString("ext").uppercase().ifEmpty { "M4A" }
            val abr = q.optInt("abr", 0)
            if (abr > 0) "$ext · $abr kbps" else ext
        }
        q.optInt("height", 0) > 0 -> "${q.optInt("height")}p"
        else -> getString(R.string.dl_best)
    }

    private fun size(bytes: Long): String {
        if (bytes <= 0) return ""
        val units = listOf("B", "KB", "MB", "GB")
        var v = bytes.toDouble()
        var u = 0
        while (v >= 1024 && u < units.size - 1) {
            v /= 1024; u++
        }
        return if (v >= 100 || u == 0) "${v.toInt()} ${units[u]}" else String.format(java.util.Locale.US, "%.1f %s", v, units[u])
    }

    private fun row(q: JSONObject, audio: Boolean, onTap: () -> Unit): View =
        LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            minimumHeight = dp(56)
            setPadding(dp(8), dp(8), dp(12), dp(8))
            background = ripple(12)
            isClickable = true
            setOnClickListener { onTap() }
            addView(FrameLayout(context).apply {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor((accent and 0x00FFFFFF) or 0x26000000)
                }
                addView(ImageView(context).apply {
                    setImageResource(if (audio) R.drawable.ic_dl_audio else R.drawable.ic_dl_video)
                    imageTintList = ColorStateList.valueOf(accent)
                }, FrameLayout.LayoutParams(dp(20), dp(20), Gravity.CENTER))
            }, LinearLayout.LayoutParams(dp(38), dp(38)))
            addView(label(qualityLabel(q), 15f, text1),
                LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply { marginStart = dp(14) })
            val s = size(q.optLong("bytes", 0))
            if (s.isNotEmpty()) {
                addView(label(s, 12f, text2).apply {
                    background = rounded(well, 8)
                    setPadding(dp(8), dp(3), dp(8), dp(3))
                })
            }
        }

    // ---- 3. Download in the background -------------------------------------

    private fun job(url: String, title: String, site: String, thumbnail: String, q: JSONObject, now: Long, index: Int): JSONObject {
        return JSONObject()
            .put("id", now.toString(36) + (0..999).random() + "x" + index)
            .put("url", url)
            .put("title", title)
            .put("site", site)
            .put("thumbnail", thumbnail)
            .put("quality", JSONObject(q.toString()))
            // A playlist keeps its order in the list (newest first).
            .put("createdAt", now - index)
    }

    private fun start(jobs: List<JSONObject>) {
        if (jobs.isEmpty()) return
        // One download: its size is known. A playlist: each video is checked when its turn comes.
        val extra = jobs.singleOrNull()?.optJSONObject("quality")?.optLong("bytes", 0) ?: 0L
        if (SocialStore.overLimit(this, extra)) {
            // Nothing is deleted to make room: the user decides.
            fail(getString(R.string.dl_err_limit))
            return
        }
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            pendingJobs = jobs
            sheet?.setOnDismissListener(null)
            sheet?.hide()
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 41)
            return
        }
        begin(jobs)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        pendingJobs?.let { begin(it) }
        pendingJobs = null
    }

    private fun begin(jobs: List<JSONObject>) {
        SocialDownloadService.enqueue(this, jobs)
        val text = if (jobs.size > 1) getString(R.string.dl_started_many, jobs.size) else getString(R.string.dl_started)
        Toast.makeText(this, text, Toast.LENGTH_SHORT).show()
        sheet?.setOnDismissListener(null)
        sheet?.dismiss()
        close()
    }

    override fun onDestroy() {
        sheet?.setOnDismissListener(null)
        sheet?.dismiss()
        closed = true
        super.onDestroy()
    }
}
