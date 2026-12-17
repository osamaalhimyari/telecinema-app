package net.runasp.telecinema

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Room cameras through the phone's own video chip (H.264).
 *
 * Encoder: NV21 frames from the camera plugin go in; compressed pieces come out
 * on the `telecinema/cam_video/out` event channel as `{key, data}`. A key frame
 * carries the stream's SPS/PPS in front, so a viewer can start from any key
 * frame.
 *
 * Decoders: one per remote camera, drawing straight into a Flutter texture
 * (the picture never passes through Dart). A decoder starts on a key frame;
 * `decode` answers `true` when it needs one (just created, or broken).
 */
class CameraVideo(engine: FlutterEngine) {
    private val textures: TextureRegistry = engine.renderer
    private val main = Handler(Looper.getMainLooper())
    private val encodeThread: ExecutorService = Executors.newSingleThreadExecutor()
    private val decodeThread: ExecutorService = Executors.newSingleThreadExecutor()
    private var sink: EventChannel.EventSink? = null

    private var encoder: MediaCodec? = null
    private var encWidth = 0
    private var encHeight = 0
    private var config: ByteArray? = null

    private val decoders = HashMap<String, Decoder>()

    init {
        val messenger = engine.dartExecutor.binaryMessenger
        EventChannel(messenger, "telecinema/cam_video/out").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
        MethodChannel(messenger, "telecinema/cam_video").setMethodCallHandler { call, result ->
            when (call.method) {
                "encoderStart" -> {
                    val w = call.argument<Int>("width") ?: 0
                    val h = call.argument<Int>("height") ?: 0
                    val fps = call.argument<Int>("fps") ?: 15
                    val bitrate = call.argument<Int>("bitrate") ?: 200_000
                    encodeThread.execute {
                        val error = startEncoder(w, h, fps, bitrate)
                        main.post { if (error == null) result.success(true) else result.error("encoder", error, null) }
                    }
                }
                "encode" -> {
                    val data = call.argument<ByteArray>("data")
                    val ts = (call.argument<Number>("ts") ?: 0).toLong()
                    if (data != null) encodeThread.execute { encode(data, ts) }
                    result.success(null)
                }
                "requestKey" -> {
                    encodeThread.execute {
                        try {
                            encoder?.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) })
                        } catch (_: Exception) {
                        }
                    }
                    result.success(null)
                }
                "encoderStop" -> {
                    encodeThread.execute { stopEncoder() }
                    result.success(null)
                }
                "decoderCreate" -> {
                    val id = call.argument<String>("id") ?: ""
                    val w = call.argument<Int>("width") ?: 320
                    val h = call.argument<Int>("height") ?: 240
                    decoders.remove(id)?.let { old -> decodeThread.execute { old.release() } }
                    val producer = textures.createSurfaceProducer()
                    producer.setSize(w, h)
                    val decoder = Decoder(producer, w, h)
                    producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
                        override fun onSurfaceAvailable() {
                            decodeThread.execute { decoder.reset() }
                        }

                        override fun onSurfaceCleanup() {
                            decodeThread.execute { decoder.reset() }
                        }
                    })
                    decoders[id] = decoder
                    result.success(producer.id())
                }
                "decode" -> {
                    val decoder = decoders[call.argument<String>("id") ?: ""]
                    val data = call.argument<ByteArray>("data")
                    val key = call.argument<Boolean>("key") ?: false
                    if (decoder == null || data == null) {
                        result.success(false)
                    } else {
                        decodeThread.execute {
                            val needKey = decoder.feed(data, key)
                            main.post { result.success(needKey) }
                        }
                    }
                }
                "decoderDispose" -> {
                    decoders.remove(call.argument<String>("id") ?: "")?.let { d ->
                        decodeThread.execute {
                            d.release()
                            main.post { d.producer.release() }
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    // ---- encoder (my camera) ------------------------------------------------

    private fun startEncoder(w: Int, h: Int, fps: Int, bitrate: Int): String? {
        stopEncoder()
        return try {
            val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
                setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
                setInteger(MediaFormat.KEY_PRIORITY, 0) // real time
            }
            val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
            encoder = codec
            encWidth = w
            encHeight = h
            config = null
            null
        } catch (e: Exception) {
            stopEncoder()
            e.message ?: e.javaClass.simpleName
        }
    }

    private fun stopEncoder() {
        try {
            encoder?.stop()
        } catch (_: Exception) {
        }
        try {
            encoder?.release()
        } catch (_: Exception) {
        }
        encoder = null
        config = null
    }

    /** Puts one NV21 frame in (dropped when the chip is busy, to stay live) and sends what comes out. */
    private fun encode(nv21: ByteArray, ts: Long) {
        val codec = encoder ?: return
        val w = encWidth
        val h = encHeight
        if (nv21.size < w * h * 3 / 2) return
        try {
            val index = codec.dequeueInputBuffer(0)
            if (index >= 0) {
                val image = codec.getInputImage(index)
                if (image == null) {
                    codec.queueInputBuffer(index, 0, 0, ts, 0)
                } else {
                    val y = image.planes[0]
                    val u = image.planes[1]
                    val v = image.planes[2]
                    val yBuf = y.buffer
                    for (row in 0 until h) {
                        val base = row * y.rowStride
                        if (y.pixelStride == 1) {
                            yBuf.position(base)
                            yBuf.put(nv21, row * w, w)
                        } else {
                            for (col in 0 until w) yBuf.put(base + col * y.pixelStride, nv21[row * w + col])
                        }
                    }
                    val uBuf = u.buffer
                    val vBuf = v.buffer
                    val chroma = w * h
                    for (row in 0 until h / 2) {
                        for (col in 0 until w / 2) {
                            val src = chroma + row * w + col * 2 // NV21: V then U
                            uBuf.put(row * u.rowStride + col * u.pixelStride, nv21[src + 1])
                            vBuf.put(row * v.rowStride + col * v.pixelStride, nv21[src])
                        }
                    }
                    codec.queueInputBuffer(index, 0, w * h * 3 / 2, ts, 0)
                }
            }
            drainEncoder(codec)
        } catch (e: Exception) {
            main.post { sink?.error("encoder", e.message, null) }
        }
    }

    private fun drainEncoder(codec: MediaCodec) {
        val info = MediaCodec.BufferInfo()
        while (true) {
            val index = codec.dequeueOutputBuffer(info, 0)
            if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                // Some chips give SPS/PPS here instead of as a first buffer.
                val f = codec.outputFormat
                val sps = f.getByteBuffer("csd-0")
                val pps = f.getByteBuffer("csd-1")
                if (sps != null && pps != null) {
                    val a = ByteArray(sps.remaining()).also { sps.get(it) }
                    val b = ByteArray(pps.remaining()).also { pps.get(it) }
                    config = a + b
                }
                continue
            }
            if (index < 0) return
            val buffer = codec.getOutputBuffer(index)
            if (buffer != null && info.size > 0) {
                buffer.position(info.offset)
                val bytes = ByteArray(info.size).also { buffer.get(it) }
                if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) {
                    config = bytes
                } else {
                    val key = info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0
                    val out = if (key && config != null) config!! + bytes else bytes
                    main.post { sink?.success(mapOf("key" to key, "data" to out)) }
                }
            }
            codec.releaseOutputBuffer(index, false)
        }
    }

    // ---- decoders (other cameras) -------------------------------------------

    private class Decoder(val producer: TextureRegistry.SurfaceProducer, val width: Int, val height: Int) {
        private var codec: MediaCodec? = null
        private var pts = 0L
        private val info = MediaCodec.BufferInfo()

        /** Returns true when a key frame is needed before more can be shown. */
        fun feed(data: ByteArray, key: Boolean): Boolean {
            var c = codec
            if (c == null) {
                if (!key) return true
                c = start(data) ?: return true
            }
            return try {
                val index = c.dequeueInputBuffer(10_000)
                if (index >= 0) {
                    c.getInputBuffer(index)?.apply {
                        clear()
                        put(data)
                    }
                    pts += 66_666
                    c.queueInputBuffer(index, 0, data.size, pts, if (key) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                }
                while (true) {
                    val out = c.dequeueOutputBuffer(info, 0)
                    if (out >= 0) c.releaseOutputBuffer(out, true) else if (out != MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) break
                }
                index < 0 && !key
            } catch (e: Exception) {
                reset()
                true
            }
        }

        private fun start(keyFrame: ByteArray): MediaCodec? {
            return try {
                val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height)
                nal(keyFrame, 7)?.let { format.setByteBuffer("csd-0", java.nio.ByteBuffer.wrap(it)) }
                nal(keyFrame, 8)?.let { format.setByteBuffer("csd-1", java.nio.ByteBuffer.wrap(it)) }
                val c = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
                c.configure(format, producer.surface, null, 0)
                c.start()
                codec = c
                c
            } catch (e: Exception) {
                reset()
                null
            }
        }

        fun reset() {
            try {
                codec?.stop()
            } catch (_: Exception) {
            }
            try {
                codec?.release()
            } catch (_: Exception) {
            }
            codec = null
        }

        fun release() = reset()

        /** The NAL unit of [type] in an Annex-B stream, with its start code. */
        private fun nal(data: ByteArray, type: Int): ByteArray? {
            val starts = ArrayList<Int>()
            var i = 0
            while (i + 3 < data.size) {
                if (data[i].toInt() == 0 && data[i + 1].toInt() == 0 &&
                    (data[i + 2].toInt() == 1 || (data[i + 2].toInt() == 0 && data[i + 3].toInt() == 1))
                ) {
                    starts.add(i)
                    i += if (data[i + 2].toInt() == 1) 3 else 4
                } else {
                    i++
                }
            }
            for ((n, s) in starts.withIndex()) {
                val header = if (data[s + 2].toInt() == 1) s + 3 else s + 4
                if (header < data.size && (data[header].toInt() and 0x1f) == type) {
                    val end = if (n + 1 < starts.size) starts[n + 1] else data.size
                    return data.copyOfRange(s, end)
                }
            }
            return null
        }
    }
}
