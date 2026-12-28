package dev.yoin.yoin

import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.SystemClock
import android.media.MediaMetadataRetriever
import android.media.MediaScannerConnection
import android.media.audiofx.Visualizer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.view.KeyEvent
import android.view.WindowManager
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
import kotlin.math.sqrt

class MainActivity : AudioServiceActivity() {
    private val bgExecutor = Executors.newFixedThreadPool(3)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var audioVisualizer: Visualizer? = null

    private var focusChannel: MethodChannel? = null
    private var dapChannel: MethodChannel? = null
    private var audioDeviceCb: Any? = null
    private var audioCbRegisteredAtMs: Long = 0L
    private var focusRequestObj: Any? = null
    private var noisyReceiverRegistered = false

    private var sensorManager: SensorManager? = null
    private var shakeListener: SensorEventListener? = null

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

    private fun startShakeDetector(sensitivity: String, events: EventChannel.EventSink?) {
        stopShakeDetector()
        if (events == null) return
        val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
        val accel = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return
        sensorManager = sm

        val threshold = when (sensitivity) {
            "low" -> 3.25f
            "high" -> 2.15f
            else -> 2.65f
        }
        val strongSpike = threshold + 0.75f

        var lastPeakMs = 0L
        var lastEmitMs = 0L

        val listener = object : SensorEventListener {
            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

            override fun onSensorChanged(event: SensorEvent?) {
                val vals = event?.values ?: return
                if (vals.size < 3) return
                val gx = vals[0] / SensorManager.GRAVITY_EARTH
                val gy = vals[1] / SensorManager.GRAVITY_EARTH
                val gz = vals[2] / SensorManager.GRAVITY_EARTH
                val gForce = sqrt(gx * gx + gy * gy + gz * gz)

                if (gForce < threshold) return

                val now = System.currentTimeMillis()
                if (now - lastEmitMs < 1200L) return

                val deltaPeak = now - lastPeakMs
                val isDoublePulse = deltaPeak in 70L..420L
                val isHardFlick = gForce >= strongSpike
                lastPeakMs = now

                if (isDoublePulse || isHardFlick) {
                    lastEmitMs = now
                    mainHandler.post {
                        try {
                            events.success(true)
                        } catch (_: Throwable) {}
                    }
                }
            }
        }

        shakeListener = listener
        sm.registerListener(listener, accel, SensorManager.SENSOR_DELAY_GAME)
    }

