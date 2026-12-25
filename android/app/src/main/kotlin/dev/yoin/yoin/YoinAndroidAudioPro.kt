package dev.yoin.yoin

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import kotlin.math.abs
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.sqrt

object YoinAndroidAudioPro {

    fun inspectOutputs(context: Context): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return out
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val devices = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        for (dev in devices) {
            val type = dev.type
            val isUsb = type == AudioDeviceInfo.TYPE_USB_DEVICE ||
                type == AudioDeviceInfo.TYPE_USB_HEADSET ||
                type == AudioDeviceInfo.TYPE_USB_ACCESSORY
            val isBt = type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    (type == AudioDeviceInfo.TYPE_BLE_HEADSET || type == AudioDeviceInfo.TYPE_BLE_SPEAKER))

            val typeLabel = when (type) {
                AudioDeviceInfo.TYPE_USB_DEVICE, AudioDeviceInfo.TYPE_USB_HEADSET -> "USB-C DAC"
                AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_WIRED_HEADSET -> "3.5mm Wired"
                AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "Bluetooth A2DP"
                AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "Phone Speaker"
                AudioDeviceInfo.TYPE_HDMI -> "HDMI Audio"
                else -> if (isBt) "Bluetooth LE" else "Audio Device"
            }

            val encLabels = ArrayList<String>()
            for (enc in dev.encodings) {
                when (enc) {
                    AudioFormat.ENCODING_PCM_16BIT -> encLabels.add("16-bit")
                    AudioFormat.ENCODING_PCM_FLOAT -> encLabels.add("32f")
                    21 -> encLabels.add("24-bit")
                    22 -> encLabels.add("32-bit")
                }
            }

            val supportsBitPerfect = isUsb && checkBitPerfectSupportViaReflection(am, dev)

