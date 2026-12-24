package net.runasp.telecinema

import android.content.Context
import android.net.ConnectivityManager
import android.os.Build
import androidx.annotation.RequiresApi
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.prompt.Generation
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * Moby on the phone: the AI model built into some newer phones (Gemini Nano,
 * through Google ML Kit's Prompt API), used instead of the online model when
 * the phone has it. Channel `telecinema/on_device_ai`:
 *
 *  - `status`   → "available" | "downloadable" | "downloading" | "unavailable"
 *  - `download` → "started" | "metered" (not on mobile data) | "unavailable"
 *  - `generate` { prompt } → the answer text
 *
 * The phone decides whether it can: below Android 8 and on every phone
 * without the model the answer is "unavailable", and nothing else happens.
 */
object OnDeviceAi {
    private const val CHANNEL = "telecinema/on_device_ai"

    fun register(messenger: BinaryMessenger, context: Context) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            // The library needs Android 8: older phones never load it.
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                when (call.method) {
                    "status", "download" -> result.success("unavailable")
                    "generate" -> result.error("unavailable", null, null)
                    else -> result.notImplemented()
                }
                return@setMethodCallHandler
            }
            when (call.method) {
                "status" -> Model.status(result)
                "download" -> Model.download(context.applicationContext, result)
                "generate" -> Model.generate(call.argument<String>("prompt") ?: "", result)
                else -> result.notImplemented()
            }
        }
    }

    @RequiresApi(Build.VERSION_CODES.O)
    private object Model {
        private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        private var downloading = false

        private suspend fun statusName(): String = try {
            when (Generation.getClient().checkStatus()) {
                FeatureStatus.AVAILABLE -> "available"
                FeatureStatus.DOWNLOADABLE -> "downloadable"
                FeatureStatus.DOWNLOADING -> "downloading"
                else -> "unavailable"
            }
        } catch (e: Throwable) {
            "unavailable"
        }

        fun status(result: MethodChannel.Result) {
            scope.launch { result.success(statusName()) }
        }

        /** Starts the model download, on Wi-Fi only: it is large. */
        fun download(context: Context, result: MethodChannel.Result) {
            val net = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val metered = try {
                net == null || net.isActiveNetworkMetered
            } catch (e: Throwable) {
                true
            }
            if (metered) {
                result.success("metered")
                return
            }
            scope.launch {
                if (statusName() != "downloadable" || downloading) {
                    result.success("unavailable")
                    return@launch
                }
                downloading = true
                result.success("started")
                try {
                    Generation.getClient().download().collect { status ->
                        if (status is DownloadStatus.DownloadFailed) downloading = false
                    }
                } catch (e: Throwable) {
                    // Tried again the next time Moby is asked.
                } finally {
                    downloading = false
                }
            }
        }

        fun generate(prompt: String, result: MethodChannel.Result) {
            scope.launch {
                try {
                    val response = Generation.getClient().generateContent(prompt)
                    result.success(response.candidates.firstOrNull()?.text ?: "")
                } catch (e: Throwable) {
                    result.error("failed", e.message, null)
                }
            }
        }
    }
}
