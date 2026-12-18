#!/usr/bin/env python3
"""
StickCut Studio v4 Native Android Injector:
1. Lock-screen visible Android Foreground Service (IMPORTANCE_DEFAULT silent + VISIBILITY_PUBLIC + PARTIAL_WAKE_LOCK)
2. Universal Hardware H.264 MediaCodec Surface Encoder (COLOR_FormatSurface -> works on ALL Qualcomm/MediaTek/Exynos phones!)
3. Built-in MediaExtractor + MediaMuxer Audio Track Muxing + MediaStore Movies/StickCutStudio/ saving (instant Gallery visibility)
"""
import os
import glob

MANIFEST = "android/app/src/main/AndroidManifest.xml"

PERMISSIONS = """    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.WAKE_LOCK"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE_DATA_SYNC"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>"""

SERVICE_DECL = """        <service
            android:name=".ExportForegroundService"
            android:exported="false"
            android:foregroundServiceType="dataSync"/>"""

if os.path.exists(MANIFEST):
    with open(MANIFEST, "r", encoding="utf-8") as f:
        xml = f.read()
    if "FOREGROUND_SERVICE_DATA_SYNC" not in xml:
        xml = xml.replace("<application", PERMISSIONS + "\n    <application", 1)
    if "ExportForegroundService" not in xml:
        xml = xml.replace("</application>", SERVICE_DECL + "\n    </application>", 1)
    with open(MANIFEST, "w", encoding="utf-8") as f:
        f.write(xml)
    print("Patched AndroidManifest.xml cleanly.")

main_kt_files = glob.glob("android/app/src/main/kotlin/**/MainActivity.kt", recursive=True)
if not main_kt_files:
    raise RuntimeError("MainActivity.kt not found")
main_kt_path = main_kt_files[0]
pkg_dir = os.path.dirname(main_kt_path)

with open(main_kt_path, "r", encoding="utf-8") as f:
    orig_main = f.read()

pkg_line = "package com.stickcut.studio.stickcut_studio"
for line in orig_main.splitlines():
    if line.strip().startswith("package "):
        pkg_line = line.strip()
        break

service_kt = f"""{pkg_line}

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

class ExportForegroundService : Service() {{
    companion object {{
        const val CHANNEL_ID = "stickcut_bg_export_v4"
        const val NOTIF_ID = 4404
        const val ACTION_START = "ACTION_START"
        const val ACTION_UPDATE = "ACTION_UPDATE"
        const val ACTION_FINISH = "ACTION_FINISH"
        const val ACTION_STOP = "ACTION_STOP"
    }}

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {{
        super.onCreate()
        createChannel()
    }}

    private fun createChannel() {{
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val ch = NotificationChannel(
                CHANNEL_ID,
                "StickCut Video Export",
                NotificationManager.IMPORTANCE_DEFAULT
            )
            ch.description = "Live video export progress on notification bar and lock screen"
            ch.setSound(null, null)
            ch.enableVibration(false)
            ch.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            nm.createNotificationChannel(ch)
        }}
    }}

    private fun acquireWakeLock() {{
        if (wakeLock == null) {{
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "StickCut::BgExportWakeLockV4")
            wakeLock?.acquire(4 * 60 * 60 * 1000L)
        }}
    }}

    private fun releaseWakeLock() {{
        try {{
            if (wakeLock?.isHeld == true) wakeLock?.release()
        }} catch (_: Exception) {{}}
        wakeLock = null
    }}

    private fun buildNotification(title: String, text: String, progress: Int, ongoing: Boolean): Notification {{
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
            Notification.Builder(this, CHANNEL_ID)
        }} else {{
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }}
        builder.setContentTitle(title)
            .setContentText(text)
            .setSmallIcon(if (ongoing) android.R.drawable.stat_sys_download else android.R.drawable.stat_sys_download_done)
            .setOngoing(ongoing)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)

        if (ongoing) {{
            builder.setProgress(100, progress.coerceIn(0, 100), false)
        }} else {{
            builder.setProgress(0, 0, false)
            builder.setAutoCancel(true)
        }}
        return builder.build()
    }}

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {{
        val action = intent?.action ?: ACTION_START
        val title = intent?.getStringExtra("title") ?: "StickCut Studio Export"
        val text = intent?.getStringExtra("text") ?: "Exporting MP4..."
        val progress = intent?.getIntExtra("progress", 1) ?: 1
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        when (action) {{
            ACTION_START -> {{
                acquireWakeLock()
                val notif = buildNotification(title, "$progress% • $text", progress, true)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {{
                    startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
                }} else {{
                    startForeground(NOTIF_ID, notif)
                }}
            }}
            ACTION_UPDATE -> {{
                val notif = buildNotification(title, "$progress% • $text", progress, true)
                nm.notify(NOTIF_ID, notif)
            }}
            ACTION_FINISH -> {{
                releaseWakeLock()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {{
                    stopForeground(STOP_FOREGROUND_DETACH)
                }} else {{
                    @Suppress("DEPRECATION")
                    stopForeground(false)
                }}
                val doneNotif = buildNotification("StickCut Export Complete (100%)", text, 100, false)
                nm.notify(NOTIF_ID, doneNotif)
                stopSelf()
            }}
            ACTION_STOP -> {{
                releaseWakeLock()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {{
                    stopForeground(STOP_FOREGROUND_REMOVE)
                }} else {{
                    @Suppress("DEPRECATION")
                    stopForeground(true)
                }}
                stopSelf()
            }}
        }}
        return START_STICKY
    }}

    override fun onDestroy() {{
        releaseWakeLock()
        super.onDestroy()
    }}
}}
"""

