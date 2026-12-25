package dev.yoin.yoin

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import org.json.JSONArray

private data class WidgetQueueRow(
    val queueIndex: Int,
    val title: String,
    val artist: String,
    val ext: String,
    val isCurrent: Boolean
)

class YoinWidgetQueueService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory {
        return YoinWidgetQueueFactory(applicationContext)
    }
}

class YoinWidgetQueueFactory(private val context: Context) : RemoteViewsService.RemoteViewsFactory {
    private val items = ArrayList<WidgetQueueRow>()
    private var accentColor: Int = Color.parseColor("#FFFF5500")
    private var isMono: Boolean = false

    override fun onCreate() {
        loadItems()
    }

    override fun onDataSetChanged() {
        loadItems()
    }

    private fun loadItems() {
        items.clear()
        val prefs = context.getSharedPreferences(YoinWidgetProvider.PREFS, Context.MODE_PRIVATE)
        val skin = prefs.getString("skin", "hifi") ?: "hifi"
        isMono = (skin == "monolith")
        accentColor = YoinWidgetProvider.accentForSkin(skin)

        val raw = prefs.getString("queueJson", "[]") ?: "[]"
        try {
            val arr = JSONArray(raw)
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                items.add(
                    WidgetQueueRow(
                        queueIndex = obj.optInt("index", i),
                        title = obj.optString("title", "Unknown"),
                        artist = obj.optString("artist", ""),
                        ext = obj.optString("ext", ""),
                        isCurrent = obj.optBoolean("isCurrent", false)
                    )
                )
            }
        } catch (_: Throwable) {}
    }

    override fun onDestroy() {
        items.clear()
    }

    override fun getCount(): Int = items.size

    override fun getViewAt(position: Int): RemoteViews {
        val rv = RemoteViews(context.packageName, R.layout.yoin_widget_queue_item)
        if (position < 0 || position >= items.size) return rv

        val row = items[position]
        val idxLabel = if (row.isCurrent) "▶" else String.format("%02d", row.queueIndex + 1)
        val titleText = if (isMono) row.title.uppercase() else row.title
        val artistText = if (isMono) row.artist.uppercase() else row.artist

        rv.setTextViewText(R.id.widget_q_index, idxLabel)
        rv.setTextViewText(R.id.widget_q_title, titleText)
        rv.setTextViewText(R.id.widget_q_artist, artistText)
        rv.setTextViewText(R.id.widget_q_ext, row.ext)

        if (row.isCurrent) {
            rv.setInt(R.id.widget_q_row, "setBackgroundColor", Color.parseColor("#22FFFFFF"))
            rv.setTextColor(R.id.widget_q_index, accentColor)
            rv.setTextColor(R.id.widget_q_title, accentColor)
            rv.setTextColor(R.id.widget_q_artist, Color.parseColor("#DDFFFFFF"))
            rv.setTextColor(R.id.widget_q_ext, accentColor)
        } else {
            rv.setInt(R.id.widget_q_row, "setBackgroundColor", Color.TRANSPARENT)
            rv.setTextColor(R.id.widget_q_index, Color.parseColor("#77FFFFFF"))
            rv.setTextColor(R.id.widget_q_title, Color.parseColor("#EEFFFFFF"))
            rv.setTextColor(R.id.widget_q_artist, Color.parseColor("#88FFFFFF"))
            rv.setTextColor(R.id.widget_q_ext, Color.parseColor("#66FFFFFF"))
        }

        val fillIn = Intent().apply {
            putExtra(YoinWidgetProvider.EXTRA_QUEUE_INDEX, row.queueIndex)
        }
        rv.setOnClickFillInIntent(R.id.widget_q_row, fillIn)
        return rv
    }

    override fun getLoadingView(): RemoteViews? = null
    override fun getViewTypeCount(): Int = 1
    override fun getItemId(position: Int): Long =
        if (position in items.indices) items[position].queueIndex.toLong() else position.toLong()
    override fun hasStableIds(): Boolean = true
}
