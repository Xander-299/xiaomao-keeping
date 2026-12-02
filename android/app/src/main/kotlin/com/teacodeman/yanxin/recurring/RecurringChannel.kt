package com.teacodeman.yanxin.recurring

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 平台通道 `yanxin/recurring`（F7.23）。
 *
 * 只做三件事：排/取消提醒闹钟、立刻弹一条通知（自测用）、查/申请通知权限。
 * 到期的业务判断（哪一期该生成）全在 Dart，原生侧不读数据库。
 */
class RecurringChannel(private val activity: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val NAME = "yanxin/recurring"
        private const val REQ_POST_NOTIFICATIONS = 0x7A19

        fun notificationsAllowed(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                val manager = context.getSystemService(Context.NOTIFICATION_SERVICE)
                    as? android.app.NotificationManager ?: return false
                return try { manager.areNotificationsEnabled() } catch (_: Exception) { false }
            }
            if (context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
            ) return false
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE)
                as? android.app.NotificationManager ?: return false
            return try { manager.areNotificationsEnabled() } catch (_: Exception) { false }
        }
    }

    private var channel: MethodChannel? = null

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, NAME).also { it.setMethodCallHandler(this) }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    /** 申请结果由 MainActivity 转发过来（Dart 侧下次回前台会重新查一次状态）。 */
    fun onPermissionResult() {
        channel?.invokeMethod("permissionResult", notificationsAllowed(activity))
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "schedule" -> {
                val atMs = (call.argument<Number>("atMs") ?: 0).toLong()
                val title = call.argument<String>("title").orEmpty()
                val body = call.argument<String>("body").orEmpty()
                if (atMs <= 0) {
                    result.error("bad_args", "atMs 必须 > 0", null)
                } else {
                    RecurringAlarm.schedule(activity, atMs, title, body)
                    result.success(true)
                }
            }
            "cancel" -> {
                RecurringAlarm.cancel(activity)
                result.success(true)
            }
            "notifyNow" -> {
                RecurringNotifier.show(
                    activity,
                    call.argument<String>("title").orEmpty(),
                    call.argument<String>("body").orEmpty(),
                )
                result.success(true)
            }
            "permission" -> result.success(notificationsAllowed(activity))
            "requestPermission" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                    !notificationsAllowed(activity)
                ) {
                    activity.requestPermissions(
                        arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                        REQ_POST_NOTIFICATIONS,
                    )
                }
                result.success(notificationsAllowed(activity))
            }
            else -> result.notImplemented()
        }
    }
}
