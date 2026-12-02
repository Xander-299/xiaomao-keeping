/// 周期账单的依赖注入（F7.23）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers/database.dart';
import '../../../data/repositories/recurring_repository.dart';
import '../data/recurring_notifier.dart';
import 'recurring_scheduler.dart';

/// 提醒通道（测试里 override 成假实现）。
final Provider<RecurringNotifier> recurringNotifierProvider =
    Provider<RecurringNotifier>((Ref ref) => const MethodChannelRecurringNotifier());

final Provider<RecurringRepository> recurringRepositoryProvider =
    Provider<RecurringRepository>(
  (Ref ref) => RecurringRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(transactionRepositoryProvider),
  ),
);

final Provider<RecurringScheduler> recurringSchedulerProvider =
    Provider<RecurringScheduler>(
  (Ref ref) => RecurringScheduler(
    repo: ref.watch(recurringRepositoryProvider),
    accounts: ref.watch(accountRepositoryProvider),
    notifier: ref.watch(recurringNotifierProvider),
  ),
);
