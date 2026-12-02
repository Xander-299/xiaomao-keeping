package com.teacodeman.yanxin.recurring

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/**
 * 周期账单的**提醒闹钟**（F7.23）。
 *
 * 只负责「到点弹一条通知」，不负责落账 —— 落账（生成待确认的期）由 Dart 侧在
 * App 回前台时补跑，两边都调同一个纯函数（`recurrence_rule.dart`）。
 *
 * 为什么只有一条闹钟：每条规则一个闹钟会撞上 Android 对 exact alarm 的配额限制，
 * 也没必要 —— 响完立刻按「下一个最近的提醒时间」重排即可。
 *
 * 用 `setAndAllowWhileIdle`（非精确）：Doze 下可能迟几分钟到几十分钟，
 * 但不需要 `SCHEDULE_EXACT_ALARM` 权限，也不会被系统判为滥用。
 */
object RecurringAlarm {

    private const val TAG = "RecurringAlarm"
    private const val REQ_CODE = 0x7A17
    const val ACTION_FIRE = "com.teacodeman.yanxin.recurring.FIRE"
    const val EXTRA_TITLE = "title"
    const val EXTRA_BODY = "body"

    private const val PREFS = "recurring_alarm"
    private const val KEY_AT = "at_ms"
    private const val KEY_TITLE = "title"
    private const val KEY_BODY = "body"

    fun schedule(context: Context, atMs: Long, title: String, body: String) {
        val am = context.getSystemService(AlarmManager::class.java) ?: run {
            Log.w(TAG, "取不到 AlarmManager，提醒未排期")
            return
        }
        // 记下来：开机后 BOOT_COMPLETED 用它重建（进程被杀也不丢）
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putLong(KEY_AT, atMs)
            .putString(KEY_TITLE, title)
            .putString(KEY_BODY, body)
            .apply()
        try {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending(context, title, body))
            Log.i(TAG, "提醒已排期：${java.util.Date(atMs)} · $title")
        } catch (t: Throwable) {
            Log.w(TAG, "排期失败（可能有后台限制）：$t")
        }
    }

    fun cancel(context: Context) {
        val am = context.getSystemService(AlarmManager::class.java) ?: return
        am.cancel(pending(context, "", ""))
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
    }

    /** 开机后重建（由接收器调用）：有记录才重排，没有就不动。 */
    fun restore(context: Context) {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val at = p.getLong(KEY_AT, 0L)
        if (at <= System.currentTimeMillis()) return
        schedule(context, at, p.getString(KEY_TITLE, "") ?: "", p.getString(KEY_BODY, "") ?: "")
    }

    private fun pending(context: Context, title: String, body: String): PendingIntent {
        val intent = Intent(context, RecurringAlarmReceiver::class.java)
            .setAction(ACTION_FIRE)
            .putExtra(EXTRA_TITLE, title)
            .putExtra(EXTRA_BODY, body)
        return PendingIntent.getBroadcast(
            context,
            REQ_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}

/**
 * 闹钟/开机接收器。
 *
 * 到点 → 弹通知（内容由 Dart 上次排期时给好）；开机 → 按记录重排。
 * 通知点了之后打开 App，真正的「生成待确认」在那时由 Dart 补跑完成。
 */
class RecurringAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            RecurringAlarm.ACTION_FIRE -> {
                val title = intent.getStringExtra(RecurringAlarm.EXTRA_TITLE).orEmpty()
                val body = intent.getStringExtra(RecurringAlarm.EXTRA_BODY).orEmpty()
                RecurringNotifier.show(context, title, body)
            }
            Intent.ACTION_BOOT_COMPLETED -> RecurringAlarm.restore(context)
        }
    }
}
