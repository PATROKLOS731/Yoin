package dev.yoin.yoin

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Environment
import io.flutter.plugin.common.MethodChannel
import java.io.File

object YoinFolderPicker {
    const val REQUEST_CODE = 9412
    private var pendingResult: MethodChannel.Result? = null

    fun launch(activity: Activity, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("ALREADY_PICKING", "Folder picker already open", null)
            return
        }
        pendingResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            }
            activity.startActivityForResult(intent, REQUEST_CODE)
        } catch (t: Throwable) {
            pendingResult = null
            result.error("PICKER_ERR", t.message, null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val cb = pendingResult
        pendingResult = null
        if (cb == null) return true

        if (resultCode != Activity.RESULT_OK || data == null) {
            cb.success(null)
            return true
        }
        val uri = data.data
        val resolved = if (uri != null) resolveTreeUriToPath(uri) else null
        cb.success(resolved)
        return true
    }

    private fun resolveTreeUriToPath(uri: Uri): String? {
        val raw = uri.toString()
        val decoded = Uri.decode(raw)
        val idx = decoded.indexOf("tree/")
        if (idx >= 0) {
            val treePart = decoded.substring(idx + 5)
            val colon = treePart.indexOf(':')
            if (colon >= 0) {
                val volume = treePart.substring(0, colon)
                val subPath = treePart.substring(colon + 1)
                if (volume.equals("primary", ignoreCase = true)) {
                    val base = Environment.getExternalStorageDirectory().absolutePath
                    val full = if (subPath.isEmpty()) base else "$base/$subPath"
                    if (File(full).exists()) return full
                } else {
                    val sdRoot = File("/storage/$volume")
                    val full = if (subPath.isEmpty()) sdRoot.absolutePath else "${sdRoot.absolutePath}/$subPath"
                    if (File(full).exists()) return full
                }
            }
        }
        return null
    }
}
