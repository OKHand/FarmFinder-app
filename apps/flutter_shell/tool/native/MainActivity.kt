package com.hangyeolseed.farmfinder_app

import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.browser.customtabs.CustomTabsClient
import androidx.browser.customtabs.CustomTabsIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private fun loginUri(value: String): Uri? {
        if (value.length > 8192) return null
        val uri = Uri.parse(value)
        if (uri.scheme != "https" || uri.host != "accounts.google.com" ||
            uri.path != "/AccountChooser" || uri.port !in listOf(-1, 443) ||
            !uri.userInfo.isNullOrEmpty() || !uri.fragment.isNullOrEmpty() ||
            uri.queryParameterNames != setOf("continue", "service", "hl") ||
            uri.getQueryParameters("continue").size != 1 ||
            uri.getQueryParameters("service") != listOf("wise") ||
            uri.getQueryParameters("hl") != listOf("ko")) return null
        val target = Uri.parse(uri.getQueryParameter("continue") ?: return null)
        if (target.scheme != "https" || target.host != "script.google.com" ||
            target.port !in listOf(-1, 443) || !target.userInfo.isNullOrEmpty() ||
            !target.fragment.isNullOrEmpty() ||
            !Regex("^/macros/s/[A-Za-z0-9_-]+/exec$").matches(target.path ?: "") ||
            target.queryParameterNames != setOf("device") ||
            target.getQueryParameters("device").size != 1 ||
            !Regex("^[a-f0-9]{64}$").matches(target.getQueryParameter("device") ?: "")) return null
        return uri
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hangyeol/isolated_auth_browser")
            .setMethodCallHandler { call, result ->
                if (call.method != "open") { result.notImplemented(); return@setMethodCallHandler }
                try {
                    val uri = loginUri(call.arguments as? String ?: "")
                    if (uri == null) {
                        result.error("INVALID_URL", "Invalid Google login URL", null)
                        return@setMethodCallHandler
                    }
                    // Only use providers that advertise official ephemeral tabs.
                    val browser = listOf("com.android.chrome", "com.chrome.beta", "com.chrome.dev", "com.chrome.canary")
                        .firstOrNull { CustomTabsClient.isEphemeralBrowsingSupported(this, it) }
                    if (browser == null) { result.success(false); return@setMethodCallHandler }
                    val tab = CustomTabsIntent.Builder().setEphemeralBrowsingEnabled(true).setShowTitle(true).build()
                    tab.intent.setPackage(browser)
                    tab.launchUrl(this, uri)
                    result.success(true)
                } catch (_: Exception) { result.success(false) }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hangyeol/background_search")
            .setMethodCallHandler { call, result ->
                val args = call.arguments as? Map<*, *>
                val title = (args?.get("title") as? String) ?: SearchKeepAliveService.DEFAULT_TITLE
                val body = (args?.get("body") as? String) ?: SearchKeepAliveService.DEFAULT_BODY
                when (call.method) {
                    "start" -> {
                        try {
                            if (SearchKeepAliveService.isRunning) {
                                SearchKeepAliveService.updateNotification(applicationContext, title, body)
                            } else {
                                val intent = Intent(this, SearchKeepAliveService::class.java).apply {
                                    action = SearchKeepAliveService.ACTION_START
                                    putExtra(SearchKeepAliveService.EXTRA_TITLE, title)
                                    putExtra(SearchKeepAliveService.EXTRA_BODY, body)
                                }
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                    startForegroundService(intent)
                                } else {
                                    startService(intent)
                                }
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "update" -> {
                        try {
                            SearchKeepAliveService.updateNotification(applicationContext, title, body)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "stop" -> {
                        try {
                            stopService(Intent(this, SearchKeepAliveService::class.java))
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "getFilesDir" -> {
                        try {
                            result.success(filesDir.absolutePath)
                        } catch (_: Exception) {
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
