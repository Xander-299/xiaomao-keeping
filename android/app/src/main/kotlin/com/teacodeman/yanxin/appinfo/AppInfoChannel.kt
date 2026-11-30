package com.teacodeman.yanxin.appinfo

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 平台通道 `yanxin/app_info`。
 *
 * 只回答「当前安装包的版本号」—— `versionName` / `versionCode` 都从 PackageManager 读，
 * 与 `pubspec.yaml` 是同一处真相（Gradle 会把 pubspec 的 version 写进 manifest）。
 *
 * 为什么需要：「我的」页那张卡原来硬编码 `v0.8.12`，已经漏了 5 个版本，
 * 2026-12-01 真机截图里还在显示旧号。界面上不该再出现「随手写死、忘了同步」的版本字符串。
 *
 * ⚠️ 只读本应用自己的包信息，不碰别家应用。
 */
class AppInfoChannel(private val context: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val NAME = "yanxin/app_info"
    }

    private var channel: MethodChannel? = null

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, NAME).also { it.setMethodCallHandler(this) }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "version" -> result.success(readVersion())
            else -> result.notImplemented()
        }
    }

    private fun readVersion(): Map<String, Any?> {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        val code = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.P) {
            info.longVersionCode.toInt()
        } else {
            @Suppress("DEPRECATION")
            info.versionCode
        }
        return mapOf("name" to info.versionName, "code" to code)
    }
}
