package net.runasp.telecinema

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import com.yausername.youtubedl_android.YoutubeDL
import de.sciss.jump3r.mp3.BitStream
import de.sciss.jump3r.mp3.GainAnalysis
import de.sciss.jump3r.mp3.ID3Tag
import de.sciss.jump3r.mp3.Lame
import de.sciss.jump3r.mp3.LameGlobalFlags
import de.sciss.jump3r.mp3.MPEGMode
import de.sciss.jump3r.mp3.Presets
import de.sciss.jump3r.mp3.Quantize
import de.sciss.jump3r.mp3.QuantizePVT
import de.sciss.jump3r.mp3.Reservoir
import de.sciss.jump3r.mp3.Takehiro
import de.sciss.jump3r.mp3.VBRTag
import de.sciss.jump3r.mp3.VbrMode
import de.sciss.jump3r.mp3.Version
import de.sciss.jump3r.mpg.Common
import de.sciss.jump3r.mpg.Interface
import de.sciss.jump3r.mpg.MPGLib
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * MP3 on phones where the bundled ffmpeg can't run (16 KB memory pages):
 * Android's own decoder (MediaExtractor + MediaCodec) turns the downloaded
 * sound (M4A / AAC, WebM / Opus, or the sound of an MP4) into PCM, and LAME
 * — its Java port jump3r (de.sciss:jump3r, LGPL 2.1+), used unchanged —
 * makes the MP3. Everything on the phone.
 */
object Mp3 {
    /** Constant bitrate, so every player shows the right length without a seek table. */
    const val KBPS = 192
    private const val KBPS_MONO = 128

