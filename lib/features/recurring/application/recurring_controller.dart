/// 周期账单的读模型（F7.23）。
///
/// 规则与待确认都按账本取；写完统一走 `refreshAfterWriteFromWidget`，
/// 保证流水/统计/日历一起刷新（HANDOFF 不变量：写后刷新只在一个地方定义）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/database.dart';
import '../../../core/providers/data_epoch.dart';
import 'recurrence_rule.dart';
import 'recurring_providers.dart';

/// 某账本的全部规则（含暂停）。
final recurringRulesProvider =
    FutureProvider.family<List<RecurringRuleRow>, String>((Ref ref, String bookId) async {
  ref.watch(dataEpochProvider);
  return ref.watch(recurringRepositoryProvider).listRules(bookId);
});

/// 某账本的待确认期（含逾期；按到期日升序）。
final recurringPendingProvider =
    FutureProvider.family<List<RecurringOccurrenceRow>, String>(
        (Ref ref, String bookId) async {
  ref.watch(dataEpochProvider);
  return ref.watch(recurringRepositoryProvider).pendingOccurrences(bookId);
});

/// 待确认条数（首页行内提示用；不依赖某个具体页面）。
final recurringPendingCountProvider =
    FutureProvider.family<int, String>((Ref ref, String bookId) async {
  ref.watch(dataEpochProvider);
  return ref.watch(recurringRepositoryProvider).countPending(bookId);
});

/// 一条规则的详情：规则 + 历史期（desc）+ 更早的未处理日期（asc）。
class RecurringDetail {
  const RecurringDetail({
    required this.rule,
    required this.occurrences,
    required this.missingDates,
  });

  final RecurringRuleRow rule;
  final List<RecurringOccurrenceRow> occurrences;
  final List<String> missingDates;

  Set<String> get existingDates =>
      <String>{for (final RecurringOccurrenceRow o in occurrences) o.dueDate};
}

/// 规则详情。规则被删/未同步到 → null。
final recurringDetailProvider =
    FutureProvider.family<RecurringDetail?, String>((Ref ref, String ruleId) async {
  ref.watch(dataEpochProvider);
  final repo = ref.watch(recurringRepositoryProvider);
  final RecurringRuleRow? rule = await repo.findRule(ruleId);
  if (rule == null) return null;
  final List<RecurringOccurrenceRow> occurrences =
      await repo.occurrencesOfRule(ruleId);
  return RecurringDetail(
    rule: rule,
    occurrences: occurrences,
    missingDates: missingDueDates(
      RecurrenceSpec.fromRow(rule),
      occurrences.map((RecurringOccurrenceRow o) => o.dueDate),
      dateKey(DateTime.now()),
    ),
  );
});
