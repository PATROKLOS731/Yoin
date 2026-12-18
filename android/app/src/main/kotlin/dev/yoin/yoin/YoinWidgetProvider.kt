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

        fun updateAll(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, YoinWidgetProvider::class.java))
            if (ids.isEmpty()) return
            for (id in ids) {
                updateSingle(context, mgr, id)
            }
        }

        private fun updateSingle(context: Context, mgr: AppWidgetManager, widgetId: Int) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val title = prefs.getString("title", "Not Playing") ?: "Not Playing"
            val artist = prefs.getString("artist", "Tap to open Yoin") ?: "Tap to open Yoin"
            val isPlaying = prefs.getBoolean("isPlaying", false)
            val isFavorite = prefs.getBoolean("isFavorite", false)
            val skin = prefs.getString("skin", "hifi") ?: "hifi"
            val artPath = prefs.getString("artPath", null)

            val views = RemoteViews(context.packageName, R.layout.yoin_widget_layout)

            // Live 5-Skin styling (HI-FI / LUX / MONO / CYBER / WARM)
            val bgRes: Int
            val playBgRes: Int
            val badgeText: String
            val badgeColor: Int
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
                    badgeColor = Color.WHITE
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
                    badgeText = "YOIN 余韻"
                    badgeColor = Color.parseColor("#FF22D3EE")
                    titleColor = Color.WHITE
                    artistColor = Color.parseColor("#A6FFFFFF")
                    artRadius = 28f
                    favFilledRes = R.drawable.ic_widget_heart_filled
                    displayTitle = title
                    displayArtist = artist
                }
                "cyber" -> {
                    bgRes = R.drawable.yoin_widget_bg_cyber
                    playBgRes = R.drawable.yoin_widget_play_cyber
                    badgeText = "// YOIN_CYBER"
                    badgeColor = Color.parseColor("#FF00F5D4")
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
                    badgeColor = Color.parseColor("#FFE6A23C")
                    titleColor = Color.parseColor("#FFF4E8D4")
                    artistColor = Color.parseColor("#CCE6A23C")
                    artRadius = 80f
                    favFilledRes = R.drawable.ic_widget_heart_filled_warm
                    displayTitle = title
                    displayArtist = artist
                }
                else -> {
                    bgRes = R.drawable.yoin_widget_bg_hifi
                    playBgRes = R.drawable.yoin_widget_play_hifi
                    badgeText = "YOIN · HI-FI"
                    badgeColor = Color.parseColor("#FFFF5500")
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
            views.setTextViewText(R.id.widget_title, displayTitle)
            views.setTextColor(R.id.widget_title, titleColor)
            views.setTextViewText(R.id.widget_artist, displayArtist)
            views.setTextColor(R.id.widget_artist, artistColor)
            views.setImageViewResource(
                R.id.widget_play_pause,
                if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
            )
            views.setImageViewResource(
                R.id.widget_fav,
                if (isFavorite) favFilledRes else R.drawable.ic_widget_heart_outline
            )

            var setBitmap = false
            if (!artPath.isNullOrEmpty()) {
                val f = File(artPath)
                if (f.exists()) {
                    try {
                        val raw = decodeSampledBitmap(f.absolutePath, 160)
                        if (raw != null) {
                            val shaped = makeRoundedBitmap(raw, 160, artRadius, isVinylDisc)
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

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val launchPi = PendingIntent.getActivity(
                context,
                100,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, launchPi)
            views.setOnClickPendingIntent(R.id.widget_prev, buildActionPi(context, ACTION_PREV, 101))
            views.setOnClickPendingIntent(R.id.widget_play_pause, buildActionPi(context, ACTION_PLAY_PAUSE, 102))
            views.setOnClickPendingIntent(R.id.widget_next, buildActionPi(context, ACTION_NEXT, 103))
            views.setOnClickPendingIntent(R.id.widget_fav, buildActionPi(context, ACTION_FAV, 104))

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
        updateAll(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        val cmd = when (intent.action) {
            ACTION_PREV -> "previous"
            ACTION_PLAY_PAUSE -> "playPause"
            ACTION_NEXT -> "next"
            ACTION_FAV -> "toggleFavorite"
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