    private fun stopShakeDetector() {
        try {
            shakeListener?.let { sensorManager?.unregisterListener(it) }
        } catch (_: Throwable) {}
        shakeListener = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerNoisyReceiver()

        // 2e. Android Native Folder Picker (ACTION_OPEN_DOCUMENT_TREE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.yoin/folder_picker")
            .setMethodCallHandler { call, result ->
                if (call.method == "pickFolder") {
                    YoinFolderPicker.launch(this@MainActivity, result)
                } else {
                    result.notImplemented()
                }
            }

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

        // 2. Native Home Screen Widget Channel (3-Skin + Favorite)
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
                val isShuffle = call.argument<Boolean>("isShuffle") ?: false
                val repeatMode = call.argument<String>("repeatMode") ?: "loop"
                val telemetry = call.argument<String>("telemetry") ?: ""
                val progressPermille = call.argument<Int>("progressPermille") ?: 0
                val queueHeader = call.argument<String>("queueHeader") ?: "UP NEXT · QUEUE"
                val queueJson = call.argument<String>("queueJson") ?: "[]"
                val queueChanged = call.argument<Boolean>("queueChanged") ?: false
                val skin = call.argument<String>("skin") ?: "obsidianGold"
                val sendArt = call.argument<Boolean>("sendArt") ?: false
                val artBytes = call.argument<ByteArray>("artBytes")

                bgExecutor.execute {
                    try {
                        val prefs = getSharedPreferences(YoinWidgetProvider.PREFS, Context.MODE_PRIVATE)
                        val editor = prefs.edit()
                            .putString("title", title)
                            .putString("artist", artist)
                            .putBoolean("isPlaying", isPlaying)
                            .putBoolean("isFavorite", isFavorite)
                            .putBoolean("isShuffle", isShuffle)
                            .putString("repeatMode", repeatMode)
                            .putString("telemetry", telemetry)
                            .putInt("progressPermille", progressPermille)
                            .putString("queueHeader", queueHeader)
                            .putString("skin", skin)

                        if (queueChanged) {
                            editor.putString("queueJson", queueJson)
                        }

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
                            YoinWidgetProvider.updateAll(this@MainActivity, notifyQueue = queueChanged)
                            result.success(null)
                        }
                    } catch (t: Throwable) {
                        mainHandler.post { result.error("WIDGET_ERR", t.message, null) }
                    }
                }
            } else {
                result.notImplemented()
            }
        }

        // 2b. Dedicated DAP Mode Hardware Connect Listener (Wired IEM / USB-C DAC / Bluetooth)
        dapChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.yoin/dap")
        registerDapOutputCallback()

        // 2c. Android USB-C DAC Inspector & API 34+ Bit-Perfect Mixer Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.yoin/usb_dac")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "inspectOutputs" -> result.success(YoinAndroidAudioPro.inspectOutputs(this@MainActivity))
                    "setBitPerfectUsbDac" -> {
                        val enable = call.argument<Boolean>("enable") ?: false
                        val sampleRate = call.argument<Int>("sampleRate") ?: 0
                        result.success(YoinAndroidAudioPro.setBitPerfectUsbDac(this@MainActivity, enable, sampleRate))
                    }
                    else -> result.notImplemented()
                }
            }

        // 2d. Native Android MediaCodec Offline ReplayGain / DR / BPM Audio Analyzer
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.yoin/audio_analyzer")
            .setMethodCallHandler { call, result ->
                if (call.method == "analyzeFile") {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.success(mapOf("ok" to false, "error" to "Empty path"))
                        return@setMethodCallHandler
                    }
                    bgExecutor.execute {
                        val res = YoinAndroidAudioPro.analyzeAudioFile(path)
                        mainHandler.post { result.success(res) }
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
        unregisterDapOutputCallback()
                }
            })

        // 4. Native Accelerometer Shake-to-Skip Stream
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.yoin/shake")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    val sens = (arguments as? String) ?: "medium"
                    startShakeDetector(sens, events)
                }

                override fun onCancel(arguments: Any?) {
                    stopShakeDetector()
                }
            })

        // 5. Native Media Thumbnail Extractor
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

        // 6. System UI, Keep-Screen-On & Gallery Export Channel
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
                    "setKeepScreenOn" -> {
                        val on = call.argument<Boolean>("on") ?: false
                        if (on) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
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
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Throwable) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun startFftVisualizer(events: EventChannel.EventSink?) {
        stopFftVisualizer()
        unregisterDapOutputCallback()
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

    private fun registerDapOutputCallback() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || audioDeviceCb != null) return
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            audioCbRegisteredAtMs = SystemClock.elapsedRealtime()
            val cb = object : AudioDeviceCallback() {
                override fun onAudioDevicesAdded(addedDevices: Array<out AudioDeviceInfo>?) {
                    if (SystemClock.elapsedRealtime() - audioCbRegisteredAtMs < 2000L) return
                    val list = addedDevices ?: return
                    for (dev in list) {
                        if (!dev.isSink) continue
                        val t = dev.type
                        val isExternalOutput = t == AudioDeviceInfo.TYPE_WIRED_HEADSET ||
                            t == AudioDeviceInfo.TYPE_WIRED_HEADPHONES ||
                            t == AudioDeviceInfo.TYPE_USB_DEVICE ||
                            t == AudioDeviceInfo.TYPE_USB_HEADSET ||
                            t == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                            (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                                (t == AudioDeviceInfo.TYPE_BLE_HEADSET || t == AudioDeviceInfo.TYPE_BLE_SPEAKER))
                        if (isExternalOutput) {
                            mainHandler.post {
                                try {
                                    dapChannel?.invokeMethod("outputConnected", dev.productName?.toString() ?: "Audio Output")
                                } catch (_: Throwable) {}
                            }
                            break
                        }
                    }
                }
            }
            am.registerAudioDeviceCallback(cb, mainHandler)
            audioDeviceCb = cb
        } catch (_: Throwable) {}
    }

    private fun unregisterDapOutputCallback() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val cb = audioDeviceCb as? AudioDeviceCallback ?: return
            val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            am.unregisterAudioDeviceCallback(cb)
        } catch (_: Throwable) {}
        audioDeviceCb = null
    }

    private var lastVolUpMs: Long = 0L
    private var lastVolDownMs: Long = 0L

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (event != null && event.repeatCount == 0) {
            val now = SystemClock.elapsedRealtime()
            if (keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
                if (now - lastVolUpMs in 60L..340L) {
                    lastVolUpMs = 0L
                    mainHandler.post {
                        try { dapChannel?.invokeMethod("volumeSkip", "next") } catch (_: Throwable) {}
                    }
                    return true
                }
                lastVolUpMs = now
            } else if (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
                if (now - lastVolDownMs in 60L..340L) {
                    lastVolDownMs = 0L
                    mainHandler.post {
                        try { dapChannel?.invokeMethod("volumeSkip", "prev") } catch (_: Throwable) {}
                    }
                    return true
                }
                lastVolDownMs = now
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (YoinFolderPicker.onActivityResult(requestCode, resultCode, data)) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        stopFftVisualizer()
        unregisterDapOutputCallback()
        stopShakeDetector()
        abandonNativeAudioFocus()
        if (noisyReceiverRegistered) {
            try {
                unregisterReceiver(noisyReceiver)
            } catch (_: Throwable) {}
            noisyReceiverRegistered = false
        }
        YoinWidgetBridge.setListener(null)
        try { bgExecutor.shutdownNow() } catch (_: Throwable) {}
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