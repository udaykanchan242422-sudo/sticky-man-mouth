#!/usr/bin/env python3
"""
StickCut Studio v4 Native Android Injector:
1. Lock-screen visible Android Foreground Service (IMPORTANCE_DEFAULT silent + VISIBILITY_PUBLIC + PARTIAL_WAKE_LOCK)
2. Universal Hardware H.264 MediaCodec Surface Encoder (COLOR_FormatSurface -> works on ALL Qualcomm/MediaTek/Exynos phones!)
3. Real-Time Interleaved MediaExtractor + MediaMuxer Audio Track Muxing (2+ hour safe!) + MediaStore Movies/StickCutStudio/ saving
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

class MainActivity : FlutterActivity() {{
    private val CHANNEL = "stickcut.studio/bg_export"

    private var encoder: MediaCodec? = null
    private var inputSurface: Surface? = null
    private var muxer: MediaMuxer? = null
    private var videoTrackIndex = -1
    private var audioTrackIndex = -1
    private var muxerStarted = false
    private var encWidth = 1280
    private var encHeight = 720
    private var encFps = 24
    private var frameDurationUs = 41666L
    private var encodedFrameCount = 0L
    private var tempMp4File: File? = null
    private var tempAudioFile: File? = null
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
                        cleanupEncoder()
                        encWidth = ((call.argument<Int>("width") ?: 1280) / 2) * 2
                        encHeight = ((call.argument<Int>("height") ?: 720) / 2) * 2
                        encFps = call.argument<Int>("fps") ?: 24
                        frameDurationUs = (1_000_000L / encFps.coerceAtLeast(1))
                        encodedFrameCount = 0L
                        audioEos = false
                        val bitrate = call.argument<Int>("bitrate") ?: 4_000_000
                        outFileName = call.argument<String>("fileName") ?: "stickcut_video.mp4"
                        val audioBytes = call.argument<ByteArray>("audioBytes")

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

                        if (audioBytes != null && audioBytes.isNotEmpty()) {{
                            try {{
                                tempAudioFile = File(cacheDir, "stickcut_temp_audio.bin")
                                FileOutputStream(tempAudioFile!!).use {{ it.write(audioBytes) }}
                                val ext = MediaExtractor()
                                ext.setDataSource(tempAudioFile!!.absolutePath)
                                for (i in 0 until ext.trackCount) {{
                                    val tf = ext.getTrackFormat(i)
                                    val mime = tf.getString(MediaFormat.KEY_MIME) ?: ""
                                    if (mime.startsWith("audio/mp4a") || mime == "audio/mpeg") {{
                                        ext.selectTrack(i)
                                        audioExtractor = ext
                                        break
                                    }}
                                }}
                                if (audioExtractor == null) ext.release()
                            }} catch (_: Exception) {{
                                try {{ audioExtractor?.release() }} catch (_: Exception) {{}}
                                audioExtractor = null
                            }}
                        }}

                        result.success(true)
                    }}
                    "pushVideoFrame" -> {{
                        val rgba = call.argument<ByteArray>("rgba")
                        val surface = inputSurface
                        val bmp = reusableBitmap
                        if (rgba != null && surface != null && bmp != null) {{
                            bmp.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
                            val canvas = surface.lockCanvas(null)
                            canvas.drawBitmap(bmp, 0f, 0f, null)
                            surface.unlockCanvasAndPost(canvas)
                            drainEncoder(false)
                        }}
                        result.success(true)
                    }}
                    "finishMp4Encoder" -> {{
                        val savedPath = finishAndSaveMp4()
                        result.success(savedPath)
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
                    if (ext != null) {{
                        try {{
                            val aFmt = ext.getTrackFormat(ext.sampleTrackIndex)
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
                audioInfo.flags = ext.sampleFlags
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
        encoder = null; inputSurface = null; audioExtractor = null; muxer = null; reusableBitmap = null
        muxerStarted = false; videoTrackIndex = -1; audioTrackIndex = -1
    }}

    private fun finishAndSaveMp4(): String {{
        val maxDurUs = encodedFrameCount * frameDurationUs
        try {{ drainEncoder(true) }} catch (_: Exception) {{}}
        muxAudioUpTo(maxDurUs)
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
