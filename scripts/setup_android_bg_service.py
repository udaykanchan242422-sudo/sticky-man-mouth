#!/usr/bin/env python3
"""
Injects zero-dependency native Android Background Foreground Service
(live notification progress 1-100% + PARTIAL_WAKE_LOCK for screen-off export)
and Hardware H.264 MediaCodec + MediaMuxer MP4 exporter into the generated
Flutter Android project. Compatible with Android SDK 34-37+ and AGP 9.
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

# 1. Patch AndroidManifest.xml
if os.path.exists(MANIFEST):
    with open(MANIFEST, "r", encoding="utf-8") as f:
        xml = f.read()
    if "FOREGROUND_SERVICE_DATA_SYNC" not in xml:
        xml = xml.replace("<application", PERMISSIONS + "\n    <application", 1)
    if "ExportForegroundService" not in xml:
        xml = xml.replace("</application>", SERVICE_DECL + "\n    </application>", 1)
    with open(MANIFEST, "w", encoding="utf-8") as f:
        f.write(xml)
    print("Patched AndroidManifest.xml successfully.")

# 2. Locate MainActivity.kt directory
main_kt_files = glob.glob("android/app/src/main/kotlin/**/MainActivity.kt", recursive=True)
if not main_kt_files:
    raise RuntimeError("MainActivity.kt not found after flutter create")
main_kt_path = main_kt_files[0]
pkg_dir = os.path.dirname(main_kt_path)

with open(main_kt_path, "r", encoding="utf-8") as f:
    orig_main = f.read()

pkg_line = "package com.stickcut.studio.stickcut_studio"
for line in orig_main.splitlines():
    if line.strip().startswith("package "):
        pkg_line = line.strip()
        break

# 3. Write ExportForegroundService.kt (Zero-dependency native Android Foreground Service + WakeLock + Progress Notification)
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
        const val CHANNEL_ID = "stickcut_bg_export_channel"
        const val NOTIF_ID = 4401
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
                NotificationManager.IMPORTANCE_LOW
            )
            ch.description = "Shows live video export progress in background"
            nm.createNotificationChannel(ch)
        }}
    }}

    private fun acquireWakeLock() {{
        if (wakeLock == null) {{
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "StickCut::BgExportWakeLock")
            wakeLock?.acquire(3 * 60 * 60 * 1000L) // up to 3 hours max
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
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOngoing(ongoing)
            .setOnlyAlertOnce(true)
        if (ongoing) {{
            builder.setProgress(100, progress.coerceIn(0, 100), false)
        }} else {{
            builder.setSmallIcon(android.R.drawable.stat_sys_download_done)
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
        return START_NOT_STICKY
    }}

    override fun onDestroy() {{
        releaseWakeLock()
        super.onDestroy()
    }}
}}
"""

with open(os.path.join(pkg_dir, "ExportForegroundService.kt"), "w", encoding="utf-8") as f:
    f.write(service_kt)

