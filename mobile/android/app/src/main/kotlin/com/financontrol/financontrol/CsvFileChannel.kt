package com.financontrol.financontrol

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.concurrent.Executors

internal class CsvFileChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "financontrol/files")
    private val reader = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "openCsv") openCsv(result) else result.notImplemented()
        }
    }

    private fun openCsv(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("csv_busy", "Ya hay una selección de archivo abierta.", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf(
                "text/csv", "text/comma-separated-values", "text/x-csv", "application/csv",
                "text/plain", "application/vnd.ms-excel", "application/octet-stream",
            ))
        pending = result
        try {
            startPicker(intent)
        } catch (_: Exception) {
            pending = null
            result.error("csv_unreadable", "No se pudo abrir el selector de archivos.", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun startPicker(intent: Intent) = activity.startActivityForResult(intent, requestCode)

    fun onActivityResult(request: Int, resultCode: Int, data: Intent?) {
        if (request != requestCode) return
        val result = pending ?: return
        if (resultCode != Activity.RESULT_OK) {
            pending = null
            result.success(null)
            return
        }
        val uri = data?.data
        if (uri?.scheme != ContentResolver.SCHEME_CONTENT) {
            pending = null
            result.error("csv_unreadable", "No se pudo leer el archivo seleccionado.", null)
            return
        }
        reader.submit {
            val response = runCatching { readFile(uri) }
            activity.runOnUiThread {
                if (pending === result) {
                    pending = null
                    response.fold(result::success) { error ->
                        if (error is CsvTooLarge) {
                            result.error("csv_too_large", "El archivo CSV supera el límite de 2 MiB.", null)
                        } else {
                            result.error("csv_unreadable", "No se pudo leer el archivo seleccionado.", null)
                        }
                    }
                }
            }
        }
    }

    private fun readFile(uri: Uri): ByteArray =
        activity.contentResolver.openInputStream(uri)?.use { input ->
            val bytes = ByteArrayOutputStream()
            val buffer = ByteArray(8_192)
            while (bytes.size() < maxBytes) {
                val count = input.read(buffer, 0, minOf(buffer.size, maxBytes - bytes.size()))
                if (count < 0) return@use bytes.toByteArray()
                if (count == 0) throw IOException("Could not read CSV stream")
                bytes.write(buffer, 0, count)
            }
            if (input.read() != -1) throw CsvTooLarge()
            bytes.toByteArray()
        } ?: throw IOException("Could not open CSV stream")

    fun dispose() {
        channel.setMethodCallHandler(null)
        pending?.success(null)
        pending = null
        reader.shutdownNow()
    }

    private class CsvTooLarge : IOException()

    companion object {
        private const val requestCode = 0x4FD
        private const val maxBytes = 2 * 1_024 * 1_024
    }
}
