/// 周期账单列表页（F7.23）：空态 / 有规则时显示摘要。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:yanxin/core/db/database.dart';
import 'package:yanxin/data/providers/database.dart';
import 'package:yanxin/data/repositories/book_repository.dart';
import 'package:yanxin/data/repositories/recurring_repository.dart';
import 'package:yanxin/data/repositories/transaction_repository.dart';
import 'package:yanxin/features/recurring/application/recurring_providers.dart';
import 'package:yanxin/features/recurring/presentation/recurring_page.dart';

import '../../helpers/fake_recurring_notifier.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = openTestDatabase();
    addTearDown(db.close);
  });

  Widget wrap() => ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          recurringNotifierProvider.overrideWithValue(FakeRecurringNotifier()),
        ],
        child: const MaterialApp(home: RecurringPage()),
      );

  testWidgets('没有规则时显示空态', (WidgetTester tester) async {
    await BookRepository(db).ensureDefaultBook();
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.text('还没有周期账单'), findsOneWidget);
    expect(find.text('新建'), findsOneWidget);
  });

  testWidgets('有规则时显示名称、周期与金额', (WidgetTester tester) async {
    final String bookId = (await BookRepository(db).ensureDefaultBook()).id;
    await RecurringRepository(db, TransactionRepository(db)).createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 150000,
      cadence: 'monthly',
      monthDay: 5,
      firstDueDate: '2026-12-05',
      note: '房租',
    );

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.text('房租'), findsOneWidget);
    expect(find.textContaining('每月 5 号'), findsOneWidget);
    expect(find.textContaining('1500.00'), findsOneWidget);
    expect(find.text('还没有周期账单'), findsNothing);
  });


  testWidgets('待确认卡显示「还有 N 期未处理」（锚点之后的缺口）',
      (WidgetTester tester) async {
    final String bookId = (await BookRepository(db).ensureDefaultBook()).id;
    final RecurringRepository repo =
        RecurringRepository(db, TransactionRepository(db));
    final RecurringRuleRow rule = await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 150000,
      cadence: 'monthly',
      monthDay: 1,
      firstDueDate: '2026-10-01',
      note: '房租',
    );
    await repo.ensureOccurrenceForDate(rule, '2026-10-01');
    await repo.ensureOccurrenceForDate(rule, '2026-12-01');

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.text('待确认 2'), findsOneWidget);
    expect(find.text('还有 1 期未处理'), findsOneWidget);
  });

  testWidgets('v1.1：两种新周期的文案', (WidgetTester tester) async {
    final String bookId = (await BookRepository(db).ensureDefaultBook()).id;
    final RecurringRepository repo =
        RecurringRepository(db, TransactionRepository(db));
    await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 150000,
      cadence: 'monthly_last_workday',
      firstDueDate: '2026-12-31',
      note: '房租',
    );
    await repo.createRule(
      bookId: bookId,
      type: 'expense',
      amountCents: 9900,
      cadence: 'monthly_nth_weekday',
      weeklyDay: 2,
      weekOfMonth: 2,
      firstDueDate: '2026-12-01',
      note: '会员费',
    );

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.textContaining('每月最后一个工作日'), findsWidgets);
    expect(find.textContaining('每月第 2 个周二'), findsWidgets);
  });
}
