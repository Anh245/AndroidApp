package vn.nhom12.expense_manager

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingSave: MethodChannel.Result? = null
    private var csvContent: String? = null
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "expense_manager/files").setMethodCallHandler { call, result ->
            if (call.method != "saveCsv") { result.notImplemented(); return@setMethodCallHandler }
            if (pendingSave != null) { result.error("BUSY", "Đang lưu tệp khác.", null); return@setMethodCallHandler }
            val content = call.argument<String>("content")
            val filename = call.argument<String>("filename")
            if (content == null || filename == null) { result.error("INVALID", "Thiếu dữ liệu xuất.", null); return@setMethodCallHandler }
            pendingSave = result
            csvContent = content
            try {
                startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "text/csv"
                    putExtra(Intent.EXTRA_TITLE, filename)
                }, 701)
            } catch (error: Exception) {
                pendingSave = null; csvContent = null
                result.error("SAVE_FAILED", "Không mở được bộ chọn tệp.", null)
            }
        }
    }
    @Deprecated("Used by FlutterActivity activity result dispatch")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 701) return
        val result = pendingSave ?: return
        val content = csvContent
        pendingSave = null; csvContent = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) { result.success(false); return }
        try {
            val output = contentResolver.openOutputStream(data.data!!, "wt") ?: throw IllegalStateException("No output stream")
            output.use { it.write((content ?: "").toByteArray(Charsets.UTF_8)) }
            result.success(true)
        } catch (error: Exception) { result.error("SAVE_FAILED", "Không lưu được tệp. Vui lòng chọn vị trí khác.", null) }
    }
}
