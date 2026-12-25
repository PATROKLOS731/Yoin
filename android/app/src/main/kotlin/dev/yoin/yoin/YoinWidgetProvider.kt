package dev.yoin.yoin

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.graphics.RectF
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import java.io.File

object YoinWidgetBridge {
    @Volatile
    private var listener: ((String) -> Unit)? = null

    fun setListener(cb: ((String) -> Unit)?) {
        listener = cb
    }

    fun dispatch(action: String): Boolean {
        val cb = listener ?: return false
        cb.invoke(action)
        return true
    }
}

class YoinWidgetProvider : AppWidgetProvider() {
    companion object {
        const val PREFS = "yoin_widget_prefs"
        const val ACTION_PREV = "dev.yoin.widget.PREV"
        const val ACTION_PLAY_PAUSE = "dev.yoin.widget.PLAY_PAUSE"
        const val ACTION_NEXT = "dev.yoin.widget.NEXT"
        const val ACTION_FAV = "dev.yoin.widget.FAV"
        const val ACTION_SHUFFLE = "dev.yoin.widget.SHUFFLE"
        const val ACTION_REPEAT = "dev.yoin.widget.REPEAT"
        const val ACTION_JUMP_QUEUE = "dev.yoin.widget.JUMP_QUEUE"
        const val EXTRA_QUEUE_INDEX = "extra_queue_index"

        fun accentForSkin(skin: String): Int = when (skin) {
            "monolith" -> Color.WHITE
            "editorial" -> Color.parseColor("#FF22D3EE")
            "cyber" -> Color.parseColor("#FF00F5D4")
            "warm" -> Color.parseColor("#FFE6A23C")
            "obsidianGold" -> Color.parseColor("#FFD4AF37")
            "phosphor" -> Color.parseColor("#FF22FF66")
            "bloodMoon" -> Color.parseColor("#FFE11D48")
            "synthwave" -> Color.parseColor("#FFFF3CAC")
            else -> Color.parseColor("#FFFF5500")
        }

        fun updateAll(context: Context, notifyQueue: Boolean = false) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, YoinWidgetProvider::class.java))
            if (ids.isEmpty()) return
            for (id in ids) {
                updateSingle(context, mgr, id)
            }
            if (notifyQueue) {
                try {
                    mgr.notifyAppWidgetViewDataChanged(ids, R.id.widget_queue_list)
                } catch (_: Throwable) {}
            }
        }

        private fun updateSingle(context: Context, mgr: AppWidgetManager, widgetId: Int) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val title = prefs.getString("title", "Not Playing") ?: "Not Playing"
            val artist = prefs.getString("artist", "Tap to open Yoin") ?: "Tap to open Yoin"
            val isPlaying = prefs.getBoolean("isPlaying", false)
            val isFavorite = prefs.getBoolean("isFavorite", false)
            val isShuffle = prefs.getBoolean("isShuffle", false)
            val repeatMode = prefs.getString("repeatMode", "loop") ?: "loop"
            val telemetry = prefs.getString("telemetry", "") ?: ""
            val progressPermille = prefs.getInt("progressPermille", 0).coerceIn(0, 1000)
            val queueHeader = prefs.getString("queueHeader", "UP NEXT · QUEUE") ?: "UP NEXT · QUEUE"
            val skin = prefs.getString("skin", "obsidianGold") ?: "obsidianGold"
            val artPath = prefs.getString("artPath", null)

            val views = RemoteViews(context.packageName, R.layout.yoin_widget_layout)

            val bgRes: Int
            val playBgRes: Int
            val badgeText: String
            val badgeColor = accentForSkin(skin)
            val titleColor: Int
            val artistColor: Int
            val artRadius: Float
            val favFilledRes: Int
            val displayTitle: String
            val displayArtist: String
            val isVinylDisc = (skin == "warm")

            when (skin) {
                "monolith" -> {
                    bgRes = R.drawable.yoin_widget_bg_mono
                    playBgRes = R.drawable.yoin_widget_play_mono
                    badgeText = "YOIN // MONO"
                    titleColor = Color.WHITE
                    artistColor = Color.parseColor("#A6FFFFFF")
                    artRadius = 0f
                    favFilledRes = R.drawable.ic_widget_heart_filled_mono
                    displayTitle = title.uppercase()
                    displayArtist = artist.uppercase()
                }
                "editorial" -> {
                    bgRes = R.drawable.yoin_widget_bg_lux
                    playBgRes = R.drawable.yoin_widget_play_lux
                    badgeText = "YOIN · STUDIO"
                    titleColor = Color.WHITE
                    artistColor = Color.parseColor("#A6FFFFFF")
                    artRadius = 24f
                    favFilledRes = R.drawable.ic_widget_heart_filled
                    displayTitle = title
                    displayArtist = artist
                }
                "cyber" -> {
                    bgRes = R.drawable.yoin_widget_bg_cyber
                    playBgRes = R.drawable.yoin_widget_play_cyber
                    badgeText = "// YOIN_CYBER"
                    titleColor = Color.parseColor("#FF00F5D4")
                    artistColor = Color.parseColor("#CCFF2A85")
                    artRadius = 6f
                    favFilledRes = R.drawable.ic_widget_heart_filled_cyber
                    displayTitle = title.uppercase()
                    displayArtist = "// ${artist.uppercase()}"
                }
                "warm" -> {
                    bgRes = R.drawable.yoin_widget_bg_warm
                    playBgRes = R.drawable.yoin_widget_play_warm
                    badgeText = "YOIN · VINYL"
                    titleColor = Color.parseColor("#FFF4E8D4")
                    artistColor = Color.parseColor("#CCE6A23C")
                    artRadius = 80f
                    favFilledRes = R.drawable.ic_widget_heart_filled_warm
                    displayTitle = title
                    displayArtist = artist
                }
                "obsidianGold" -> {
                    bgRes = R.drawable.yoin_widget_bg_gold
                    playBgRes = R.drawable.yoin_widget_play_gold
                    badgeText = "ATELIER · 24K"
                    titleColor = Color.parseColor("#FFFDF6E3")
                    artistColor = Color.parseColor("#CCD4AF37")
                    artRadius = 16f
                    favFilledRes = R.drawable.ic_widget_heart_filled_warm
                    displayTitle = title
                    displayArtist = artist
                }
                "phosphor" -> {
                    bgRes = R.drawable.yoin_widget_bg_phosphor
                    playBgRes = R.drawable.yoin_widget_play_phosphor
                    badgeText = "[ PHOSPHOR ]"
                    titleColor = Color.parseColor("#FF22FF66")
                    artistColor = Color.parseColor("#AA22FF66")
                    artRadius = 4f
                    favFilledRes = R.drawable.ic_widget_heart_filled_mono
                    displayTitle = title.uppercase()
                    displayArtist = artist.uppercase()
                }
                "bloodMoon" -> {
                    bgRes = R.drawable.yoin_widget_bg_blood
                    playBgRes = R.drawable.yoin_widget_play_blood
                    badgeText = "NOIR · DECK"
                    titleColor = Color.WHITE
                    artistColor = Color.parseColor("#CCE11D48")
                    artRadius = 14f
                    favFilledRes = R.drawable.ic_widget_heart_filled
                    displayTitle = title
                    displayArtist = artist
                }
                "synthwave" -> {
                    bgRes = R.drawable.yoin_widget_bg_synth
                    playBgRes = R.drawable.yoin_widget_play_synth
                    badgeText = "OUTRUN · DAP"
                    titleColor = Color.WHITE
                    artistColor = Color.parseColor("#CCFF3CAC")
                    artRadius = 16f
                    favFilledRes = R.drawable.ic_widget_heart_filled_cyber
                    displayTitle = title
                    displayArtist = artist
                }
                else -> {
                    bgRes = R.drawable.yoin_widget_bg_hifi
                    playBgRes = R.drawable.yoin_widget_play_hifi
                    badgeText = "YOIN · HI-FI"
                    titleColor = Color.WHITE
                    artistColor = Color.parseColor("#A6FFFFFF")
                    artRadius = 10f
                    favFilledRes = R.drawable.ic_widget_heart_filled_hifi
                    displayTitle = title
                    displayArtist = artist
                }
            }

            views.setInt(R.id.widget_root, "setBackgroundResource", bgRes)
            views.setInt(R.id.widget_play_pause, "setBackgroundResource", playBgRes)
            views.setTextViewText(R.id.widget_badge, badgeText)
            views.setTextColor(R.id.widget_badge, badgeColor)
            views.setTextViewText(R.id.widget_telemetry, telemetry)
            views.setTextViewText(R.id.widget_title, displayTitle)
            views.setTextColor(R.id.widget_title, titleColor)
            views.setTextViewText(R.id.widget_artist, displayArtist)
            views.setTextColor(R.id.widget_artist, artistColor)
            views.setProgressBar(R.id.widget_progress_bar, 1000, progressPermille, false)
            views.setTextViewText(R.id.widget_queue_header, queueHeader)

            views.setImageViewResource(
                R.id.widget_play_pause,
                if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
            )
            views.setImageViewResource(
                R.id.widget_fav,
                if (isFavorite) favFilledRes else R.drawable.ic_widget_heart_outline
            )

            // Shuffle & Repeat icons + active highlight color
            val mutedTint = Color.parseColor("#77FFFFFF")
            views.setImageViewResource(R.id.widget_shuffle, R.drawable.ic_widget_shuffle)
            views.setInt(R.id.widget_shuffle, "setColorFilter", if (isShuffle) badgeColor else mutedTint)

            val isRepeatOne = repeatMode == "single"
            val isRepeatOn = repeatMode != "none"
            views.setImageViewResource(
                R.id.widget_repeat,
                if (isRepeatOne) R.drawable.ic_widget_repeat_one else R.drawable.ic_widget_repeat
            )
            views.setInt(R.id.widget_repeat, "setColorFilter", if (isRepeatOn) badgeColor else mutedTint)

            // Album Art
            var setBitmap = false
            if (!artPath.isNullOrEmpty()) {
                val f = File(artPath)
                if (f.exists()) {
                    try {
                        val raw = decodeSampledBitmap(f.absolutePath, 180)
                        if (raw != null) {
                            val shaped = makeRoundedBitmap(raw, 180, artRadius, isVinylDisc)
                            raw.recycle()
                            views.setImageViewBitmap(R.id.widget_art, shaped)
                            setBitmap = true
                        }
                    } catch (_: Throwable) {}
                }
            }
            if (!setBitmap) {
                views.setImageViewResource(R.id.widget_art, R.drawable.ic_yoin_widget_placeholder)
            }

            // Responsive height: show full scrollable queue on 4x3 / 4x4+ DAP Deck, hide when shrunk to 4x1/4x2
            val opts = mgr.getAppWidgetOptions(widgetId)
            val minH = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
            val showQueue = (minH == 0 || minH >= 155)
            views.setViewVisibility(
                R.id.widget_queue_section,
                if (showQueue) View.VISIBLE else View.GONE
            )

            // Bind RemoteViewsService for scrollable interactive Queue ListView
            val svcIntent = Intent(context, YoinWidgetQueueService::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
            }
            @Suppress("DEPRECATION")
            views.setRemoteAdapter(R.id.widget_queue_list, svcIntent)
            views.setEmptyView(R.id.widget_queue_list, R.id.widget_queue_empty)

            // Explicit mutable PendingIntent template required for ListView item taps on Android 12-16
            val jumpTemplate = Intent(context, YoinWidgetProvider::class.java).apply {
                action = ACTION_JUMP_QUEUE
            }
            val mutFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val jumpPi = PendingIntent.getBroadcast(context, 110, jumpTemplate, mutFlags)
            views.setPendingIntentTemplate(R.id.widget_queue_list, jumpPi)

            // Header opens Yoin app; transport buttons fire broadcast actions
            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val launchPi = PendingIntent.getActivity(
                context,
                100,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_header_row, launchPi)
            views.setOnClickPendingIntent(R.id.widget_prev, buildActionPi(context, ACTION_PREV, 101))
            views.setOnClickPendingIntent(R.id.widget_play_pause, buildActionPi(context, ACTION_PLAY_PAUSE, 102))
            views.setOnClickPendingIntent(R.id.widget_next, buildActionPi(context, ACTION_NEXT, 103))
            views.setOnClickPendingIntent(R.id.widget_fav, buildActionPi(context, ACTION_FAV, 104))
            views.setOnClickPendingIntent(R.id.widget_shuffle, buildActionPi(context, ACTION_SHUFFLE, 105))
            views.setOnClickPendingIntent(R.id.widget_repeat, buildActionPi(context, ACTION_REPEAT, 106))

            mgr.updateAppWidget(widgetId, views)
        }

        private fun buildActionPi(context: Context, action: String, reqCode: Int): PendingIntent {
            val intent = Intent(context, YoinWidgetProvider::class.java).apply {
                this.action = action
            }
            return PendingIntent.getBroadcast(
                context,
                reqCode,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        private fun decodeSampledBitmap(path: String, reqSize: Int): Bitmap? {
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, opts)
            var inSample = 1
            while (opts.outWidth / inSample > reqSize * 2 && opts.outHeight / inSample > reqSize * 2) {
                inSample *= 2
            }
            val decodeOpts = BitmapFactory.Options().apply { inSampleSize = inSample }
            return BitmapFactory.decodeFile(path, decodeOpts)
        }

        private fun makeRoundedBitmap(
            src: Bitmap,
            sizePx: Int,
            radiusPx: Float,
            isVinyl: Boolean = false
        ): Bitmap {
            val scaled = Bitmap.createScaledBitmap(src, sizePx, sizePx, true)
            if (radiusPx <= 0.5f && !isVinyl) return scaled
            val output = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(output)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            val rect = Rect(0, 0, sizePx, sizePx)
            canvas.drawRoundRect(RectF(rect), radiusPx, radiusPx, paint)
            paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
            canvas.drawBitmap(scaled, rect, rect, paint)
            if (isVinyl) {
                val cx = sizePx / 2f
                val holePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.parseColor("#FF140F0B")
                }
                val rimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.parseColor("#FFE6A23C")
                    style = Paint.Style.STROKE
                    strokeWidth = 4f
                }
                canvas.drawCircle(cx, cx, 14f, holePaint)
                canvas.drawCircle(cx, cx, 14f, rimPaint)
            }
            if (scaled !== src) scaled.recycle()
            return output
        }
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        updateAll(context, notifyQueue = true)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        updateSingle(context, appWidgetManager, appWidgetId)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        val cmd = when (intent.action) {
            ACTION_PREV -> "previous"
            ACTION_PLAY_PAUSE -> "playPause"
            ACTION_NEXT -> "next"
            ACTION_FAV -> "toggleFavorite"
            ACTION_SHUFFLE -> "toggleShuffle"
            ACTION_REPEAT -> "cycleRepeat"
            ACTION_JUMP_QUEUE -> {
                val idx = intent.getIntExtra(EXTRA_QUEUE_INDEX, -1)
                if (idx >= 0) "jumpQueue:$idx" else null
            }
            else -> null
        } ?: return

        val handled = YoinWidgetBridge.dispatch(cmd)
        if (!handled) {
            val launch = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            context.startActivity(launch)
        }
    }
}