            out.add(
                mapOf(
                    "id" to dev.id,
                    "name" to (dev.productName?.toString() ?: typeLabel),
                    "typeLabel" to typeLabel,
                    "isUsbDac" to isUsb,
                    "isBluetooth" to isBt,
                    "sampleRates" to dev.sampleRates.toList(),
                    "encodings" to encLabels.distinct(),
                    "supportsBitPerfect" to supportsBitPerfect
                )
            )
        }
        return out
    }

    private fun checkBitPerfectSupportViaReflection(am: AudioManager, dev: AudioDeviceInfo): Boolean {
        if (Build.VERSION.SDK_INT < 34) return false
        return try {
            val method = AudioManager::class.java.getMethod(
                "getSupportedMixerAttributes",
                AudioDeviceInfo::class.java
            )
            val list = method.invoke(am, dev) as? List<*> ?: return false
            for (attr in list) {
                if (attr == null) continue
                val behavior = attr.javaClass.getMethod("getMixerBehavior").invoke(attr) as? Int
                if (behavior == 1) return true
            }
            false
        } catch (_: Throwable) {
            false
        }
    }

    fun setBitPerfectUsbDac(context: Context, enable: Boolean, targetRate: Int): Map<String, Any> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return mapOf(
                "supported" to false,
                "active" to false,
                "deviceName" to "",
                "sampleRate" to 0,
                "message" to "Requires Android 6+ for USB DAC inspection (Android 14+ for Bit-Perfect lock)."
            )
        }
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val usbDev = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS).firstOrNull {
            it.type == AudioDeviceInfo.TYPE_USB_DEVICE || it.type == AudioDeviceInfo.TYPE_USB_HEADSET
        } ?: return mapOf(
            "supported" to (Build.VERSION.SDK_INT >= 34),
            "active" to false,
            "deviceName" to "",
            "sampleRate" to 0,
            "message" to "No USB-C DAC detected. Plug in a USB DAC to engage hardware Bit-Perfect mode."
        )

        val devName = usbDev.productName?.toString() ?: "USB-C DAC"
        if (Build.VERSION.SDK_INT < 34) {
            val maxSr = usbDev.sampleRates.maxOrNull() ?: 48000
            return mapOf(
                "supported" to false,
                "active" to false,
                "deviceName" to devName,
                "sampleRate" to maxSr,
                "message" to "$devName detected (${maxSr / 1000} kHz). Native OS Bit-Perfect lock requires Android 14+ (DSP bypass still active)."
            )
        }

        val mediaAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()

        return try {
            if (!enable) {
                val clearMethod = AudioManager::class.java.getMethod(
                    "clearPreferredMixerAttributes",
                    AudioAttributes::class.java,
                    AudioDeviceInfo::class.java
                )
                clearMethod.invoke(am, mediaAttrs, usbDev)
                return mapOf(
                    "supported" to true,
                    "active" to false,
                    "deviceName" to devName,
                    "sampleRate" to 0,
                    "message" to "Cleared Bit-Perfect mixer lock on $devName."
                )
            }

            val getSupp = AudioManager::class.java.getMethod(
                "getSupportedMixerAttributes",
                AudioDeviceInfo::class.java
            )
            val attrs = (getSupp.invoke(am, usbDev) as? List<*>) ?: emptyList<Any>()
            var bestAttr: Any? = null
            var bestRate = 0

            for (a in attrs) {
                if (a == null) continue
                val behavior = a.javaClass.getMethod("getMixerBehavior").invoke(a) as? Int ?: 0
                if (behavior != 1) continue
                val fmt = a.javaClass.getMethod("getFormat").invoke(a) as? AudioFormat ?: continue
                val sr = fmt.sampleRate
                if (targetRate > 0 && sr == targetRate) {
                    bestAttr = a
                    bestRate = sr
                    break
                }
                if (sr > bestRate) {
                    bestAttr = a
                    bestRate = sr
                }
            }

            if (bestAttr == null) {
                return mapOf(
                    "supported" to false,
                    "active" to false,
                    "deviceName" to devName,
                    "sampleRate" to (usbDev.sampleRates.maxOrNull() ?: 48000),
                    "message" to "$devName does not expose Android 14 Bit-Perfect mixer attributes; DSP bypass active."
                )
            }

            val mixerAttrClass = Class.forName("android.media.AudioMixerAttributes")
            val setPref = AudioManager::class.java.getMethod(
                "setPreferredMixerAttributes",
                AudioAttributes::class.java,
                AudioDeviceInfo::class.java,
                mixerAttrClass
            )
            val ok = (setPref.invoke(am, mediaAttrs, usbDev, bestAttr) as? Boolean) ?: false
            mapOf(
                "supported" to true,
                "active" to ok,
                "deviceName" to devName,
                "sampleRate" to bestRate,
                "message" to if (ok) {
                    "Android 14+ Bit-Perfect USB lock ENGAGED on $devName (${bestRate / 1000} kHz)!"
                } else {
                    "Android rejected Bit-Perfect lock on $devName."
                }
            )
        } catch (t: Throwable) {
            mapOf(
                "supported" to false,
                "active" to false,
                "deviceName" to devName,
                "sampleRate" to 0,
                "message" to "Bit-Perfect lock unavailable: ${t.message}"
            )
        }
    }

    fun analyzeAudioFile(path: String): Map<String, Any> {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(path)
            var audioTrackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    format = f
                    break
                }
            }
            if (audioTrackIndex < 0 || format == null) {
                return mapOf("ok" to false, "error" to "No audio track found")
            }

            extractor.selectTrack(audioTrackIndex)
            val mime = format.getString(MediaFormat.KEY_MIME)!!
            val sampleRate = if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else 44100
            val channels = if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                format.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
            } else 2

            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(format, null, null, 0)
            codec.start()

            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            val maxSamples = sampleRate * channels * 120
            val blockTarget = (sampleRate * channels * 4) / 10

            var totalSamples = 0L
            var globalPeak = 0.0
            var globalSq = 0.0
            var blockSq = 0.0
            var blockN = 0
            var zcr = 0L
            var prevSign = 0
            val blockRms = ArrayList<Double>()

            while (!outputDone && totalSamples < maxSamples) {
                if (!inputDone) {
                    val inIdx = codec.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val inBuf = codec.getInputBuffer(inIdx)
                        if (inBuf != null) {
                            val size = extractor.readSampleData(inBuf, 0)
                            if (size < 0) {
                                codec.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                inputDone = true
                            } else {
                                codec.queueInputBuffer(inIdx, 0, size, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }
                }

                val outIdx = codec.dequeueOutputBuffer(info, 10_000)
                if (outIdx >= 0) {
                    val outBuf = codec.getOutputBuffer(outIdx)
                    if (outBuf != null && info.size > 0) {
                        outBuf.position(info.offset)
                        outBuf.limit(info.offset + info.size)
                        val shortBuf = outBuf.asShortBuffer()
                        val count = shortBuf.remaining()
                        for (i in 0 until count) {
                            val s = shortBuf.get(i).toDouble() / 32768.0
                            val a = abs(s)
                            if (a > globalPeak) globalPeak = a
                            globalSq += s * s
                            blockSq += s * s
                            blockN++
                            totalSamples++

                            if (i % channels == 0) {
                                val sign = if (s >= 0.0) 1 else -1
                                if (prevSign != 0 && sign != prevSign) zcr++
                                prevSign = sign
                            }

                            if (blockN >= blockTarget) {
                                val rms = sqrt(blockSq / blockN)
                                if (rms > 0.002) blockRms.add(rms)
                                blockSq = 0.0
                                blockN = 0
                            }
                        }
                    }
                    codec.releaseOutputBuffer(outIdx, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        outputDone = true
                    }
                }
            }

            if (totalSamples < 1000L) {
                return mapOf("ok" to false, "error" to "Decoded too few PCM samples")
            }

            val meanRms = sqrt(globalSq / totalSamples.toDouble()).coerceIn(1e-6, 1.0)
            val lufs = (20.0 * (ln(meanRms) / ln(10.0)) - 0.691).coerceIn(-40.0, 0.0)

            var drScore = 8
            if (blockRms.isNotEmpty() && globalPeak > 0.01) {
                val sorted = blockRms.sortedDescending()
                val topCount = max(1, (sorted.size * 0.2).toInt())
                var topSq = 0.0
                for (i in 0 until topCount) topSq += sorted[i] * sorted[i]
                val topRms = sqrt(topSq / topCount).coerceIn(1e-6, 1.0)
                val dr = 20.0 * (ln(globalPeak / topRms) / ln(10.0))
                drScore = dr.toInt().coerceIn(1, 22)
            }

            val monoSamples = max(1L, totalSamples / channels)
            val energy = ((lufs + 32.0) / 26.0).coerceIn(0.0, 1.0)
            val brightness = ((zcr.toDouble() / monoSamples.toDouble()) * 4.2).coerceIn(0.0, 1.0)

            var fluxSum = 0.0
            for (i in 1 until blockRms.size) {
                fluxSum += abs(blockRms[i] - blockRms[i - 1])
            }
            val avgFlux = if (blockRms.size > 1) fluxSum / blockRms.size else 0.05
            val bpm = (76.0 + avgFlux * 240.0).coerceIn(68.0, 168.0)

            return mapOf(
                "ok" to true,
                "lufs" to lufs,
                "peak" to globalPeak.coerceIn(0.001, 1.0),
                "drScore" to drScore,
                "bpm" to bpm,
                "energy" to energy,
                "brightness" to brightness
            )
        } catch (t: Throwable) {
            return mapOf("ok" to false, "error" to (t.message ?: "Codec error"))
        } finally {
            try { codec?.stop() } catch (_: Throwable) {}
            try { codec?.release() } catch (_: Throwable) {}
            try { extractor.release() } catch (_: Throwable) {}
        }
    }
}
