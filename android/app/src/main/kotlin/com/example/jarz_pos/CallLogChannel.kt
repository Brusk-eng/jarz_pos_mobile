package com.example.jarz_pos

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import android.os.Handler
import android.os.Looper
import android.provider.CallLog
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Reads the device call log so the app can prove staff called customers.
 *
 * Methods: `status` ("granted" | "denied" | "permanently_denied"), `request`
 * (bool, shows the system dialog), `query` {sinceMillis} (calls newest first,
 * max 500). The APK is sideloaded, so READ_CALL_LOG needs no Play approval.
 */
class CallLogChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "jarz/call_log"
        const val REQUEST_CODE = 7421
        private const val PREFS = "jarz_call_log"
        private const val KEY_ASKED = "asked"
        private const val LIMIT = 500
    }

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null

    private fun granted(): Boolean =
        ContextCompat.checkSelfPermission(activity, Manifest.permission.READ_CALL_LOG) ==
            PackageManager.PERMISSION_GRANTED

    private fun status(): String {
        if (granted()) return "granted"
        val asked = activity.getSharedPreferences(PREFS, 0).getBoolean(KEY_ASKED, false)
        val canAskAgain = ActivityCompat.shouldShowRequestPermissionRationale(
            activity, Manifest.permission.READ_CALL_LOG
        )
        return if (asked && !canAskAgain) "permanently_denied" else "denied"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(status())
            "request" -> {
                if (granted()) {
                    result.success(true)
                    return
                }
                if (pending != null) {
                    result.success(false)
                    return
                }
                pending = result
                activity.getSharedPreferences(PREFS, 0).edit().putBoolean(KEY_ASKED, true).apply()
                ActivityCompat.requestPermissions(
                    activity, arrayOf(Manifest.permission.READ_CALL_LOG), REQUEST_CODE
                )
            }
            "openSettings" -> {
                try {
                    val i = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                        .setData(Uri.fromParts("package", activity.packageName, null))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    activity.startActivity(i)
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            }
            "query" -> {
                if (!granted()) {
                    result.error("permission_denied", "READ_CALL_LOG not granted", null)
                    return
                }
                val since = (call.argument<Number>("sinceMillis") ?: 0).toLong()
                worker.execute {
                    try {
                        val rows = query(since)
                        main.post { result.success(rows) }
                    } catch (e: Exception) {
                        main.post { result.error("query_failed", e.message, null) }
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    /** Forwarded from MainActivity.onRequestPermissionsResult. */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val ok = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        val r = pending
        pending = null
        r?.success(ok)
        return true
    }

    private fun typeName(type: Int): String = when (type) {
        CallLog.Calls.OUTGOING_TYPE -> "outgoing"
        CallLog.Calls.INCOMING_TYPE -> "incoming"
        CallLog.Calls.MISSED_TYPE -> "missed"
        CallLog.Calls.REJECTED_TYPE -> "rejected"
        else -> "other"
    }

    private fun query(since: Long): List<Map<String, Any?>> {
        val out = ArrayList<Map<String, Any?>>()
        val projection = arrayOf(
            CallLog.Calls._ID, CallLog.Calls.NUMBER, CallLog.Calls.DATE,
            CallLog.Calls.DURATION, CallLog.Calls.TYPE
        )
        val cursor = activity.contentResolver.query(
            CallLog.Calls.CONTENT_URI, projection,
            "${CallLog.Calls.DATE} >= ?", arrayOf(since.toString()),
            "${CallLog.Calls.DATE} DESC"
        ) ?: return out
        cursor.use {
            val iId = it.getColumnIndexOrThrow(CallLog.Calls._ID)
            val iNum = it.getColumnIndexOrThrow(CallLog.Calls.NUMBER)
            val iDate = it.getColumnIndexOrThrow(CallLog.Calls.DATE)
            val iDur = it.getColumnIndexOrThrow(CallLog.Calls.DURATION)
            val iType = it.getColumnIndexOrThrow(CallLog.Calls.TYPE)
            while (it.moveToNext() && out.size < LIMIT) {
                out.add(
                    mapOf(
                        "id" to it.getLong(iId).toString(),
                        "number" to (it.getString(iNum) ?: ""),
                        "date" to it.getLong(iDate),
                        "duration" to it.getInt(iDur),
                        "type" to typeName(it.getInt(iType)),
                    )
                )
            }
        }
        return out
    }
}