with open(os.path.join(pkg_dir, "ExportForegroundService.kt"), "w", encoding="utf-8") as f:
    f.write(service_kt)

main_activity_kt = f"""{pkg_line}

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.view.Surface
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import kotlin.math.abs

class MainActivity : FlutterActivity() {{
    private val CHANNEL = "stickcut.studio/bg_export"
    private val exportExecutor = Executors.newSingleThreadExecutor()

    private var encoder: MediaCodec? = null
    private var inputSurface: Surface? = null
    private var muxer: MediaMuxer? = null
    private var videoTrackIndex = -1
    private var audioTrackIndex = -1
    private var audioSourceTrackIndex = -1
    private var muxerStarted = false
    private var encWidth = 1280
    private var encHeight = 720
    private var encFps = 24
    private var frameDurationUs = 41666L
    private var encodedFrameCount = 0L
    private var tempMp4File: File? = null
    private var tempAudioFile: File? = null
    private var tempSongFile: File? = null
    private var tempMixedAudioFile: File? = null
    private var audioExtractor: MediaExtractor? = null
    private var outFileName: String = "stickcut_video.mp4"
    private var reusableBitmap: Bitmap? = null
    private var audioEos = false
    private val audioBuf: ByteBuffer = ByteBuffer.allocate(256 * 1024)
    private val audioInfo = MediaCodec.BufferInfo()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        requestNotifPermissionIfNeeded()

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler {{ call, result ->
            try {{
                when (call.method) {{
                    "startBgService" -> {{
                        requestNotifPermissionIfNeeded()
                        val title = call.argument<String>("title") ?: "StickCut Studio Export"
                        val text = call.argument<String>("text") ?: "Running in background..."
                        val intent = Intent(this, ExportForegroundService::class.java).apply {{
                            action = ExportForegroundService.ACTION_START
                            putExtra("title", title)
                            putExtra("text", text)
                            putExtra("progress", 1)
                        }}
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {{
                            startForegroundService(intent)
                        }} else {{
                            startService(intent)
                        }}
                        result.success(true)
                    }}
                    "updateBgProgress" -> {{
                        val progress = call.argument<Int>("progress") ?: 1
                        val text = call.argument<String>("text") ?: "Exporting MP4..."
                        val intent = Intent(this, ExportForegroundService::class.java).apply {{
                            action = ExportForegroundService.ACTION_UPDATE
                            putExtra("title", "StickCut Studio — $progress%")
                            putExtra("text", text)
                            putExtra("progress", progress)
                        }}
                        startService(intent)
                        result.success(true)
                    }}
                    "finishBgService" -> {{
                        val text = call.argument<String>("text") ?: "Saved to Movies/StickCutStudio!"
                        val intent = Intent(this, ExportForegroundService::class.java).apply {{
                            action = ExportForegroundService.ACTION_FINISH
                            putExtra("text", text)
                        }}
                        startService(intent)
                        result.success(true)
                    }}
                    "stopBgService" -> {{
                        val intent = Intent(this, ExportForegroundService::class.java).apply {{
                            action = ExportForegroundService.ACTION_STOP
                        }}
                        startService(intent)
                        result.success(true)
                    }}
                    "initMp4Encoder" -> {{
                        val reqWidth = ((call.argument<Int>("width") ?: 1280) / 2) * 2
                        val reqHeight = ((call.argument<Int>("height") ?: 720) / 2) * 2
                        val reqFps = call.argument<Int>("fps") ?: 24
                        val bitrate = call.argument<Int>("bitrate") ?: 4_000_000
                        val reqFileName = call.argument<String>("fileName") ?: "stickcut_video.mp4"
                        val audioBytes = call.argument<ByteArray>("audioBytes")
                        val songBytes = call.argument<ByteArray>("songBytes")
                        val voiceVol = (call.argument<Double>("voiceVol") ?: 1.0).toFloat()
                        val songVol = (call.argument<Double>("songVol") ?: 0.24).toFloat()
                        val songLoop = call.argument<Boolean>("songLoop") ?: true
                        val autoDuck = call.argument<Boolean>("autoDuck") ?: true
                        val durationSec = call.argument<Double>("durationSec") ?: 15.0

                        exportExecutor.execute {{
                            try {{
                                cleanupEncoder()
                                encWidth = reqWidth
                                encHeight = reqHeight
                                encFps = reqFps
                                frameDurationUs = (1_000_000L / encFps.coerceAtLeast(1))
                                encodedFrameCount = 0L
                                audioEos = false
                                outFileName = reqFileName

                                tempMp4File = File(cacheDir, outFileName)
                                if (tempMp4File!!.exists()) tempMp4File!!.delete()

                                val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, encWidth, encHeight)
                                format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                                format.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                                format.setInteger(MediaFormat.KEY_FRAME_RATE, encFps)
                                format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)

                                encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
                                encoder!!.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                                inputSurface = encoder!!.createInputSurface()
                                encoder!!.start()

                                muxer = MediaMuxer(tempMp4File!!.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
                                videoTrackIndex = -1
                                audioTrackIndex = -1
                                muxerStarted = false
                                reusableBitmap = Bitmap.createBitmap(encWidth, encHeight, Bitmap.Config.ARGB_8888)

                                val hasVoice = audioBytes != null && audioBytes.isNotEmpty() && voiceVol > 0.001f
                                val hasSong = songBytes != null && songBytes.isNotEmpty() && songVol > 0.001f
                                audioSourceTrackIndex = -1

                                if (hasVoice || hasSong) {{
                                    var directAacReady = false
                                    if (hasVoice && !hasSong && abs(voiceVol - 1.0f) <= 0.02f) {{
                                        try {{
                                            tempAudioFile = File(cacheDir, "stickcut_temp_audio.m4a")
                                            FileOutputStream(tempAudioFile!!).use {{ it.write(audioBytes!!) }}
                                            val ext = MediaExtractor()
                                            ext.setDataSource(tempAudioFile!!.absolutePath)
                                            for (i in 0 until ext.trackCount) {{
                                                val tf = ext.getTrackFormat(i)
                                                val mime = tf.getString(MediaFormat.KEY_MIME) ?: ""
                                                if (mime.startsWith("audio/mp4a")) {{
                                                    ext.selectTrack(i)
                                                    audioExtractor = ext
                                                    audioSourceTrackIndex = i
                                                    directAacReady = true
                                                    break
                                                }}
                                            }}
                                            if (!directAacReady) ext.release()
                                        }} catch (_: Exception) {{
                                            try {{ audioExtractor?.release() }} catch (_: Exception) {{}}
                                            audioExtractor = null
                                            audioSourceTrackIndex = -1
                                        }}
                                    }}

                                    if (!directAacReady) {{
                                        val mixedFile = mixTracksToM4a(
                                            if (hasVoice) audioBytes else null,
                                            if (hasSong) songBytes else null,
                                            voiceVol,
                                            songVol,
                                            songLoop,
                                            autoDuck,
                                            durationSec
                                        )
                                        if (mixedFile == null || !mixedFile.exists() || mixedFile.length() < 128) {{
                                            throw RuntimeException("Audio mix/AAC conversion failed — check MP3 file.")
                                        }}
                                        tempMixedAudioFile = mixedFile
                                        val ext = MediaExtractor()
                                        ext.setDataSource(mixedFile.absolutePath)
                                        for (i in 0 until ext.trackCount) {{
                                            val tf = ext.getTrackFormat(i)
                                            val mime = tf.getString(MediaFormat.KEY_MIME) ?: ""
                                            if (mime.startsWith("audio/mp4a")) {{
                                                ext.selectTrack(i)
                                                audioExtractor = ext
                                                audioSourceTrackIndex = i
                                                break
                                            }}
                                        }}
                                        if (audioExtractor == null) {{
                                            ext.release()
                                            throw RuntimeException("AAC track not found after audio mixing.")
                                        }}
                                    }}
                                }}

                                val statusStr = if (audioExtractor != null) "AAC_READY" else "NO_AUDIO"
                                runOnUiThread {{ result.success(statusStr) }}
                            }} catch (e: Exception) {{
                                cleanupEncoder()
                                runOnUiThread {{ result.error("BG_EXPORT_ERR", e.message ?: "Init export error", null) }}
                            }}
                        }}
                    }}
                    "pushVideoFrame" -> {{
                        val rgba = call.argument<ByteArray>("rgba")
                        exportExecutor.execute {{
                            try {{
                                val surface = inputSurface
                                val bmp = reusableBitmap
                                if (rgba != null && surface != null && bmp != null) {{
                                    bmp.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
                                    val canvas = surface.lockCanvas(null)
                                    canvas.drawBitmap(bmp, 0f, 0f, null)
                                    surface.unlockCanvasAndPost(canvas)
                                    drainEncoder(false)
                                }}
                                runOnUiThread {{ result.success(true) }}
                            }} catch (e: Exception) {{
                                runOnUiThread {{ result.error("BG_EXPORT_ERR", e.message ?: "Frame encode error", null) }}
                            }}
                        }}
                    }}
                    "finishMp4Encoder" -> {{
                        exportExecutor.execute {{
                            try {{
                                val savedPath = finishAndSaveMp4()
                                runOnUiThread {{ result.success(savedPath) }}
                            }} catch (e: Exception) {{
                                runOnUiThread {{ result.error("BG_EXPORT_ERR", e.message ?: "Finish export error", null) }}
                            }}
                        }}
                    }}
                    else -> result.notImplemented()
                }}
            }} catch (e: Exception) {{
                result.error("BG_EXPORT_ERR", e.message ?: "Native export error", null)
            }}
        }}
    }}

    private fun requestNotifPermissionIfNeeded() {{
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {{
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {{
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
            }}
        }}
    }}

    private fun drainEncoder(eos: Boolean) {{
        val enc = encoder ?: return
        val mx = muxer ?: return
        if (eos) {{
            try {{ enc.signalEndOfInputStream() }} catch (_: Exception) {{}}
        }}
        val info = MediaCodec.BufferInfo()
        while (true) {{
            val outIdx = enc.dequeueOutputBuffer(info, if (eos) 15_000 else 0)
            if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {{
                if (!eos) break
            }} else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {{
                if (!muxerStarted) {{
                    videoTrackIndex = mx.addTrack(enc.outputFormat)
                    val ext = audioExtractor
                    if (ext != null && audioSourceTrackIndex >= 0) {{
                        try {{
                            val aFmt = ext.getTrackFormat(audioSourceTrackIndex)
                            audioTrackIndex = mx.addTrack(aFmt)
                        }} catch (_: Exception) {{
                            audioTrackIndex = -1
                        }}
                    }}
                    mx.start()
                    muxerStarted = true
                }}
            }} else if (outIdx >= 0) {{
                val outBuf = enc.getOutputBuffer(outIdx)
                if (outBuf != null && info.size > 0 && muxerStarted) {{
                    if ((info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {{
                        info.presentationTimeUs = encodedFrameCount * frameDurationUs
                        encodedFrameCount++
                        outBuf.position(info.offset)
                        outBuf.limit(info.offset + info.size)
                        mx.writeSampleData(videoTrackIndex, outBuf, info)
                        muxAudioUpTo(info.presentationTimeUs)
                    }}
                }}
                enc.releaseOutputBuffer(outIdx, false)
                if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break
            }}
        }}
    }}

    private fun muxAudioUpTo(targetPtsUs: Long) {{
        val ext = audioExtractor ?: return
        val mx = muxer ?: return
        if (!muxerStarted || audioTrackIndex < 0 || audioEos) return
        try {{
            while (true) {{
                val pts = ext.sampleTime
                if (pts < 0 || pts > targetPtsUs) break
                audioBuf.clear()
                val sampleSize = ext.readSampleData(audioBuf, 0)
                if (sampleSize < 0) {{
                    audioEos = true
                    break
                }}
                audioInfo.offset = 0
                audioInfo.size = sampleSize
                audioInfo.presentationTimeUs = pts
                audioInfo.flags = if ((ext.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
                mx.writeSampleData(audioTrackIndex, audioBuf, audioInfo)
                if (!ext.advance()) {{
                    audioEos = true
                    break
                }}
            }}
        }} catch (_: Exception) {{
            audioEos = true
        }}
    }}

    private fun cleanupEncoder() {{
        try {{ encoder?.stop(); encoder?.release() }} catch (_: Exception) {{}}
        try {{ inputSurface?.release() }} catch (_: Exception) {{}}
        try {{ audioExtractor?.release() }} catch (_: Exception) {{}}
        try {{ if (muxerStarted) muxer?.stop(); muxer?.release() }} catch (_: Exception) {{}}
        try {{ reusableBitmap?.recycle() }} catch (_: Exception) {{}}
        try {{ tempAudioFile?.delete() }} catch (_: Exception) {{}}
        try {{ tempSongFile?.delete() }} catch (_: Exception) {{}}
        try {{ tempMixedAudioFile?.delete() }} catch (_: Exception) {{}}
        encoder = null; inputSurface = null; audioExtractor = null; muxer = null; reusableBitmap = null
        muxerStarted = false; videoTrackIndex = -1; audioTrackIndex = -1
    }}

    private class PcmDecoderStream(file: File, private val loop: Boolean) {{
        private val extractor = MediaExtractor()
        private var decoder: MediaCodec? = null
        private var srcSampleRate = 44100
        private var srcChannels = 1
        private var inputDone = false
        private var outputDone = false
        private var decodedAny = false
        private var pcmCache = ShortArray(0)
        private var pcmCacheLen = 0
        private var pcmCachePos = 0

        init {{
            extractor.setDataSource(file.absolutePath)
            for (i in 0 until extractor.trackCount) {{
                val tf = extractor.getTrackFormat(i)
                val mime = tf.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {{
                    extractor.selectTrack(i)
                    srcSampleRate = if (tf.containsKey(MediaFormat.KEY_SAMPLE_RATE)) tf.getInteger(MediaFormat.KEY_SAMPLE_RATE) else 44100
                    srcChannels = if (tf.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) tf.getInteger(MediaFormat.KEY_CHANNEL_COUNT) else 1
                    decoder = MediaCodec.createDecoderByType(mime)
                    decoder!!.configure(tf, null, null, 0)
                    decoder!!.start()
                    break
                }}
            }}
        }}

        fun isValid(): Boolean = decoder != null

        private fun decodeNextBlock(): Boolean {{
            val dec = decoder ?: return false
            if (outputDone) {{
                if (loop && decodedAny) {{
                    extractor.seekTo(0, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
                    dec.flush()
                    inputDone = false
                    outputDone = false
                }} else {{
                    return false
                }}
            }}
            val info = MediaCodec.BufferInfo()
            var emptyPolls = 0
            while (true) {{
                if (!inputDone) {{
                    val inIdx = dec.dequeueInputBuffer(5000)
                    if (inIdx >= 0) {{
                        val inBuf = dec.getInputBuffer(inIdx)
                        if (inBuf != null) {{
                            val sz = extractor.readSampleData(inBuf, 0)
                            if (sz < 0) {{
                                dec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                inputDone = true
                            }} else {{
                                dec.queueInputBuffer(inIdx, 0, sz, extractor.sampleTime.coerceAtLeast(0), 0)
                                extractor.advance()
                            }}
                        }}
                    }}
                }}
                val outIdx = dec.dequeueOutputBuffer(info, 5000)
                if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {{
                    val fmt = dec.outputFormat
                    if (fmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) srcSampleRate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    if (fmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) srcChannels = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                }} else if (outIdx >= 0) {{
                    val outBuf = dec.getOutputBuffer(outIdx)
                    val isEos = (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                    if (outBuf != null && info.size > 0) {{
                        outBuf.position(info.offset)
                        outBuf.limit(info.offset + info.size)
                        outBuf.order(ByteOrder.LITTLE_ENDIAN)
                        val count = info.size / 2
                        if (pcmCache.size < count) pcmCache = ShortArray(count)
                        outBuf.asShortBuffer().get(pcmCache, 0, count)
                        pcmCacheLen = count
                        pcmCachePos = 0
                        decodedAny = true
                        dec.releaseOutputBuffer(outIdx, false)
                        if (isEos) outputDone = true
                        return true
                    }}
                    dec.releaseOutputBuffer(outIdx, false)
                    if (isEos) {{
                        outputDone = true
                        return false
                    }}
                }} else if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {{
                    emptyPolls++
                    if (emptyPolls > 300) return false
                }}
            }}
        }}

        fun readStereo44100(out: ShortArray, targetFrames: Int): Int {{
            if (decoder == null) return 0
            val ch = srcChannels.coerceAtLeast(1)
            val ratio = srcSampleRate.toDouble() / 44100.0
            var written = 0
            var srcFrac = 0.0
            while (written < targetFrames) {{
                val availFrames = (pcmCacheLen - pcmCachePos) / ch
                if (availFrames <= 0) {{
                    if (!decodeNextBlock()) break
                    srcFrac = 0.0
                    continue
                }}
                while (written < targetFrames) {{
                    val idxFrame = srcFrac.toInt()
                    if (idxFrame >= availFrames) {{
                        pcmCachePos = pcmCacheLen
                        break
                    }}
                    val base = pcmCachePos + idxFrame * ch
                    val l = pcmCache[base]
                    val r = if (ch >= 2) pcmCache[base + 1] else l
                    out[written * 2] = l
                    out[written * 2 + 1] = r
                    written++
                    srcFrac += ratio
                }}
                if (written >= targetFrames) {{
                    val consumedFrames = srcFrac.toInt().coerceAtMost(availFrames)
                    pcmCachePos += consumedFrames * ch
                }}
            }}
            return written
        }}

        fun release() {{
            try {{ decoder?.stop(); decoder?.release() }} catch (_: Exception) {{}}
            try {{ extractor.release() }} catch (_: Exception) {{}}
            decoder = null
        }}
    }}

    private fun mixTracksToM4a(
        voiceBytes: ByteArray?,
        songBytes: ByteArray?,
        voiceVol: Float,
        songVol: Float,
        songLoop: Boolean,
        autoDuck: Boolean,
        durationSec: Double
    ): File? {{
        var vStream: PcmDecoderStream? = null
        var sStream: PcmDecoderStream? = null
        var aacEnc: MediaCodec? = null
        var aacMuxer: MediaMuxer? = null
        try {{
            if (voiceBytes != null && voiceBytes.isNotEmpty()) {{
                tempAudioFile = File(cacheDir, "stickcut_v_in.bin")
                FileOutputStream(tempAudioFile!!).use {{ it.write(voiceBytes) }}
                vStream = PcmDecoderStream(tempAudioFile!!, false)
                if (!vStream.isValid()) {{ vStream.release(); vStream = null }}
            }}
            if (songBytes != null && songBytes.isNotEmpty()) {{
                tempSongFile = File(cacheDir, "stickcut_s_in.bin")
                FileOutputStream(tempSongFile!!).use {{ it.write(songBytes) }}
                sStream = PcmDecoderStream(tempSongFile!!, songLoop)
                if (!sStream.isValid()) {{ sStream.release(); sStream = null }}
            }}
            if (vStream == null && sStream == null) return null

            val outM4a = File(cacheDir, "stickcut_mixed_audio.m4a")
            if (outM4a.exists()) outM4a.delete()

            val sampleRate = 44100
            val channels = 2
            val aacFmt = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sampleRate, channels)
            aacFmt.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            aacFmt.setInteger(MediaFormat.KEY_BIT_RATE, 128_000)
            aacFmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16 * 1024)

            aacEnc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            aacEnc.configure(aacFmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            aacEnc.start()

            aacMuxer = MediaMuxer(outM4a.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            var aacTrack = -1
            var aacMuxerStarted = false

            val chunkFrames = 1024
            val vPcm = ShortArray(chunkFrames * 2)
            val sPcm = ShortArray(chunkFrames * 2)
            val mixBytes = ByteArray(chunkFrames * 4)
            val mixBuf = ByteBuffer.wrap(mixBytes).order(ByteOrder.LITTLE_ENDIAN)
            val maxFrames = (durationSec * sampleRate).toLong().coerceAtLeast(sampleRate.toLong())
            var totalFrames = 0L
            var duckGain = 1.0f
            val info = MediaCodec.BufferInfo()

            fun drainAac(eos: Boolean) {{
                while (true) {{
                    val outIdx = aacEnc.dequeueOutputBuffer(info, if (eos) 10_000 else 0)
                    if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {{
                        if (!eos) break
                    }} else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {{
                        if (!aacMuxerStarted) {{
                            aacTrack = aacMuxer.addTrack(aacEnc.outputFormat)
                            aacMuxer.start()
                            aacMuxerStarted = true
                        }}
                    }} else if (outIdx >= 0) {{
                        val outBuf = aacEnc.getOutputBuffer(outIdx)
                        if (outBuf != null && info.size > 0 && aacMuxerStarted && (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {{
                            outBuf.position(info.offset)
                            outBuf.limit(info.offset + info.size)
                            aacMuxer.writeSampleData(aacTrack, outBuf, info)
                        }}
                        aacEnc.releaseOutputBuffer(outIdx, false)
                        if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break
                    }}
                }}
            }}

            while (totalFrames < maxFrames) {{
                val vRead = vStream?.readStereo44100(vPcm, chunkFrames) ?: 0
                val sRead = sStream?.readStereo44100(sPcm, chunkFrames) ?: 0
                val frames = maxOf(vRead, sRead)
                if (frames <= 0) break

                var vSumAbs = 0L
                for (i in 0 until vRead * 2) vSumAbs += abs(vPcm[i].toInt())
                val vAvg = if (vRead > 0) (vSumAbs.toFloat() / (vRead * 2 * 32768f)) else 0f
                val targetDuck = if (autoDuck && vAvg > 0.015f) 0.30f else 1.0f
                duckGain += (targetDuck - duckGain) * 0.25f

                val mixShort = mixBuf.asShortBuffer()
                mixShort.clear()
                for (i in 0 until frames * 2) {{
                    val vs = if (i < vRead * 2) vPcm[i] * voiceVol else 0f
                    val ss = if (i < sRead * 2) sPcm[i] * songVol * duckGain else 0f
                    val sum = (vs + ss).toInt().coerceIn(-32768, 32767).toShort()
                    mixShort.put(sum)
                }}

                var queued = false
                for (attempt in 0 until 20) {{
                    val inIdx = aacEnc.dequeueInputBuffer(5_000)
                    if (inIdx >= 0) {{
                        val inBuf = aacEnc.getInputBuffer(inIdx)
                        if (inBuf != null) {{
                            inBuf.clear()
                            inBuf.put(mixBytes, 0, frames * 4)
                            val ptsUs = totalFrames * 1_000_000L / sampleRate
                            aacEnc.queueInputBuffer(inIdx, 0, frames * 4, ptsUs, 0)
                            queued = true
                        }}
                        break
                    }}
                    drainAac(false)
                }}
                if (queued) totalFrames += frames
                drainAac(false)
            }}

            for (attempt in 0 until 20) {{
                val eosIdx = aacEnc.dequeueInputBuffer(5_000)
                if (eosIdx >= 0) {{
                    aacEnc.queueInputBuffer(eosIdx, 0, 0, totalFrames * 1_000_000L / sampleRate, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                    break
                }}
                drainAac(false)
            }}
            drainAac(true)
            if (aacMuxerStarted) aacMuxer.stop()
            return outM4a
        }} catch (_: Exception) {{
            return null
        }} finally {{
            try {{ vStream?.release() }} catch (_: Exception) {{}}
            try {{ sStream?.release() }} catch (_: Exception) {{}}
            try {{ aacEnc?.stop(); aacEnc?.release() }} catch (_: Exception) {{}}
            try {{ aacMuxer?.release() }} catch (_: Exception) {{}}
        }}
    }}

    private fun finishAndSaveMp4(): String {{
        val maxDurUs = encodedFrameCount * frameDurationUs
        try {{ drainEncoder(true) }} catch (_: Exception) {{}}
        muxAudioUpTo(maxDurUs + 500_000L)
        cleanupEncoder()

        val src = tempMp4File ?: return ""
        if (!src.exists() || src.length() < 1024) {{
            throw RuntimeException("MP4 file was empty — hardware encoder did not emit frames.")
        }}
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {{
            val values = ContentValues().apply {{
                put(MediaStore.Video.Media.DISPLAY_NAME, outFileName)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(MediaStore.Video.Media.RELATIVE_PATH, Environment.DIRECTORY_MOVIES + "/StickCutStudio")
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }}
            val uri = contentResolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
            if (uri != null) {{
                contentResolver.openOutputStream(uri)?.use {{ out ->
                    FileInputStream(src).use {{ it.copyTo(out) }}
                }}
                values.clear()
                values.put(MediaStore.Video.Media.IS_PENDING, 0)
                contentResolver.update(uri, values, null, null)
                src.delete()
                return "Movies/StickCutStudio/$outFileName"
            }}
        }}
        return src.absolutePath
    }}
}}
"""

with open(main_kt_path, "w", encoding="utf-8") as f:
    f.write(main_activity_kt)

print("Injected StickCut v4 Hardware Surface MP4 Encoder + Lock-Screen Foreground Service cleanly into:", pkg_dir)
