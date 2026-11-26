package com.getcoregroup.shilotauser

import android.preference.PreferenceManager
import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.core.content.FileProvider
import java.io.File
import java.io.OutputStream
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var receiptImage: ByteArray? = null
    private var receiptResult: MethodChannel.Result? = null
    private val saveReceiptRequest = 896

    private fun writeReceipt(image: ByteArray, output: OutputStream) {
        val bitmap = BitmapFactory.decodeByteArray(image, 0, image.size) ?: error("Invalid receipt image")
        check(bitmap.compress(Bitmap.CompressFormat.JPEG, 95, output))
        bitmap.recycle()
    }

    @Deprecated("Android activity result API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != saveReceiptRequest) return
        val result = receiptResult
        val image = receiptImage
        receiptResult = null
        receiptImage = null
        if (resultCode != Activity.RESULT_OK || data?.data == null || image == null) {
            result?.success(null)
            return
        }
        try {
            contentResolver.openOutputStream(data.data!!)?.use { writeReceipt(image, it) }
                ?: error("Could not open destination")
            result?.success(true)
        } catch (e: Exception) { result?.error("SAVE_FAILED", "Unable to save receipt", null) }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shilota/receipt")
            .setMethodCallHandler { call, result ->
                val image = call.argument<ByteArray>("image")
                val id = (call.argument<String>("id") ?: "ride").replace(Regex("[^a-zA-Z0-9_-]"), "")
                try {
                    if (image == null || image.isEmpty()) { result.error("RECEIPT_FAILED", "Receipt image unavailable", null); return@setMethodCallHandler }
                    when (call.method) {
                        "save" -> {
                            if (receiptResult != null) { result.error("BUSY", "Save already in progress", null); return@setMethodCallHandler }
                            receiptImage = image
                            receiptResult = result
                            startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "image/jpeg"
                                putExtra(Intent.EXTRA_TITLE, "Shilota-receipt-$id.jpg")
                            }, saveReceiptRequest)
                        }
                        "share" -> {
                            val folder = File(cacheDir, "receipts")
                            check(folder.exists() || folder.mkdirs())
                            val file = File(folder, "Shilota-receipt-$id.jpg")
                            file.outputStream().use { writeReceipt(image, it) }
                            val uri = FileProvider.getUriForFile(this, "$packageName.receiptprovider", file)
                            startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                                type = "image/jpeg"
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }, "Share receipt"))
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    receiptResult = null; receiptImage = null
                    result.error("RECEIPT_FAILED", "Unable to export receipt", null)
                }
            }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "shilota/widget_shortcuts",
        ).setMethodCallHandler { call, result ->
            if (call.method == "syncSavedPlaces") {
                val homeLabel = call.argument<String>("homeLabel") ?: "Home"
                val workLabel = call.argument<String>("workLabel") ?: "Work"
                val prefs = PreferenceManager.getDefaultSharedPreferences(this)
                prefs.edit()
                    .putString("widget_home_label", homeLabel)
                    .putString("widget_work_label", workLabel)
                    .apply()
                FavoriteShortcutWidget.refreshAll(this)
                result.success(true)
            } else {
                result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "shilota/app_config",
        ).setMethodCallHandler { call, result ->
            if (call.method == "getGeoapifyApiKey") {
                result.success(BuildConfig.GEOAPIFY_API_KEY.trim())
            } else {
                result.notImplemented()
            }
        }
    }
}
