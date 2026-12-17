package dev.yoin.yoin

import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.media.audiofx.Visualizer
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.pow

class MainActivity : AudioServiceActivity() {
    private val bgExecutor = Executors.newFixedThreadPool(3)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var audioVisualizer: Visualizer? = null

    private var focusChannel: MethodChannel? = null
    private var focusRequestObj: Any? = null
    private var noisyReceiverRegistered = false

    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                emitFocusEvent("noisy")
            }
        }
    }

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> emitFocusEvent("loss")
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> emitFocusEvent("loss_transient")
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> emitFocusEvent("duck")
            AudioManager.AUDIOFOCUS_GAIN -> emitFocusEvent("gain")
        }
    }

    private fun emitFocusEvent(event: String) {
        mainHandler.post {
            try {
                focusChannel?.invokeMethod("event", event)
            } catch (_: Throwable) {}
        }
    }

    @Suppress("DEPRECATION")
    private fun requestNativeAudioFocus(): Boolean {
        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                .setAcceptsDelayedFocusGain(true)
                .setOnAudioFocusChangeListener(focusChangeListener, mainHandler)
                .build()
            focusRequestObj = req
            am.requestAudioFocus(req) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            am.requestAudioFocus(
                focusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    @Suppress("DEPRECATION")
    private fun abandonNativeAudioFocus() {
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                (focusRequestObj as? AudioFocusRequest)?.let { am.abandonAudioFocusRequest(it) }
                focusRequestObj = null
            } else {
                am.abandonAudioFocus(focusChangeListener)
            }
        } catch (_: Throwable) {}
    }

    private fun registerNoisyReceiver() {
        if (noisyReceiverRegistered) return
        try {
            val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(noisyReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(noisyReceiver, filter)
            }
            noisyReceiverRegistered = true
        } catch (_: Throwable) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerNoisyReceiver()

        // 1. Native Audio Focus & Bluetooth Disconnect Channel
        focusChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.yoin/audio_focus")
        focusChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestFocus" -> result.success(requestNativeAudioFocus())
                "abandonFocus" -> {
                    abandonNativeAudioFocus()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // 2. Native Home Screen Widget Channel
        val widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.yoin/widget")
        YoinWidgetBridge.setListener { action ->
            mainHandler.post {
                try {
                    widgetChannel.invokeMethod("control", action)
                } catch (_: Throwable) {}
            }
        }
        widgetChannel.setMethodCallHandler { call, result ->
            if (call.method == "updateWidget") {
                val title = call.argument<String>("title") ?: "Not Playing"
                val artist = call.argument<String>("artist") ?: "Yoin"
                val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                val isFavorite = call.argument<Boolean>("isFavorite") ?: false
                val skin = call.argument<String>("skin") ?: "hifi"
                val sendArt = call.argument<Boolean>("sendArt") ?: false
                val artBytes = call.argument<ByteArray>("artBytes")

                bgExecutor.execute {
                    val prefs = getSharedPreferences(YoinWidgetProvider.PREFS, Context.MODE_PRIVATE)
                    val editor = prefs.edit()
                        .putString("title", title)
                        .putString("artist", artist)
                        .putBoolean("isPlaying", isPlaying)
                        .putBoolean("isFavorite", isFavorite)
                        .putString("skin", skin)

                    if (sendArt) {
                        val artFile = File(cacheDir, "yoin_widget_art.jpg")
                        if (artBytes != null && artBytes.isNotEmpty()) {
                            try {
                                FileOutputStream(artFile).use { it.write(artBytes) }
                                editor.putString("artPath", artFile.absolutePath)
                            } catch (_: Throwable) {}
                        } else {
                            if (artFile.exists()) artFile.delete()
                            editor.remove("artPath")
                        }
                    }
                    editor.apply()
                    mainHandler.post {
                        YoinWidgetProvider.updateAll(this@MainActivity)
                        result.success(null)
                    }
                }
            } else {
                result.notImplemented()
            }
        }

        // 3. Native Real-Time FFT Stream (64 logarithmic bands)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.yoin/fft")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    startFftVisualizer(events)
                }

                override fun onCancel(arguments: Any?) {
                    stopFftVisualizer()
                }
            })

        // 4. Native Media Thumbnail Extractor
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.yoin/media_thumb")
            .setMethodCallHandler { call, result ->
                if (call.method == "extract") {
                    val path = call.argument<String>("path")
                    val isVideo = call.argument<Boolean>("isVideo") ?: false
                    val maxSize = call.argument<Int>("maxSize") ?: 256
                    if (path == null) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    bgExecutor.execute {
                        val bytes = extractMediaThumbnail(path, isVideo, maxSize)
                        mainHandler.post { result.success(bytes) }
                    }
                } else {
                    result.notImplemented()
                }
            }

        // 5. System UI & Gallery Export Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.yoin/system_ui")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getBrightness" -> {
                        val b = window.attributes.screenBrightness
                        result.success(if (b >= 0f) b.toDouble() else 0.5)
                    }
                    "setBrightness" -> {
                        val v = (call.argument<Double>("value") ?: 0.5).toFloat().coerceIn(0.01f, 1.0f)
                        val lp = window.attributes
                        lp.screenBrightness = v
                        window.attributes = lp
                        result.success(null)
                    }
                    "getVolume" -> {
                        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val cur = am.getStreamVolume(AudioManager.STREAM_MUSIC)
                        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                        result.success(cur.toDouble() / max.toDouble())
                    }
                    "setVolume" -> {
                        val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                        val v = ((call.argument<Double>("value") ?: 0.5).coerceIn(0.0, 1.0) * max).toInt()
                        am.setStreamVolume(AudioManager.STREAM_MUSIC, v, 0)
                        result.success(null)
                    }
                    "saveImageToGallery" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val filename = call.argument<String>("filename") ?: "Yoin_Export.png"
                        if (bytes == null) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        bgExecutor.execute {
                            val saved = savePngToGallery(bytes, filename)
                            mainHandler.post { result.success(saved) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun startFftVisualizer(events: EventChannel.EventSink?) {
        stopFftVisualizer()
        if (events == null) return
        try {
            val vis = Visualizer(0)
            val range = Visualizer.getCaptureSizeRange()
            val captureSize = range[1].coerceAtMost(1024)
            vis.captureSize = captureSize
            val maxRate = Visualizer.getMaxCaptureRate()
            val rate = (maxRate / 2).coerceIn(10000, 20000)

            vis.setDataCaptureListener(object : Visualizer.OnDataCaptureListener {
                override fun onWaveFormDataCapture(v: Visualizer?, waveform: ByteArray?, samplingRate: Int) {}

                override fun onFftDataCapture(v: Visualizer?, fft: ByteArray?, samplingRate: Int) {
                    if (fft == null || fft.size < 4) return
                    val numBins = fft.size / 2
                    val out = DoubleArray(64)

                    for (i in 0 until 64) {
                        val f0 = (i.toDouble() / 64.0).pow(1.65)
                        val f1 = ((i + 1).toDouble() / 64.0).pow(1.65)
                        val b0 = (1 + (f0 * (numBins - 2)).toInt()).coerceIn(1, numBins - 1)
                        val b1 = (1 + (f1 * (numBins - 2)).toInt()).coerceIn(b0, numBins - 1)

                        var peak = 0.0
                        for (b in b0..b1) {
                            val r = fft[2 * b].toDouble()
                            val im = fft[2 * b + 1].toDouble()
                            val mag = hypot(r, im)
                            if (mag > peak) peak = mag
                        }
                        val norm = (ln(1.0 + peak) / ln(1.0 + 128.0)).coerceIn(0.0, 1.0)
                        out[i] = norm
                    }
                    mainHandler.post {
                        try {
                            events.success(out)
                        } catch (_: Throwable) {}
                    }
                }
            }, rate, false, true)

            vis.enabled = true
            audioVisualizer = vis
        } catch (_: Throwable) {}
    }

    private fun stopFftVisualizer() {
        try {
            audioVisualizer?.enabled = false
            audioVisualizer?.release()
        } catch (_: Throwable) {}
        audioVisualizer = null
    }

    override fun onDestroy() {
        stopFftVisualizer()
        abandonNativeAudioFocus()
        if (noisyReceiverRegistered) {
            try {
                unregisterReceiver(noisyReceiver)
            } catch (_: Throwable) {}
            noisyReceiverRegistered = false
        }
        YoinWidgetBridge.setListener(null)
        super.onDestroy()
    }

    private fun savePngToGallery(bytes: ByteArray, filename: String): String? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, filename)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Yoin")
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: return null
                contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                "Pictures/Yoin/$filename"
            } else {
                val dir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES),
                    "Yoin"
                )
                if (!dir.exists()) dir.mkdirs()
                val file = File(dir, filename)
                FileOutputStream(file).use { it.write(bytes) }
                MediaScannerConnection.scanFile(this, arrayOf(file.absolutePath), arrayOf("image/png"), null)
                file.absolutePath
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun extractMediaThumbnail(path: String, isVideo: Boolean, maxSize: Int): ByteArray? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(path)
            val rawBitmap: Bitmap? = if (isVideo) {
                retriever.getFrameAtTime(1_000_000L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    ?: retriever.getFrameAtTime(0L)
            } else {
                val art = retriever.embeddedPicture
                if (art != null) BitmapFactory.decodeByteArray(art, 0, art.size) else null
            }
            if (rawBitmap == null) return null

            val w = rawBitmap.width
            val h = rawBitmap.height
            val finalBitmap = if (w > maxSize || h > maxSize) {
                val scale = maxSize.toFloat() / maxOf(w, h).toFloat()
                val nw = maxOf(1, (w * scale).toInt())
                val nh = maxOf(1, (h * scale).toInt())
                val scaled = Bitmap.createScaledBitmap(rawBitmap, nw, nh, true)
                if (scaled !== rawBitmap) rawBitmap.recycle()
                scaled
            } else {
                rawBitmap
            }
            val out = ByteArrayOutputStream()
            finalBitmap.compress(Bitmap.CompressFormat.JPEG, 82, out)
            finalBitmap.recycle()
            out.toByteArray()
        } catch (_: Throwable) {
            null
        } finally {
            try {
                retriever.release()
            } catch (_: Throwable) {}
        }
    }
}