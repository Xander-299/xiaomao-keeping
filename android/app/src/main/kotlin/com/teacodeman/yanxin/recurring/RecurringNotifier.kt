package com.teacodeman.yanxin.recurring

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import com.teacodeman.yanxin.MainActivity

/**
 * 周期账单的通知（F7.23）。
 *
 * 独立渠道 `recurring`：用户在系统里可以单独关掉它，**不影响**自动记账的 `autobook` 渠道
 * （两个功能的打扰程度完全不同，共用一个渠道等于绑架）。
 */
object RecurringNotifier {

    private const val CHANNEL_ID = "recurring"
    private const val NOTIFICATION_ID = 0x7A18

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "周期账单提醒",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "每月房租、会员费等周期账到期时提醒"
            enableVibration(false)
            setShowBadge(true)
        }
        manager.createNotificationChannel(channel)
    }

    fun show(context: Context, title: String, body: String) {
        ensureChannel(context)
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val open = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra("recurring_open", true)
        val pi = PendingIntent.getActivity(
            context,
            NOTIFICATION_ID,
            open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val notification = builder
            .setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(title.ifBlank { "周期账单" })
            .setContentText(body.ifBlank { "有一笔周期账单到期了" })
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()
        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (_: Throwable) {
            // 没有通知权限等情况：静默失败，App 内提示仍在
        }
    }
}