# 4. Write MainActivity.kt with MethodChannel bridge for Foreground Service + Hardware H.264 MediaCodec MP4 Encoder
main_activity_kt = f"""{pkg_line}

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.nio.ByteBuffer

class MainActivity : FlutterActivity() {{
    private val CHANNEL = "stickcut.studio/bg_export"

    private var encoder: MediaCodec? = null
    private var muxer: MediaMuxer? = null
    private var videoTrackIndex = -1
    private var muxerStarted = false
    private var encWidth = 1280
    private var encHeight = 720
    private var tempMp4File: File? = null
    private var outFileName: String = "stickcut_video.mp4"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {{
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {{
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
            }}
        }}

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler {{ call, result ->
            try {{
                when (call.method) {{
                    "startBgService" -> {{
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
                        val text = call.argument<String>("text") ?: "Video saved to Movies/StickCutStudio!"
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
                        encWidth = call.argument<Int>("width") ?: 1280
                        encHeight = call.argument<Int>("height") ?: 720
                        val fps = call.argument<Int>("fps") ?: 24
                        val bitrate = call.argument<Int>("bitrate") ?: 4_000_000
                        outFileName = call.argument<String>("fileName") ?: "stickcut_video.mp4"

                        // Ensure even dimensions for H.264 hardware encoder
                        encWidth = (encWidth / 2) * 2
                        encHeight = (encHeight / 2) * 2

                        tempMp4File = File(cacheDir, outFileName)
                        if (tempMp4File!!.exists()) tempMp4File!!.delete()

                        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, encWidth, encHeight)
                        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
                        format.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                        format.setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                        format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)

                        encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
                        encoder!!.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                        encoder!!.start()
                        muxer = MediaMuxer(tempMp4File!!.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
                        videoTrackIndex = -1
                        muxerStarted = false
                        result.success(true)
                    }}
                    "pushVideoFrame" -> {{
                        val rgba = call.argument<ByteArray>("rgba")
                        val ptsUs = (call.argument<Number>("ptsUs") ?: 0L).toLong()
                        if (rgba != null && encoder != null) {{
                            encodeRgbaFrame(rgba, ptsUs)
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
                result.error("BG_EXPORT_ERR", e.message ?: "Unknown native error", null)
            }}
        }}
    }}

    private fun encodeRgbaFrame(rgba: ByteArray, ptsUs: Long) {{
        val enc = encoder ?: return
        val yuv = rgbaToNv12(rgba, encWidth, encHeight)
        val inIdx = enc.dequeueInputBuffer(10_000)
        if (inIdx >= 0) {{
            val inBuf: ByteBuffer? = enc.getInputBuffer(inIdx)
            inBuf?.clear()
            inBuf?.put(yuv, 0, minOf(yuv.size, inBuf.capacity()))
            enc.queueInputBuffer(inIdx, 0, yuv.size, ptsUs, 0)
        }}
        drainEncoder(false)
    }}

    private fun drainEncoder(eos: Boolean) {{
        val enc = encoder ?: return
        val mx = muxer ?: return
        if (eos) {{
            val inIdx = enc.dequeueInputBuffer(10_000)
            if (inIdx >= 0) {{
                enc.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            }}
        }}
        val info = MediaCodec.BufferInfo()
        while (true) {{
            val outIdx = enc.dequeueOutputBuffer(info, if (eos) 10_000 else 0)
            if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {{
                if (!eos) break
            }} else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {{
                if (!muxerStarted) {{
                    videoTrackIndex = mx.addTrack(enc.outputFormat)
                    mx.start()
                    muxerStarted = true
                }}
            }} else if (outIdx >= 0) {{
                val outBuf = enc.getOutputBuffer(outIdx)
                if (outBuf != null && info.size > 0 && muxerStarted) {{
                    outBuf.position(info.offset)
                    outBuf.limit(info.offset + info.size)
                    mx.writeSampleData(videoTrackIndex, outBuf, info)
                }}
                enc.releaseOutputBuffer(outIdx, false)
                if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break
            }}
        }}
    }}

    private fun finishAndSaveMp4(): String {{
        try {{
            drainEncoder(true)
        }} catch (_: Exception) {{}}
        try {{ encoder?.stop(); encoder?.release() }} catch (_: Exception) {{}}
        try {{ if (muxerStarted) muxer?.stop(); muxer?.release() }} catch (_: Exception) {{}}
        encoder = null; muxer = null; muxerStarted = false

        val src = tempMp4File ?: return ""
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {{
            val values = ContentValues().apply {{
                put(MediaStore.Video.Media.DISPLAY_NAME, outFileName)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(MediaStore.Video.Media.RELATIVE_PATH, Environment.DIRECTORY_MOVIES + "/StickCutStudio")
            }}
            val uri = contentResolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
            if (uri != null) {{
                contentResolver.openOutputStream(uri)?.use {{ out ->
                    FileInputStream(src).use {{ it.copyTo(out) }}
                }}
                src.delete()
                return "Movies/StickCutStudio/$outFileName"
            }}
        }}
        return src.absolutePath
    }}

    private fun rgbaToNv12(rgba: ByteArray, w: Int, h: Int): ByteArray {{
        val frameSize = w * h
        val yuv = ByteArray(frameSize * 3 / 2)
        var yIdx = 0
        var uvIdx = frameSize
        for (j in 0 until h) {{
            for (i in 0 until w) {{
                val p = (j * w + i) * 4
                val r = rgba[p].toInt() and 0xFF
                val g = rgba[p + 1].toInt() and 0xFF
                val b = rgba[p + 2].toInt() and 0xFF
                val y = ((66 * r + 129 * g + 25 * b + 128) shr 8) + 16
                yuv[yIdx++] = y.coerceIn(0, 255).toByte()
                if (j % 2 == 0 && i % 2 == 0 && uvIdx + 1 < yuv.size) {{
                    val u = ((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128
                    val v = ((112 * r - 94 * g - 18 * b + 128) shr 8) + 128
                    yuv[uvIdx++] = u.coerceIn(0, 255).toByte()
                    yuv[uvIdx++] = v.coerceIn(0, 255).toByte()
                }}
            }}
        }}
        return yuv
    }}
}}
"""

with open(main_kt_path, "w", encoding="utf-8") as f:
    f.write(main_activity_kt)

print("Injected ExportForegroundService.kt and MainActivity.kt cleanly into:", pkg_dir)