    /**
     * Writes the first sound track of [src] to [out] as MP3 with [title] in
     * its ID3 tag. [onProgress] gets 0–100. Removes [out] when it fails or
     * [isCanceled] turns true.
     */
    fun encode(src: File, out: File, title: String, isCanceled: () -> Boolean, onProgress: (Float) -> Unit) {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        try {
            extractor.setDataSource(src.absolutePath)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: throw IllegalStateException("no audio track in ${src.name}")
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val total = if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else 0L
            val codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            decoder = codec
            codec.configure(format, null, null, 0)
            codec.start()
            out.outputStream().buffered(1 shl 16).use { os ->
                if (title.isNotBlank()) os.write(id3(title))
                val info = MediaCodec.BufferInfo()
                var lame: Encoder? = null
                // What the decoder really gives (HE-AAC doubles the rate the file names).
                var pcm = codec.outputFormat
                var fed = false
                var ended = false
                var shown = -1
                while (!ended) {
                    if (isCanceled()) throw YoutubeDL.CanceledException()
                    if (!fed) {
                        val i = codec.dequeueInputBuffer(10_000)
                        if (i >= 0) {
                            val size = extractor.readSampleData(codec.getInputBuffer(i)!!, 0)
                            if (size < 0) {
                                codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                fed = true
                            } else {
                                codec.queueInputBuffer(i, 0, size, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }
                    val o = codec.dequeueOutputBuffer(info, 10_000)
                    if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        pcm = codec.outputFormat
                    } else if (o >= 0) {
                        if (info.size > 0) {
                            val enc = lame ?: Encoder(
                                pcm.getInteger(MediaFormat.KEY_SAMPLE_RATE),
                                pcm.getInteger(MediaFormat.KEY_CHANNEL_COUNT),
                                pcm.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                                    pcm.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT,
                            ).also { lame = it }
                            val buffer = codec.getOutputBuffer(o)!!
                            buffer.position(info.offset).limit(info.offset + info.size)
                            enc.feed(buffer.order(ByteOrder.LITTLE_ENDIAN), os)
                            if (total > 0) {
                                val p = (info.presentationTimeUs * 100 / total).toInt().coerceIn(0, 100)
                                if (p != shown) {
                                    shown = p
                                    onProgress(p.toFloat())
                                }
                            }
                        }
                        codec.releaseOutputBuffer(o, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) ended = true
                    }
                }
                (lame ?: throw IllegalStateException("no sound decoded from ${src.name}")).finish(os)
            }
            onProgress(100f)
        } catch (e: Throwable) {
            out.delete()
            throw e
        } finally {
            try {
                decoder?.stop()
            } catch (_: Throwable) {
            }
            try {
                decoder?.release()
            } catch (_: Throwable) {
            }
            extractor.release()
        }
    }

    /** An ID3v2.3 tag with the title only (UTF-16, so any language). */
    private fun id3(title: String): ByteArray {
        val text = title.take(200).toByteArray(Charsets.UTF_16LE)
        val body = 1 + 2 + text.size // encoding + byte-order mark + text
        val frame = 10 + body
        val out = ByteArrayOutputStream(10 + frame)
        out.write(byteArrayOf('I'.code.toByte(), 'D'.code.toByte(), '3'.code.toByte(), 3, 0, 0))
        // The tag's size: four bytes of seven bits each.
        out.write(byteArrayOf((frame shr 21 and 0x7f).toByte(), (frame shr 14 and 0x7f).toByte(), (frame shr 7 and 0x7f).toByte(), (frame and 0x7f).toByte()))
        out.write("TIT2".toByteArray(Charsets.US_ASCII))
        out.write(byteArrayOf((body shr 24).toByte(), (body shr 16).toByte(), (body shr 8).toByte(), body.toByte(), 0, 0))
        out.write(byteArrayOf(1, 0xFF.toByte(), 0xFE.toByte()))
        out.write(text)
        return out.toByteArray()
    }

    /** LAME for one file: PCM in (16-bit or float, any channel count), MP3 frames out. */
    private class Encoder(rate: Int, private val channels: Int, private val float: Boolean) {
        private val lame = Lame()
        private val flags: LameGlobalFlags
        private var left = IntArray(0)
        private var right = IntArray(0)
        private var mp3 = ByteArray(0)
        private val frame = IntArray(6)

        init {
            // LAME's parts know each other by hand (as jump3r's own LameEncoder sets them up).
            val gain = GainAnalysis()
            val stream = BitStream()
            val presets = Presets()
            val pvt = QuantizePVT()
            val quantize = Quantize()
            val vbr = VBRTag()
            val version = Version()
            val id3 = ID3Tag()
            val reservoir = Reservoir()
            val takehiro = Takehiro()
            val mpg = MPGLib()
            val decoder = Interface()
            val common = Common()
            lame.setModules(gain, stream, presets, pvt, quantize, vbr, version, id3, mpg)
            stream.setModules(gain, mpg, version, vbr)
            id3.setModules(stream, version)
            presets.setModules(lame)
            quantize.setModules(stream, reservoir, pvt, takehiro)
            pvt.setModules(takehiro, reservoir, lame.enc.psy)
            reservoir.setModules(stream)
            takehiro.setModules(pvt)
            vbr.setModules(lame, stream, version)
            mpg.setModules(decoder, common)
            decoder.setModules(vbr, common)

            flags = lame.lame_init()
            flags.num_channels = minOf(channels, 2)
            flags.in_samplerate = rate
            flags.mode = if (channels == 1) MPEGMode.MONO else MPEGMode.JOINT_STEREO
            flags.VBR = VbrMode.vbr_off
            flags.brate = if (channels == 1) KBPS_MONO else KBPS
            flags.quality = 5
            // The file starts with our own ID3 title; no LAME info frame, no automatic tags.
            flags.bWriteVbrTag = false
            flags.write_id3tag_automatic = false
            flags.findReplayGain = false
            if (lame.lame_init_params(flags) < 0) throw IllegalStateException("mp3 encoder refused $rate Hz, $channels channels")
        }

        /** Encodes what [pcm] holds (interleaved frames) and writes the finished MP3 frames. */
        fun feed(pcm: ByteBuffer, os: OutputStream) {
            val frames = pcm.remaining() / ((if (float) 4 else 2) * channels)
            if (frames <= 0) return
            if (left.size < frames) {
                left = IntArray(frames)
                right = IntArray(frames)
            }
            for (i in 0 until frames) {
                for (c in 0 until channels) {
                    val sample = if (float) {
                        (pcm.float.coerceIn(-1f, 1f) * Int.MAX_VALUE).toInt()
                    } else {
                        pcm.short.toInt() shl 16
                    }
                    if (c < frame.size) frame[c] = sample
                }
                if (channels >= 6) {
                    // 5.1 (front left, front right, centre, bass, back left, back right):
                    // the centre (voices) and the back go into both sides, kept below clipping.
                    left[i] = ((frame[0] + 0.707 * frame[2] + 0.707 * frame[4]) * 0.414).toInt()
                    right[i] = ((frame[1] + 0.707 * frame[2] + 0.707 * frame[5]) * 0.414).toInt()
                } else {
                    left[i] = frame[0]
                    right[i] = frame[1]
                }
            }
            val room = frames * 5 / 4 + 7200
            if (mp3.size < room) mp3 = ByteArray(room)
            val n = lame.lame_encode_buffer_int(flags, left, if (channels == 1) left else right, frames, mp3, 0, mp3.size)
            if (n < 0) throw IllegalStateException("mp3 encoder error $n")
            os.write(mp3, 0, n)
        }

        fun finish(os: OutputStream) {
            if (mp3.size < 7200) mp3 = ByteArray(7200)
            val n = lame.lame_encode_flush(flags, mp3, 0, mp3.size)
            if (n > 0) os.write(mp3, 0, n)
            lame.lame_close(flags)
        }
    }
}
