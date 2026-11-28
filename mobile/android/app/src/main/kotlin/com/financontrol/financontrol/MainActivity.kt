package com.financontrol.financontrol

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var bankCaptureChannels: BankCaptureChannels? = null
    private var appPrivacy: AppPrivacyChannel? = null
    private var csvFiles: CsvFileChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AppPrivacyChannel.applyScreenProtection(this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bankCaptureChannels = BankCaptureChannels(this, flutterEngine.dartExecutor.binaryMessenger)
        appPrivacy = AppPrivacyChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        csvFiles = CsvFileChannel(this, flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        bankCaptureChannels?.dispose()
        bankCaptureChannels = null
        appPrivacy?.dispose()
        appPrivacy = null
        csvFiles?.dispose()
        csvFiles = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        appPrivacy?.onActivityResult(requestCode, resultCode)
        csvFiles?.onActivityResult(requestCode, resultCode, data)
    }
}
