package com.example.storage_assistant

import android.content.Intent
import android.net.Uri
import android.nfc.NfcAdapter
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {

    private var nfcAdapter: NfcAdapter? = null

    companion object {
        private const val CHANNEL = "com.example/storage_assistant/pick_image"
        private const val PICK_REQ_CODE = 1001
    }

    private var pickChannel: MethodChannel? = null
    private var pendingPickResult: MethodChannel.Result? = null
    // 防止华为 ROM 对 onActivityResult 多次派发导致 MethodChannel.Result
    // 被二次 submit 抛 "Reply already submitted" 崩溃：只允许提交一次。
    private val resultSubmitted = AtomicBoolean(false)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pickChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        pickChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "pickFromGallery" -> {
                    pendingPickResult = result
                    resultSubmitted.set(false)
                    startGalleryPick()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun startGalleryPick() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            // API 33+：MediaStore.ACTION_PICK_IMAGES 直接唤起系统 PhotoPicker，
            // 绕开 documentsui 与旧 ACTION_GET_CONTENT/PICK，无"下载内容"入口。
            Intent(android.provider.MediaStore.ACTION_PICK_IMAGES)
        } else {
            // API 31/32：ACTION_PICK + MediaStore content URI（华为上仍走 documentsui
            // 但比 ACTION_GET_CONTENT 的"下载内容"默认入口更贴近图库；用户可切标签）
            Intent(Intent.ACTION_PICK,
                android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI).apply {
                type = "image/*"
            }
        }
        startActivityForResult(intent, PICK_REQ_CODE)
    }

    @Override
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_REQ_CODE) return
        // 关键：仅首次有效派发才提交结果；后续重复派发（华为 ROM）一律忽略，
        // 从根源消除 "Reply already submitted" 崩溃。
        if (!resultSubmitted.compareAndSet(false, true)) return
        pendingPickResult?.let { result ->
            val path = if (resultCode == android.app.Activity.RESULT_OK) {
                // ACTION_PICK_IMAGES 返回的 data?.data 是 content://media/external/images/...，
                // 与旧 ACTION_PICK/GET_CONTENT 的 content:// 同样走 openInputStream。
                copyToPrivate(data?.data)
            } else {
                null // 用户取消
            }
            result.success(path)
        }
        pendingPickResult = null
    }

    private fun copyToPrivate(uri: Uri?): String? {
        if (uri == null) return null
        return try {
            val out = java.io.File(filesDir, "picked_" + System.currentTimeMillis() + ".jpg")
            contentResolver.openInputStream(uri)?.use { input ->
                out.outputStream().use { o -> input.copyTo(o) }
            }
            out.absolutePath
        } catch (e: Exception) {
            null
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        
        val action = intent.action
        if (action != null && action.startsWith("android.nfc.action")) {
            // 完全消费掉 NFC 意图，防止系统传递给其他应用
            intent.setAction(null)
            intent.setData(null)
            intent.setType(null)
            intent.setFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            
            // 清除所有 extras
            intent.replaceExtras(android.os.Bundle())
            
            // 如果是 Android 10+，清除剪贴板数据
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                intent.clipData = null
            }
        }
        
        setIntent(intent)
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        nfcAdapter = NfcAdapter.getDefaultAdapter(this)
        
        val intent = intent
        val action = intent.action
        if (action != null && action.startsWith("android.nfc.action")) {
            intent.setAction(null)
            intent.setData(null)
            intent.setType(null)
        }
    }

    override fun onResume() {
        super.onResume()
        
        val intent = intent
        val action = intent.action
        if (action != null && action.startsWith("android.nfc.action")) {
            intent.setAction(null)
            intent.setData(null)
            intent.setType(null)
        }
    }

    override fun onPause() {
        super.onPause()
        // 在应用暂停时，确保 NFC 意图被清除
        val intent = intent
        val action = intent.action
        if (action != null && action.startsWith("android.nfc.action")) {
            intent.setAction(null)
            intent.setData(null)
            intent.setType(null)
        }
    }
}
