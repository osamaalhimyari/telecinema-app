package net.runasp.telecinema

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ContentValues
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import cl.puntito.simple_pip_mode.PipCallbackHelperActivityWrapper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread

// Extends the simple_pip_mode wrapper so Picture-in-Picture callbacks (enter /
// exit / action buttons) reach the Flutter side.
class MainActivity : PipCallbackHelperActivityWrapper() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Room cameras: H.264 through the phone's video chip (CameraVideo.kt).
        CameraVideo(flutterEngine)
        // Push notifications (new room / invite to watch) use this channel;
        // high importance makes them pop up as an alert with sound.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("rooms", "Rooms and invites", NotificationManager.IMPORTANCE_HIGH)
            )
        }
        // "Save to device" (cached videos list): copies a cached video out of
        // the app's private storage into the shared Download/TeleCinema folder.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "telecinema/device_export")
            .setMethodCallHandler { call, result ->
                if (call.method != "saveToDownloads") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                val name = call.argument<String>("name")
                if (path == null || name == null) {
                    result.error("bad_args", "path and name are required", null)
                    return@setMethodCallHandler
                }
                // Before Android 10 shared storage needs the storage grant;
                // null tells the Dart side to request it and call again.
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
                    checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
                    PackageManager.PERMISSION_GRANTED
                ) {
                    result.success(null)
                    return@setMethodCallHandler
                }
                // A video can be several GB: copy off the main thread.
                thread {
                    try {
                        val saved = copyToDownloads(File(path), name)
                        runOnUiThread { result.success(saved) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("save_failed", e.message, null) }
                    }
                }
            }
    }

    /** Stream-copies [src] into Download/TeleCinema and returns its display path. */
    private fun copyToDownloads(src: File, name: String): String {
        val folder = Environment.DIRECTORY_DOWNLOADS + "/TeleCinema"
        val mime = MimeTypeMap.getSingleton()
            .getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
            ?: "application/octet-stream"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val uri = contentResolver.insert(collection, values)
                ?: throw IOException("could not create the file")
            try {
                val out = contentResolver.openOutputStream(uri)
                    ?: throw IOException("could not open the file")
                out.use { o -> src.inputStream().use { it.copyTo(o, 1 shl 20) } }
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
            } catch (e: Exception) {
                // Never leave a half-written file behind.
                contentResolver.delete(uri, null, null)
                throw e
            }
            return "$folder/$name"
        }

        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "TeleCinema")
        if (!dir.exists() && !dir.mkdirs()) throw IOException("could not create the folder")
        val base = name.substringBeforeLast('.', name)
        val ext = if (name.contains('.')) "." + name.substringAfterLast('.') else ""
        var target = File(dir, name)
        var n = 2
        while (target.exists()) target = File(dir, "$base (${n++})$ext")
        try {
            src.inputStream().use { input -> target.outputStream().use { input.copyTo(it, 1 shl 20) } }
        } catch (e: Exception) {
            target.delete()
            throw e
        }
        MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), arrayOf(mime), null)
        return "$folder/${target.name}"
    }
}
