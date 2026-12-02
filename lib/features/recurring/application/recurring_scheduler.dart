/// 周期账单的调度器（F7.23）。
///
/// 两件事：
/// 1. **补跑**：App 回前台时，把「上次生成之后、今天之前」该有的期补出来
///    —— 只补**最近一期**，更早的由界面按引擎现算成「N 期未处理」；
/// 2. **排提醒**：算出下一条最近的提醒时间，交给原生排一个闹钟（响完再重排）。
///
/// 不碰 Android API：原生侧只有 [RecurringNotifier] 一个接口，测试里换成假实现即可。
library;

import '../../../core/db/database.dart';
import '../../../data/repositories/account_repository.dart';
import '../../../data/repositories/recurring_repository.dart';
import '../data/recurring_notifier.dart';
import 'recurrence_rule.dart';

/// 一条待排期的提醒。
class ReminderPlan {
  const ReminderPlan({
    required this.atMs,
    required this.title,
    required this.body,
    required this.dueDate,
  });

  final int atMs;
  final String title;
  final String body;
  final String dueDate;

  DateTime get at => DateTime.fromMillisecondsSinceEpoch(atMs);
}

class RecurringScheduler {
  RecurringScheduler({
    required this.repo,
    required this.accounts,
    required this.notifier,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final RecurringRepository repo;
  final AccountRepository accounts;
  final RecurringNotifier notifier;
  final DateTime Function() _clock;

  /// 补跑：只生成**最近一期**；`autoGenerate` 的规则直接确认入账。
  ///
  /// 返回本次新生成/入账的期数（0 表示无事可做，可安全重复调用）。
  Future<int> catchUp(String bookId) async {
    final String today = dateKey(_clock());
    final List<RecurringRuleRow> rules = await repo.listRules(bookId);
    int created = 0;

    for (final RecurringRuleRow rule in rules) {
      if (rule.paused) continue;
      final List<RecurringOccurrenceRow> existing =
          await repo.occurrencesOfRule(rule.id);
      // 「上一次生成到哪儿」不看状态：跳过/确认都算已处理。
      String? last;
      for (final RecurringOccurrenceRow o in existing) {
        if (last == null || o.dueDate.compareTo(last) > 0) last = o.dueDate;
      }

      final List<String> due = dueDatesAfter(
        RecurrenceSpec.fromRow(rule),
        last,
        today,
      );
      if (due.isEmpty) continue;

      // 只取最近一期：更早的留给界面展示「N 期未处理」，不自动灌进流水。
      final RecurringOccurrenceRow occ = await repo.insertOccurrence(
        OccurrenceDraft(
          ruleId: rule.id,
          bookId: rule.bookId,
          dueDate: due.last,
          type: rule.type,
          amountCents: rule.amountCents,
          categoryId: rule.categoryId,
          accountId: rule.accountId,
          note: rule.note,
        ),
      );
      created++;

      if (rule.autoGenerate) {
        final String? accountId = await _resolveAccount(rule);
        // 流水校验要求支出有分类：没分类就留在「待确认」，不要静默丢掉。
        final bool categoryOk =
            rule.type != 'expense' || (rule.categoryId?.isNotEmpty ?? false);
        if (accountId != null && categoryOk) {
          try {
            await repo.confirmOccurrence(occ.id, accountId: accountId);
          } catch (_) {
            // 单条失败不影响其它规则
          }
        }
      }
    }
    return created;
  }

  /// 算出「下一条最近的提醒」并交给原生排期；没有规则时取消闹钟。
  Future<ReminderPlan?> reschedule(String bookId) async {
    final List<RecurringRuleRow> rules = await repo.listRules(bookId);
    final DateTime now = _clock();
    ReminderPlan? best;

    for (final RecurringRuleRow rule in rules) {
      if (rule.paused) continue;
      final RecurrenceSpec spec = RecurrenceSpec.fromRow(rule);
      for (int i = 0; i < 400; i++) {
        final String? d = occurrenceDate(spec, i);
        if (d == null) break;
        final DateTime at = _withReminderTime(d, rule.reminderTime);
        if (at.isBefore(now)) continue;
        if (best == null || at.isBefore(best.at)) {
          best = ReminderPlan(
            atMs: at.millisecondsSinceEpoch,
            dueDate: d,
            title: _titleOf(rule),
            body: '今天到期 · ${_amountText(rule)}',
          );
        }
        break; // 这条规则的最近一期找到了，后面的不用看
      }
    }

    if (best == null) {
      await notifier.cancel();
      return null;
    }
    final bool ok = await notifier.schedule(
      atMs: best.atMs,
      title: best.title,
      body: best.body,
    );
    return ok ? best : null;
  }

  Future<String?> _resolveAccount(RecurringRuleRow rule) async {
    if (rule.accountId != null && rule.accountId!.isNotEmpty) {
      return rule.accountId;
    }
    final List<Account> all = await accounts.listByBook(rule.bookId);
    return all.isEmpty ? null : all.first.id;
  }

  DateTime _withReminderTime(String dueDate, String hhmm) {
    final List<String> parts = hhmm.split(':');
    final int h = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 9 : 9;
    final int m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    final DateTime d = parseDateKey(dueDate);
    return DateTime(d.year, d.month, d.day, h.clamp(0, 23), m.clamp(0, 59));
  }

  String _titleOf(RecurringRuleRow rule) =>
      rule.note.isNotEmpty ? rule.note : (rule.type == 'income' ? '周期收入' : '周期账单');

  String _amountText(RecurringRuleRow rule) {
    final int yuan = rule.amountCents ~/ 100;
    final int cents = rule.amountCents % 100;
    return '¥$yuan.${cents.toString().padLeft(2, '0')}';
  }
}
